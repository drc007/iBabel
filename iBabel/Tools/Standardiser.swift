//
//  Standardiser.swift
//  iBabel
//
//  Validate and standardise, following the ChEMBL Structure Pipeline (Bento et al.,
//  J Cheminform 2020, 12:51; https://github.com/chembl/ChEMBL_Structure_Pipeline, MIT),
//  which grew out of MolVS (https://molvs.readthedocs.io). No other toolkit is used: the
//  rules are written here as graph operations on the V2000 connection table, and Open Babel
//  is only asked for InChIs (validation), kekulé bonds and SMILES conversion.
//
//  Validate: the ChEMBL checker penalties (0 = information … 7 = illegal input), plus the
//  MolVS messages ChEMBL doesn't have (fragments present, net charge, isotopes).
//  Standardise: remove S-groups, kekulise, remove hydrogens, break alkali metal–N/O bonds,
//  the 12 ChEMBL normalisation rules, uncharge (RDKit Uncharger), flatten tartrate
//  stereo and straighten triple bonds and allenes.
//  Get parent: remove isotopes, then solvents and salts (unless that removes everything),
//  then uncharge again.
//
//  Every rule changes only formal charges, bond orders, explicit hydrogen atoms or
//  coordinates. V2000 readers work out implicit hydrogens from valence, so changing a
//  charge or a bond order changes the hydrogen count the way the SMIRKS rules intend.
//

import Foundation

enum Standardiser {

    // MARK: Connection table

    struct Atom {
        var symbol: String
        var x = 0.0, y = 0.0, z = 0.0
        var charge = 0
        /// Absolute mass number (M  ISO or the atom block's mass difference); 0 for none.
        var isotope = 0
        /// 0 none, 1 singlet, 2 doublet, 3 triplet.
        var radical = 0
        /// The atom block's valence field (0 = default, 15 = zero).
        var valenceField = 0
    }

    struct Bond {
        var a: Int
        var b: Int
        var type: Int
        var stereo: Int
        var order: Double { type == 2 ? 2 : type == 3 ? 3 : type == 4 ? 1.5 : 1 }
    }

    /// A V2000 record that can be changed and written back. Unchanged records are written
    /// exactly as they were read.
    struct Mol {
        let original: String
        var header: [String]
        var countsRest: String
        var atomLines: [String]
        var bondLines: [String]
        var properties: [String]
        var tail: String
        var atoms: [Atom]
        var bonds: [Bond]
        /// Atom lines and bond lines to rebuild.
        var dirtyAtoms = Set<Int>()
        var dirtyBonds = Set<Int>()
        var chargesDirty = false
        var isotopesRemoved = false
        var renumbered = false
        var sgroupsRemoved = false
        var modified = false
        /// The atom a normalisation rule last matched on (to try the next match if it is undone).
        var lastMatch = -1
        private(set) var neighbours: [[(atom: Int, bond: Int)]] = []
        private(set) var ringBond: [Bool] = []

        init?(_ record: String) {
            let lines = record.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
                .map { s -> String in
                    var t = String(decoding: s, as: UTF8.self)
                    if t.hasSuffix("\r") { t.removeLast() }
                    return t
                }
            guard lines.count >= 5 else { return nil }
            let c = lines[3]
            guard !c.contains("V3000"), c.utf8.count >= 6,
                  let na = SaltStripper.Molfile.int(c.utf8.prefix(3)),
                  let nb = SaltStripper.Molfile.int(c.utf8.dropFirst(3).prefix(3)),
                  lines.count > 4 + na + nb else { return nil }
            var endLine = -1
            for i in (4 + na + nb) ..< lines.count where lines[i].hasPrefix("M  END") { endLine = i; break }
            guard endLine >= 0 else { return nil }
            original = record
            header = Array(lines[0 ..< 3])
            countsRest = String(c.dropFirst(6))
            atomLines = Array(lines[4 ..< 4 + na])
            bondLines = Array(lines[4 + na ..< 4 + na + nb])
            properties = Array(lines[(4 + na + nb) ..< endLine])
            tail = lines[endLine...].joined(separator: "\n")
            atoms = []
            atoms.reserveCapacity(na)
            for line in atomLines {
                let u = Array(line.utf8)
                guard u.count >= 34 else { return nil }
                func field(_ from: Int, _ len: Int) -> ArraySlice<UInt8> {
                    from < u.count ? u[from ..< min(u.count, from + len)] : []
                }
                var a = Atom(symbol: String(decoding: field(31, 3), as: UTF8.self).trimmingCharacters(in: .whitespaces))
                a.x = Double(String(decoding: field(0, 10), as: UTF8.self).trimmingCharacters(in: .whitespaces)) ?? 0
                a.y = Double(String(decoding: field(10, 10), as: UTF8.self).trimmingCharacters(in: .whitespaces)) ?? 0
                a.z = Double(String(decoding: field(20, 10), as: UTF8.self).trimmingCharacters(in: .whitespaces)) ?? 0
                if let code = SaltStripper.Molfile.int(field(36, 3)) {
                    if code == 4 { a.radical = 2 } else { a.charge = [0, 3, 2, 1, 0, -1, -2, -3][max(0, min(7, code))] }
                }
                if let d = SaltStripper.Molfile.int(field(34, 2)), d != 0, let m = Standardiser.mass[a.symbol] { a.isotope = m + d }
                a.valenceField = SaltStripper.Molfile.int(field(48, 3)) ?? 0
                atoms.append(a)
            }
            bonds = []
            bonds.reserveCapacity(nb)
            for line in bondLines {
                guard let a = SaltStripper.Molfile.int(line.utf8.prefix(3)), let b = SaltStripper.Molfile.int(line.utf8.dropFirst(3).prefix(3)),
                      a >= 1, b >= 1, a <= na, b <= na else { return nil }
                bonds.append(Bond(a: a - 1, b: b - 1, type: SaltStripper.Molfile.int(line.utf8.dropFirst(6).prefix(3)) ?? 1,
                                  stereo: SaltStripper.Molfile.int(line.utf8.dropFirst(9).prefix(3)) ?? 0))
            }
            var chg = false
            for line in properties {
                if line.hasPrefix("M  CHG") {
                    if !chg { for i in atoms.indices { atoms[i].charge = 0 }; chg = true }
                    for (i, v) in SaltStripper.Molfile.pairs(Substring(line)) where i >= 1 && i <= na { atoms[i - 1].charge = v }
                } else if line.hasPrefix("M  ISO") {
                    for (i, v) in SaltStripper.Molfile.pairs(Substring(line)) where i >= 1 && i <= na { atoms[i - 1].isotope = v }
                } else if line.hasPrefix("M  RAD") {
                    for (i, v) in SaltStripper.Molfile.pairs(Substring(line)) where i >= 1 && i <= na { atoms[i - 1].radical = v }
                }
            }
            rebuild()
        }

        /// Neighbour lists and ring bonds (a bond is in a ring when it isn't a bridge).
        mutating func rebuild() {
            var nb = [[(atom: Int, bond: Int)]](repeating: [], count: atoms.count)
            for (k, b) in bonds.enumerated() { nb[b.a].append((b.b, k)); nb[b.b].append((b.a, k)) }
            neighbours = nb
            var ring = [Bool](repeating: true, count: bonds.count)
            var disc = [Int](repeating: -1, count: atoms.count), low = [Int](repeating: 0, count: atoms.count)
            var time = 0
            for root in atoms.indices where disc[root] < 0 {
                // Iterative DFS: (atom, bond used to reach it, next neighbour position)
                var stack: [(Int, Int, Int)] = [(root, -1, 0)]
                disc[root] = time; low[root] = time; time += 1
                while !stack.isEmpty {
                    let (v, via, pos) = stack[stack.count - 1]
                    if pos < nb[v].count {
                        stack[stack.count - 1].2 += 1
                        let (w, k) = nb[v][pos]
                        if k == via { continue }
                        if disc[w] < 0 {
                            disc[w] = time; low[w] = time; time += 1
                            stack.append((w, k, 0))
                        } else {
                            low[v] = min(low[v], disc[w])
                        }
                    } else {
                        stack.removeLast()
                        if let parent = stack.last {
                            low[parent.0] = min(low[parent.0], low[v])
                            if low[v] > disc[parent.0] { ring[via] = false }
                        }
                    }
                }
            }
            ringBond = ring
        }

        // MARK: Valence

        func isH(_ i: Int) -> Bool { let s = atoms[i].symbol; return s == "H" || s == "D" || s == "T" }
        func degree(_ i: Int) -> Int { neighbours[i].count }
        func valenceSum(_ i: Int) -> Double { neighbours[i].reduce(0) { $0 + bonds[$1.bond].order } }
        func explicitH(_ i: Int) -> Int { neighbours[i].filter { isH($0.atom) }.count }
        func heavyDegree(_ i: Int) -> Int { neighbours[i].filter { !isH($0.atom) }.count }
        func ringBonds(_ i: Int) -> Int { neighbours[i].filter { ringBond[$0.bond] }.count }

        func implicitH(_ i: Int) -> Int {
            let a = atoms[i]
            let sum = Int((valenceSum(i) - 0.01).rounded(.up))
            if a.valenceField != 0 { return a.valenceField == 15 ? 0 : max(0, a.valenceField - sum) }
            guard let allowed = Standardiser.allowedValences(a.symbol, charge: a.charge, radical: a.radical) else { return 0 }
            guard let v = allowed.first(where: { $0 >= sum }) else { return 0 }
            return v - sum
        }
        func totalH(_ i: Int) -> Int { explicitH(i) + implicitH(i) }
        /// SMARTS X: connections including implicit hydrogens.
        func connections(_ i: Int) -> Int { degree(i) + implicitH(i) }
        func bond(_ i: Int, _ j: Int) -> Int? { neighbours[i].first { $0.atom == j }?.bond }

        /// True when the atom's valence is more than its element allows (e.g. a 5-valent C).
        func unusualValence(_ i: Int) -> Bool {
            guard atoms[i].valenceField == 0,
                  let allowed = Standardiser.allowedValences(atoms[i].symbol, charge: atoms[i].charge, radical: atoms[i].radical),
                  let top = allowed.last else { return false }
            return Int((valenceSum(i) - 0.01).rounded(.up)) > top
        }

        // MARK: Editing

        mutating func setCharge(_ i: Int, _ c: Int) {
            guard atoms[i].charge != c else { return }
            atoms[i].charge = c; chargesDirty = true; modified = true
        }
        mutating func setBondType(_ k: Int, _ t: Int) {
            guard bonds[k].type != t else { return }
            bonds[k].type = t; dirtyBonds.insert(k); modified = true
        }
        mutating func setBondStereo(_ k: Int, _ s: Int) {
            guard bonds[k].stereo != s else { return }
            bonds[k].stereo = s; dirtyBonds.insert(k); modified = true
        }
        mutating func move(_ i: Int, x: Double, y: Double) {
            atoms[i].x = x; atoms[i].y = y; dirtyAtoms.insert(i); modified = true
        }

        /// Deletes atoms (and their bonds) and bonds, renumbering the rest.
        mutating func delete(atoms gone: Set<Int>, bonds goneBonds: Set<Int> = []) {
            guard !gone.isEmpty || !goneBonds.isEmpty else { return }
            var number = [Int](repeating: -1, count: atoms.count)
            var n = 0
            for i in atoms.indices where !gone.contains(i) { number[i] = n; n += 1 }
            var newAtoms: [Atom] = [], newLines: [String] = [], newDirty = Set<Int>()
            for i in atoms.indices where !gone.contains(i) {
                if dirtyAtoms.contains(i) { newDirty.insert(newAtoms.count) }
                newAtoms.append(atoms[i]); newLines.append(atomLines[i])
            }
            var newBonds: [Bond] = [], newBondLines: [String] = []
            for (k, b) in bonds.enumerated() where !goneBonds.contains(k) && !gone.contains(b.a) && !gone.contains(b.b) {
                var nb = b
                nb.a = number[b.a]; nb.b = number[b.b]
                newBonds.append(nb); newBondLines.append(bondLines[k])
            }
            // Property lines that refer to atoms: charges, isotopes and radicals are written
            // from the atoms; aliases and values are renumbered; anything else is dropped.
            var props: [String] = []
            var i = 0
            while i < properties.count {
                let line = properties[i]
                if line.hasPrefix("M  CHG") || line.hasPrefix("M  ISO") || line.hasPrefix("M  RAD") { i += 1; continue }
                if line.hasPrefix("A  ") || line.hasPrefix("V  ") {
                    let atom = (Int(line.dropFirst(3).prefix(3).trimmingCharacters(in: .whitespaces)) ?? 0) - 1
                    let two = line.hasPrefix("A  ")
                    if atom >= 0, atom < number.count, number[atom] >= 0 {
                        props.append(String(line.prefix(3)) + String(format: "%3d", number[atom] + 1) + line.dropFirst(6))
                        if two && i + 1 < properties.count { props.append(properties[i + 1]) }
                    }
                    i += two ? 2 : 1
                    continue
                }
                if !gone.isEmpty { sgroupsRemoved = true; i += 1; continue }
                props.append(line); i += 1
            }
            atoms = newAtoms; atomLines = newLines; dirtyAtoms = newDirty
            bonds = newBonds; bondLines = newBondLines
            properties = props
            renumbered = true; chargesDirty = true; modified = true
            rebuild()
        }

        mutating func removeIsotopes() {
            for i in atoms.indices where atoms[i].isotope != 0 { atoms[i].isotope = 0; dirtyAtoms.insert(i); isotopesRemoved = true; modified = true }
        }

        /// Drops S-group lines (superatoms, data, polymer brackets…). True when any were.
        mutating func removeSgroups() -> Bool {
            let before = properties.count
            properties.removeAll { $0.hasPrefix("M  S") || $0.hasPrefix("M  CRS") || $0.hasPrefix("S  SKP") }
            guard properties.count != before else { return false }
            modified = true
            return true
        }

        /// The record, rebuilt if anything changed.
        func text(title: String? = nil) -> String {
            guard modified || title != nil else { return original }
            if !modified, let title {
                return RandomSelection.withTitle(original, title)
            }
            var out: [String] = []
            out.append(title ?? header[0]); out.append(header[1]); out.append(header[2])
            out.append(String(format: "%3d%3d", atoms.count, bonds.count) + countsRest)
            for (i, a) in atoms.enumerated() {
                var line = atomLines[i]
                let codeField = Array(line.utf8).count >= 39 ? SaltStripper.Molfile.int(Array(line.utf8)[36 ..< 39]) ?? 0 : 0
                let needsCharge = chargesDirty && codeField != 0 && codeField != 4
                let needsIso = isotopesRemoved
                if dirtyAtoms.contains(i) || needsCharge || needsIso || renumbered {
                    var u = Array(line.utf8)
                    while u.count < 39 { u.append(32) }
                    if dirtyAtoms.contains(i) {
                        let xyz = String(format: "%10.4f%10.4f%10.4f", a.x, a.y, a.z)
                        u.replaceSubrange(0 ..< 30, with: Array(xyz.utf8))
                    }
                    if needsCharge { u.replaceSubrange(36 ..< 39, with: Array("  0".utf8)) }
                    if needsIso && a.isotope == 0 { u.replaceSubrange(34 ..< 36, with: Array(" 0".utf8)) }
                    line = String(decoding: u, as: UTF8.self)
                }
                out.append(line)
            }
            for (k, b) in bonds.enumerated() {
                let rest = bondLines[k].utf8.count > 12 ? String(bondLines[k].dropFirst(12)) : "  0"
                if dirtyBonds.contains(k) || renumbered {
                    out.append(String(format: "%3d%3d%3d%3d", b.a + 1, b.b + 1, b.type, b.stereo) + rest)
                } else {
                    out.append(bondLines[k])
                }
            }
            var props = properties
            if chargesDirty {
                props.removeAll { $0.hasPrefix("M  CHG") }
                let charged = atoms.indices.filter { atoms[$0].charge != 0 }.map { ($0 + 1, atoms[$0].charge) }
                props.insert(contentsOf: Self.propertyLines("M  CHG", charged), at: 0)
            }
            if isotopesRemoved || renumbered {
                props.removeAll { $0.hasPrefix("M  ISO") }
                let iso = atoms.indices.filter { atoms[$0].isotope != 0 }.map { ($0 + 1, atoms[$0].isotope) }
                props.append(contentsOf: Self.propertyLines("M  ISO", iso))
            }
            if renumbered || chargesDirty {
                // M  CHG/M  RAD lines override the atom block's charge column, radicals included.
                props.removeAll { $0.hasPrefix("M  RAD") }
                let rad = atoms.indices.filter { atoms[$0].radical != 0 }.map { ($0 + 1, atoms[$0].radical) }
                props.append(contentsOf: Self.propertyLines("M  RAD", rad))
            }
            out.append(contentsOf: props)
            var result = out.joined(separator: "\n") + "\n" + tail
            if !result.hasSuffix("\n") { result += "\n" }
            return result
        }

        static func propertyLines(_ tag: String, _ pairs: [(Int, Int)]) -> [String] {
            stride(from: 0, to: pairs.count, by: 8).map { start in
                let chunk = pairs[start ..< min(start + 8, pairs.count)]
                return tag + String(format: "%3d", chunk.count) + chunk.map { String(format: " %3d %3d", $0.0, $0.1) }.joined()
            }
        }

        /// Connected components.
        func fragments() -> (of: [Int], count: Int) {
            var label = [Int](repeating: -1, count: atoms.count)
            var count = 0
            for s in atoms.indices where label[s] < 0 {
                var stack = [s]
                label[s] = count
                while let v = stack.popLast() {
                    for (w, _) in neighbours[v] where label[w] < 0 { label[w] = count; stack.append(w) }
                }
                count += 1
            }
            return (label, count)
        }
    }

    /// Mass numbers of the common isotope, for the atom block's mass-difference field.
    static let mass: [String: Int] = [
        "H": 1, "B": 11, "C": 12, "N": 14, "O": 16, "F": 19, "Na": 23, "Mg": 24, "Si": 28, "P": 31, "S": 32,
        "Cl": 35, "K": 39, "Ca": 40, "Fe": 56, "Cu": 64, "Zn": 65, "Se": 79, "Br": 80, "I": 127,
    ]

    /// Allowed valences adjusted for charge and radicals; nil for elements that never get
    /// implicit hydrogens (metals, R-groups).
    static func allowedValences(_ symbol: String, charge: Int, radical: Int) -> [Int]? {
        let base: [Int]
        var adjust: Int
        switch symbol {
        case "H", "D", "T": base = [1]; adjust = -abs(charge)
        case "B", "Al": base = [3]; adjust = -charge
        case "C", "Si": base = [4]; adjust = -abs(charge)
        case "N", "As": base = symbol == "N" ? [3] : [3, 5]; adjust = charge
        case "P": base = [3, 5]; adjust = charge
        case "O": base = [2]; adjust = charge
        case "S", "Se", "Te": base = [2, 4, 6]; adjust = charge
        case "F", "Cl", "Br": base = [1]; adjust = charge
        case "I": base = [1, 3, 5]; adjust = charge
        default: return nil
        }
        if radical == 2 { adjust -= 1 } else if radical == 1 || radical == 3 { adjust -= 2 }
        let v = base.map { $0 + adjust }.filter { $0 >= 0 }
        return v.isEmpty ? [0] : v
    }

    /// First listed valence of the neutral element (RDKit's default valence).
    static func defaultValence(_ symbol: String) -> Int? {
        allowedValences(symbol, charge: 0, radical: 0)?.first
    }

    /// Groups 1, 2 and 13 and the transition metals (RDKit's "early atoms").
    static let earlyAtoms: Set<String> = [
        "Li", "Be", "B", "Na", "Mg", "Al", "K", "Ca", "Ga", "Rb", "Sr", "In", "Cs", "Ba", "Tl",
        "Sc", "Ti", "V", "Cr", "Mn", "Fe", "Co", "Ni", "Cu", "Zn", "Y", "Zr", "Nb", "Mo", "Tc", "Ru", "Rh", "Pd",
        "Ag", "Cd", "Hf", "Ta", "W", "Re", "Os", "Ir", "Pt", "Au", "Hg",
    ]

    /// ChEMBL's exclude list (Zn is left out: most ChEMBL zinc compounds are simple salts).
    static let metals: Set<String> = [
        "Sc", "Ti", "V", "Cr", "Mn", "Fe", "Co", "Ni", "Cu", "Ga", "Y", "Zr", "Nb", "Mo", "Tc", "Ru", "Rh", "Pd",
        "Cd", "In", "Sn", "La", "Hf", "Ta", "W", "Re", "Os", "Ir", "Pt", "Au", "Hg", "Tl", "Pb", "Bi", "Po", "Ac",
        "Ce", "Pr", "Nd", "Pm", "Sm", "Eu", "Gd", "Tb", "Dy", "Ho", "Er", "Tm", "Yb", "Lu", "Th", "Pa", "U", "Np",
        "Pu", "Am", "Cm", "Bk", "Cf", "Es", "Fm", "Md", "No", "Lr", "Ge", "Sb",
    ]

    /// ChEMBL's exclude flag: a listed metal, or more than 7 boron atoms.
    static func excluded(_ m: Mol) -> Bool {
        var boron = 0
        for a in m.atoms {
            if metals.contains(a.symbol) { return true }
            if a.symbol == "B" { boron += 1 }
        }
        return boron > 7
    }

    // MARK: Validation

    struct Issue: Hashable, Sendable {
        var penalty: Int
        var message: String
        var text: String { "\(penalty) \(message)" }
    }

    /// The checks that need only the connection table (ChEMBL checker.py, in its order).
    /// `coordinates` is false for records made from SMILES, which have none.
    static func check(_ record: String, mol m: Mol?, coordinates: Bool = true) -> [Issue] {
        var issues: [Issue] = []
        for line in record.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("M  END") { break }
            if line.hasPrefix("M  STY"), ["SRU", "MON", "COP", "CRO", "ANY"].contains(where: { line.contains($0) }) {
                issues.append(Issue(penalty: 6, message: "polymer information in mol file")); break
            }
        }
        let counts = record.split(separator: "\n", maxSplits: 4, omittingEmptySubsequences: false)
        if counts.count > 3, counts[3].contains("V3000") { issues.append(Issue(penalty: 6, message: "V3000 mol file")) }
        guard let m else {
            if !issues.contains(where: { $0.message == "V3000 mol file" }) { issues.append(Issue(penalty: 7, message: "Illegal input")) }
            return issues
        }
        let n = m.atoms.count
        if n < 1 { issues.append(Issue(penalty: 6, message: "number of atoms less than 1")) }
        if coordinates {
            let flat = m.atoms.allSatisfy { abs($0.z) < 0.0001 }
            if !flat { issues.append(Issue(penalty: 6, message: "molecule has 3D coordinates")) }
            let dim = m.header[1].count >= 22 ? String(Array(m.header[1])[20 ..< 22]) : ""
            if flat && dim == "3D" { issues.append(Issue(penalty: 2, message: "molecule has the 3D flag set for a 2D conformer")) }
        }
        if m.bonds.contains(where: { ![1, 2, 3].contains($0.type) }) {
            issues.append(Issue(penalty: 5, message: "molecule has a bond with an illegal type"))
        }
        if m.bonds.contains(where: { $0.stereo == 4 }) {
            issues.append(Issue(penalty: 5, message: "molecule has a bond with an illegal stereo flag"))
        }
        var seen = [Bool](repeating: false, count: n)
        for b in m.bonds where b.stereo != 0 {
            if seen[b.a] { issues.append(Issue(penalty: 2, message: "molecule has an atom with multiple stereo bonds")); break }
            seen[b.a] = true
        }
        if coordinates && n > 1 {
            var pairs = 0
            var keys: [String: Int] = [:]
            for a in m.atoms {
                let key = String(format: "%.4f,%.4f,%.4f", a.x, a.y, a.z)
                pairs += keys[key, default: 0]
                keys[key, default: 0] += 1
            }
            let allZero = m.atoms.allSatisfy { abs($0.x) < 0.0001 && abs($0.y) < 0.0001 && abs($0.z) < 0.0001 }
            if allZero {
                issues.append(Issue(penalty: 6, message: "all atoms have zero coordinates"))
            } else if pairs >= 6 {
                issues.append(Issue(penalty: 6, message: "molecule has six (or more) atoms with exactly the same coordinates"))
            } else if pairs > 0 {
                issues.append(Issue(penalty: 5, message: "molecule has two (or more) atoms with exactly the same coordinates"))
            }
        }
        if m.bonds.indices.contains(where: { m.bonds[$0].type == 2 && m.bonds[$0].stereo == 3 && m.ringBond[$0] }) {
            issues.append(Issue(penalty: 5, message: "molecule has a crossed bond in a ring"))
        }
        if m.bonds.indices.contains(where: { m.bonds[$0].stereo != 0 && m.bonds[$0].stereo != 3 && m.ringBond[$0] }) {
            issues.append(Issue(penalty: 2, message: "molecule has a stereo bond in a ring"))
        }
        let stereoBonds = m.bonds.filter { $0.stereo != 0 }
        let starts = Set(stereoBonds.map(\.a))
        if stereoBonds.contains(where: { starts.contains($0.b) }) {
            issues.append(Issue(penalty: 2, message: "molecule has an stereo bond to a stereocenter"))
        }
        for i in 0 ..< n where m.atoms[i].radical != 0 {
            let a = m.atoms[i]
            let nb = m.neighbours[i]
            let single = a.radical == 2 && nb.count == 1
            let ok = single && ((a.symbol == "N" && m.atoms[nb[0].atom].symbol == "O" && m.bonds[nb[0].bond].type == 2)
                                || (a.symbol == "O" && m.atoms[nb[0].atom].symbol == "N" && m.bonds[nb[0].bond].type == 1))
            if !ok { issues.append(Issue(penalty: 6, message: "molecule has a radical that is not found in the known list")); break }
        }
        // MolVS messages (information only).
        let net = m.atoms.reduce(0) { $0 + $1.charge }
        if net != 0 { issues.append(Issue(penalty: 0, message: "Not an overall neutral system (\(net > 0 ? "+" : "")\(net))")) }
        var isotopes: [String] = []
        for a in m.atoms where a.isotope != 0 {
            let s = "\(a.isotope)\(a.symbol)"
            if !isotopes.contains(s) { isotopes.append(s) }
        }
        for s in isotopes { issues.append(Issue(penalty: 0, message: "Molecule contains isotope \(s)")) }
        return issues
    }

    /// Issues from Open Babel's InChI and its warnings; `inchi` nil when none was made.
    static func inchiIssues(inchi: String?, warnings: [String], mol m: Mol?) -> [Issue] {
        var issues: [Issue] = []
        guard let inchi, inchi.hasPrefix("InChI=") else {
            if warnings.contains(where: { $0.contains("Empty structure") }) { return [Issue(penalty: 6, message: "InChI: Empty structure")] }
            let detail = warnings.first ?? "no InChI"
            return [Issue(penalty: 7, message: "InChI: " + detail)]
        }
        for w in warnings.flatMap({ $0.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) } }) where !w.isEmpty {
            if w.hasPrefix("Accepted unusual valence") { issues.append(Issue(penalty: 6, message: "InChI: Accepted unusual valence(s)")) }
            else if w.hasPrefix("Empty structure") { issues.append(Issue(penalty: 6, message: "InChI: Empty structure")) }
            else if w.hasPrefix("Ambiguous stereo") { issues.append(Issue(penalty: 2, message: "InChI: Ambiguous stereo")) }
            else { issues.append(Issue(penalty: 2, message: "InChI: " + w)) }
        }
        // Stereo: InChI's tetrahedral centres against atoms with a wedge or hash starting there.
        if let m {
            var nInchi = 0
            if let t = inchi.components(separatedBy: "/").first(where: { $0.hasPrefix("t") }) {
                // "?" marks an undefined centre, which has no wedge (InChI warns about those separately).
                nInchi = t.dropFirst().split(whereSeparator: { $0 == "," || $0 == ";" })
                    .filter { $0.hasSuffix("+") || $0.hasSuffix("-") }.count
            }
            let nMol = Set(m.bonds.filter { $0.type == 1 && ($0.stereo == 1 || $0.stereo == 6) }.map(\.a)).count
            if nInchi != nMol { issues.append(Issue(penalty: 5, message: "Mol/InChI stereo mismatch")) }
        }
        var unique: [Issue] = []
        for i in issues where !unique.contains(i) { unique.append(i) }
        return unique
    }

    // MARK: Standardising

    /// Removes explicit hydrogens except those ChEMBL keeps: on a wedge or hash bond, on a
    /// stereocentre, or on an atom with an unusual valence (or three ring bonds).
    static func removeHydrogens(_ m: inout Mol) -> Bool {
        let wedgeStarts = Set(m.bonds.filter { $0.type == 1 && ($0.stereo == 1 || $0.stereo == 6) }.map(\.a))
        var gone = Set<Int>()
        for i in m.atoms.indices where m.atoms[i].symbol == "H" && m.atoms[i].isotope == 0 && m.atoms[i].charge == 0
                                        && m.atoms[i].radical == 0 && m.degree(i) == 1 {
            let (h, k) = m.neighbours[i][0]
            if m.isH(h) { continue }
            let b = m.bonds[k]
            if b.type != 1 || b.stereo == 1 || b.stereo == 6 { continue }
            if wedgeStarts.contains(h) { continue }
            let a = m.atoms[h]
            if let def = defaultValence(a.symbol) {
                let explicit = Int((m.valenceSum(h) - 0.01).rounded(.up))
                let simplyProtonated = a.charge == 1 && explicit == def + 1
                if !simplyProtonated && (explicit > def || m.ringBonds(h) >= 3) { continue }
            } else {
                continue    // metals: keep metal hydrides
            }
            gone.insert(i)
        }
        guard !gone.isEmpty else { return false }
        // The heavy atom's hydrogen count must come back the same as implicit hydrogens.
        var before: [Int: Int] = [:]
        for i in gone { let h = m.neighbours[i][0].atom; before[h] = m.totalH(h) }
        var trial = m
        trial.delete(atoms: gone)
        var keep = Set<Int>()
        // Map old heavy atom index → new index.
        var number = [Int](repeating: -1, count: m.atoms.count)
        var n = 0
        for i in m.atoms.indices where !gone.contains(i) { number[i] = n; n += 1 }
        for (h, count) in before where trial.totalH(number[h]) != count {
            for i in gone where m.neighbours[i][0].atom == h { keep.insert(i) }
        }
        if keep.isEmpty { m = trial; return true }
        let rest = gone.subtracting(keep)
        guard !rest.isEmpty else { return false }
        m.delete(atoms: rest)
        return true
    }

    /// [Li,Na,K;+0]-[N,O;+0] bonds are broken into ions.
    static func breakAlkaliBonds(_ m: inout Mol) -> Bool {
        var gone = Set<Int>()
        for (k, b) in m.bonds.enumerated() {
            for (metal, other) in [(b.a, b.b), (b.b, b.a)] where ["Li", "Na", "K"].contains(m.atoms[metal].symbol)
                && ["N", "O"].contains(m.atoms[other].symbol) && m.atoms[metal].charge == 0 && m.atoms[other].charge == 0 && b.type == 1 {
                gone.insert(k)
                m.atoms[metal].charge = 1
                m.atoms[other].charge = -1
            }
        }
        guard !gone.isEmpty else { return false }
        m.delete(atoms: [], bonds: gone)
        return true
    }

    /// The ChEMBL normalisation rules, in its order.
    static let normalisationRules = [
        "Nitro to N+(O-)=O", "Diazonium N", "Quaternary N", "Trivalent O", "Sulfoxide to -S+(O-)",
        "Sulfoxide to -S+(O-) 2", "Trivalent S", "Bad amide tautomer1", "Bad amide tautomer2",
        "Halogen with no neighbors", "Odd pyridine/pyridazine oxide structure", "Odd azide",
    ]

    /// Applies the first match of rule `r` that keeps every atom's hydrogen count (the amide
    /// rules move one hydrogen by design): RDKit discards products whose valences don't
    /// work out without new hydrogens, e.g. a sulfoximine S(=O)=N stays as it is.
    static func applyRule(_ r: Int, _ m: inout Mol) -> Bool {
        var before: [Int]?
        var tried = Set<Int>()
        for _ in 0 ..< 50 {
            var t = m
            guard applyRuleOnce(r, &t, skipping: tried) else { return false }
            if before == nil { before = m.atoms.indices.map { m.totalH($0) } }
            let before = before!
            let key = t.lastMatch
            let changed = t.atoms.indices.filter { t.totalH($0) != before[$0] }
            let ok: Bool
            switch r {
            case 7, 8: ok = changed.count == 2
            case 5: ok = changed.allSatisfy { t.atoms[$0].symbol == "S" }
            default: ok = changed.isEmpty
            }
            if ok { t.lastMatch = -1; m = t; return true }
            tried.insert(key)
        }
        return false
    }

    private static func applyRuleOnce(_ r: Int, _ m: inout Mol, skipping tried: Set<Int>) -> Bool {
        let n = m.atoms.count
        func sym(_ i: Int) -> String { m.atoms[i].symbol }
        func q(_ i: Int) -> Int { m.atoms[i].charge }
        switch r {
        case 0:   // [N;X3:1](=[O:2])=[O:3]>>[*+1:1]([*-1:2])=[*:3]
            for i in 0 ..< n where sym(i) == "N" && m.connections(i) == 3 {
                if tried.contains(i) { continue }; m.lastMatch = i
                let dbl = m.neighbours[i].filter { sym($0.atom) == "O" && m.bonds[$0.bond].type == 2 }
                guard dbl.count >= 2 else { continue }
                m.setCharge(i, 1); m.setCharge(dbl[0].atom, -1); m.setBondType(dbl[0].bond, 1)
                return true
            }
        case 1:   // [*:1]-[N;X2:2]#[N;X1:3]>>[*:1]-[*+1:2]#[*:3]
            for i in 0 ..< n where sym(i) == "N" && q(i) == 0 && m.connections(i) == 2 {
                if tried.contains(i) { continue }; m.lastMatch = i
                let nb = m.neighbours[i]
                guard nb.contains(where: { m.bonds[$0.bond].type == 1 }),
                      nb.contains(where: { sym($0.atom) == "N" && m.bonds[$0.bond].type == 3 && m.connections($0.atom) == 1 }) else { continue }
                m.setCharge(i, 1)
                return true
            }
        case 2:   // [N;X4;v4;+0:1]>>[*+1:1]
            for i in 0 ..< n where sym(i) == "N" && q(i) == 0 && m.connections(i) == 4
                && Int(m.valenceSum(i).rounded()) + m.implicitH(i) == 4 {
                if tried.contains(i) { continue }; m.lastMatch = i
                m.setCharge(i, 1)
                return true
            }
        case 3:   // [*:1]=[O;X2;v3;+0:2]-[#6:3]>>[*:1]=[*+1:2]-[*:3]
            for i in 0 ..< n where sym(i) == "O" && q(i) == 0 && m.connections(i) == 2 {
                if tried.contains(i) { continue }; m.lastMatch = i
                let nb = m.neighbours[i]
                guard nb.contains(where: { m.bonds[$0.bond].type == 2 }),
                      nb.contains(where: { sym($0.atom) == "C" && m.bonds[$0.bond].type == 1 }) else { continue }
                m.setCharge(i, 1)
                return true
            }
        case 4, 5:   // [!O:1][S+0;D3:2](=[O:3])[!O:4]  /  [!O:1][SH1+1;D3:2](=[O:3])[!O:4]  >>  [*:1][S+1:2]([O-:3])[*:4]
            for i in 0 ..< n where sym(i) == "S" && m.degree(i) == 3 && (r == 4 ? q(i) == 0 && m.totalH(i) == 0 : q(i) == 1 && m.totalH(i) == 1) {
                if tried.contains(i) { continue }; m.lastMatch = i
                let nb = m.neighbours[i]
                guard let o = nb.first(where: { sym($0.atom) == "O" && m.bonds[$0.bond].type == 2 }) else { continue }
                guard nb.filter({ $0.atom != o.atom }).allSatisfy({ sym($0.atom) != "O" }) else { continue }
                m.setCharge(i, 1); m.setCharge(o.atom, -1); m.setBondType(o.bond, 1)
                return true
            }
        case 6:   // [O:1]=[S;D2;+0:2]-[#6:3]>>[*:1]=[*+1:2]-[*:3]
            for i in 0 ..< n where sym(i) == "S" && q(i) == 0 && m.degree(i) == 2 {
                if tried.contains(i) { continue }; m.lastMatch = i
                let nb = m.neighbours[i]
                guard nb.contains(where: { sym($0.atom) == "O" && m.bonds[$0.bond].type == 2 }),
                      nb.contains(where: { sym($0.atom) == "C" && m.bonds[$0.bond].type == 1 }) else { continue }
                m.setCharge(i, 1)
                return true
            }
        case 7, 8:   // [C:1]([OH1;D1:2])=;!@[NH1:3]>>[C:1](=[OH0:2])-[NH2:3]   (NH0 → NH1 for rule 8)
            for i in 0 ..< n where sym(i) == "C" {
                if tried.contains(i) { continue }; m.lastMatch = i
                let nb = m.neighbours[i]
                guard let o = nb.first(where: { sym($0.atom) == "O" && m.bonds[$0.bond].type == 1 && m.degree($0.atom) == 1 && m.totalH($0.atom) == 1 }),
                      let nn = nb.first(where: { sym($0.atom) == "N" && m.bonds[$0.bond].type == 2 && !m.ringBond[$0.bond]
                                                 && m.totalH($0.atom) == (r == 7 ? 1 : 0) }) else { continue }
                m.setBondType(o.bond, 2); m.setBondType(nn.bond, 1)
                return true
            }
        case 9:   // [F,Cl,Br,I;X0;+0:1]>>[*-1:1]
            for i in 0 ..< n where ["F", "Cl", "Br", "I"].contains(sym(i)) && q(i) == 0 && m.connections(i) == 0 {
                if tried.contains(i) { continue }; m.lastMatch = i
                m.setCharge(i, -1)
                return true
            }
        case 10:  // [C,N;-;D2,D3:1]-[N+2;D3:2]-[O-;D1:3]>>[*-0:1]=[*+1:2]-[*-:3]
            for i in 0 ..< n where sym(i) == "N" && q(i) == 2 && m.degree(i) == 3 {
                if tried.contains(i) { continue }; m.lastMatch = i
                let nb = m.neighbours[i]
                guard nb.contains(where: { sym($0.atom) == "O" && q($0.atom) == -1 && m.degree($0.atom) == 1 && m.bonds[$0.bond].type == 1 }),
                      let a = nb.first(where: { ["C", "N"].contains(sym($0.atom)) && q($0.atom) == -1
                                                && [2, 3].contains(m.degree($0.atom)) && m.bonds[$0.bond].type == 1 }) else { continue }
                m.setCharge(a.atom, 0); m.setBondType(a.bond, 2); m.setCharge(i, 1)
                return true
            }
        case 11:  // [*:1][N-:2][N+:3]#[N:4]>>[*:1][N+0:2]=[N+:3]=[N-:4]
            for i in 0 ..< n where sym(i) == "N" && q(i) == 1 {
                if tried.contains(i) { continue }; m.lastMatch = i
                let nb = m.neighbours[i]
                guard let a = nb.first(where: { sym($0.atom) == "N" && q($0.atom) == -1 && m.bonds[$0.bond].type == 1 && m.degree($0.atom) >= 2 }),
                      let t = nb.first(where: { sym($0.atom) == "N" && q($0.atom) == 0 && m.bonds[$0.bond].type == 3 }) else { continue }
                m.setCharge(a.atom, 0); m.setBondType(a.bond, 2); m.setBondType(t.bond, 2); m.setCharge(t.atom, -1)
                return true
            }
        default: break
        }
        return false
    }

    /// Applies the rules until none matches, restarting from the first after each change
    /// (as RDKit's Normalizer does). Returns the names of the rules applied.
    static func normalise(_ m: inout Mol) -> [String] {
        var applied: [String] = []
        var restarts = 0
        outer: while restarts < 200 {
            for r in normalisationRules.indices where applyRule(r, &m) {
                applied.append(normalisationRules[r])
                restarts += 1
                continue outer
            }
            break
        }
        return applied
    }

    /// Acid anions (RDKit Uncharger's neg_acid): carboxylate, sulfonate and their thio
    /// analogues; phosphate, nitrate; halate; tetrazolide.
    static func isAcidAnion(_ i: Int, _ m: Mol) -> Bool {
        let a = m.atoms[i]
        guard a.charge == -1 else { return false }
        func sym(_ j: Int) -> String { m.atoms[j].symbol }
        if a.symbol == "O" || a.symbol == "S" {
            for (c, _) in m.neighbours[i] {
                let others = m.neighbours[c].filter { $0.atom != i }
                if ["C", "S"].contains(sym(c)) && m.atoms[c].charge == 0
                    && others.contains(where: { ["O", "S"].contains(sym($0.atom)) && m.bonds[$0.bond].type == 2 }) { return true }
                if ["N", "P"].contains(sym(c)) && m.atoms[c].charge == 1
                    && others.contains(where: { ["O", "S"].contains(sym($0.atom)) && m.bonds[$0.bond].type == 2 })
                    && others.contains(where: { ["O", "S"].contains(sym($0.atom)) && m.atoms[$0.atom].charge == -1 }) { return true }
                if a.symbol == "O" && ["Cl", "Br", "I"].contains(sym(c)) && (1 ... 3).contains(m.atoms[c].charge)
                    && others.contains(where: { sym($0.atom) == "O" && m.atoms[$0.atom].charge == -1 }) { return true }
            }
        }
        if a.symbol == "N" {
            // A five-membered ring of four N and one C through this atom.
            for (p, _) in m.neighbours[i] {
                var path = [i, p]
                if fiveRing(&path, m) { return true }
            }
        }
        return false
    }

    private static func fiveRing(_ path: inout [Int], _ m: Mol) -> Bool {
        let last = path[path.count - 1]
        if path.count == 5 {
            guard m.bond(last, path[0]) != nil else { return false }
            let syms = path.map { m.atoms[$0].symbol }
            return syms.filter { $0 == "N" }.count == 4 && syms.filter { $0 == "C" }.count == 1
        }
        for (w, _) in m.neighbours[last] where !path.contains(w) {
            path.append(w)
            if fiveRing(&path, m) { path.removeLast(); return true }
            path.removeLast()
        }
        return false
    }

    /// Hydrogens on atom `i` if the hydrogen atoms in `gone` were deleted.
    private static func hydrogens(_ i: Int, _ m: Mol, without gone: Set<Int>) -> Int {
        var explicit = 0
        var sum = 0.0
        for (w, k) in m.neighbours[i] where !gone.contains(w) {
            sum += m.bonds[k].order
            if m.isH(w) { explicit += 1 }
        }
        let a = m.atoms[i]
        let s = Int((sum - 0.01).rounded(.up))
        var implicit = 0
        if a.valenceField != 0 {
            implicit = a.valenceField == 15 ? 0 : max(0, a.valenceField - s)
        } else if let allowed = allowedValences(a.symbol, charge: a.charge, radical: a.radical),
                  let v = allowed.first(where: { $0 >= s }) {
            implicit = v - s
        }
        return explicit + implicit
    }

    /// Changes the charge of atom `i` by `dq`, so that it gains `dH` hydrogens (±1).
    /// Implicit hydrogens follow the charge; explicit hydrogen atoms are deleted when needed.
    /// Returns false (and changes nothing) when the hydrogen count can't follow.
    private static func shiftCharge(_ i: Int, by dq: Int, hydrogens dH: Int, _ m: inout Mol, removeH: inout Set<Int>) -> Bool {
        let target = hydrogens(i, m, without: removeH) + dH
        guard target >= 0 else { return false }
        let old = m.atoms[i].charge
        m.atoms[i].charge = old + dq
        var gone = removeH
        if hydrogens(i, m, without: gone) > target {
            for (h, _) in m.neighbours[i] where m.isH(h) && !gone.contains(h) && m.atoms[h].isotope == 0 {
                gone.insert(h)
                if hydrogens(i, m, without: gone) <= target { break }
            }
        }
        guard hydrogens(i, m, without: gone) == target else {
            m.atoms[i].charge = old
            return false
        }
        removeH = gone
        m.chargesDirty = true; m.modified = true
        return true
    }

    /// RDKit's Uncharger (as ChEMBL uses it): neutralise negative charges that are not
    /// needed to balance positive charges that can't be removed (non-acids first), then
    /// remove hydrogens from positive atoms while the molecule has a net positive charge.
    static func uncharge(_ m: inout Mol) -> Bool {
        let n = m.atoms.count
        func q(_ i: Int) -> Int { m.atoms[i].charge }
        func negNeighbour(_ i: Int) -> Int { m.neighbours[i].filter { q($0.atom) == -1 }.count }
        func posNeighbour(_ i: Int) -> Bool { m.neighbours[i].contains { (1 ... 4).contains(q($0.atom)) } }
        let posH = (0 ..< n).filter { (1 ... 4).contains(q($0)) && m.totalH($0) > 0 && (negNeighbour($0) == 0 || negNeighbour($0) >= 2) }
        let posNoH = (0 ..< n).filter { (1 ... 4).contains(q($0)) && m.totalH($0) == 0 && negNeighbour($0) == 0 }
        let neg = (0 ..< n).filter { q($0) == -1 && !posNeighbour($0) }
        let acid = (0 ..< n).filter { isAcidAnion($0, m) }
        guard !(posH.isEmpty && neg.isEmpty && acid.isEmpty) else { return false }
        let qMatched = posNoH.reduce(0) { $0 + q($1) }
        let acidSet = Set(acid)
        var negAtoms = neg.filter { !acidSet.contains($0) }
        var skip = [Int](repeating: 0, count: n)
        var skipAtom = Set<Int>()
        for a in acid {
            for (nb, _) in m.neighbours[a] where q(nb) > 0 {
                if skip[nb] < q(nb) { skip[nb] += 1; skipAtom.insert(a) }
                break
            }
        }
        negAtoms += acid.filter { !skipAtom.contains($0) }
        var changed = false
        var removeH = Set<Int>()
        var surplus = negAtoms.count - qMatched
        // Only a real surplus: with more fixed positive charges than anions nothing is protonated
        // (ChEMBL keeps, for example, the sulfonate of a dye with two quaternary centres).
        if surplus > 0 {
            for i in negAtoms {
                let early = earlyAtoms.contains(m.atoms[i].symbol)
                let dH: Int
                if early { if hydrogens(i, m, without: removeH) == 0 { continue }; dH = -1 } else { dH = 1 }
                if shiftCharge(i, by: 1, hydrogens: dH, &m, removeH: &removeH) {
                    changed = true
                    surplus -= 1
                    if surplus == 0 { break }
                }
            }
        }
        var net = m.atoms.reduce(0) { $0 + $1.charge }
        if net > 0 {
            outer: for i in posH {
                while m.atoms[i].charge > 0 && net > 0 {
                    let carbonOrEarly = m.atoms[i].symbol == "C" || earlyAtoms.contains(m.atoms[i].symbol)
                    if !carbonOrEarly && hydrogens(i, m, without: removeH) == 0 { break }
                    guard shiftCharge(i, by: -1, hydrogens: carbonOrEarly ? 1 : -1, &m, removeH: &removeH) else { break }
                    changed = true
                    net -= 1
                }
                if net == 0 { break outer }
            }
        }
        if !removeH.isEmpty { m.delete(atoms: removeH) }
        return changed
    }

    /// Clears wedges on the two stereocentres of a free tartaric acid (or tartrate) fragment.
    static func flattenTartrate(_ m: inout Mol) -> Bool {
        var changed = false
        func sym(_ i: Int) -> String { m.atoms[i].symbol }
        func heavy(_ i: Int) -> [(atom: Int, bond: Int)] { m.neighbours[i].filter { !m.isH($0.atom) } }
        func isCarboxyl(_ c: Int, from: Int) -> Bool {
            let nb = heavy(c)
            guard sym(c) == "C", nb.count == 3 else { return false }
            let os = nb.filter { sym($0.atom) == "O" && heavy($0.atom).count == 1 }
            return os.count == 2 && os.contains { m.bonds[$0.bond].type == 2 } && nb.contains { $0.atom == from }
        }
        for c3 in m.atoms.indices where sym(c3) == "C" {
            let nb3 = heavy(c3)
            guard nb3.count == 3, nb3.allSatisfy({ m.bonds[$0.bond].type == 1 }),
                  nb3.contains(where: { sym($0.atom) == "O" && heavy($0.atom).count == 1 }),
                  let carboxyl = nb3.first(where: { isCarboxyl($0.atom, from: c3) }),
                  let c5 = nb3.first(where: { sym($0.atom) == "C" && $0.atom != carboxyl.atom })?.atom, c3 < c5 else { continue }
            let nb5 = heavy(c5)
            guard nb5.count == 3, nb5.allSatisfy({ m.bonds[$0.bond].type == 1 }),
                  nb5.contains(where: { sym($0.atom) == "O" && heavy($0.atom).count == 1 }),
                  nb5.contains(where: { $0.atom != c3 && isCarboxyl($0.atom, from: c5) }) else { continue }
            // The fragment must be exactly tartaric acid: 4 C and 6 O.
            let f = m.fragments()
            let members = m.atoms.indices.filter { f.of[$0] == f.of[c3] && !m.isH($0) }
            guard members.count == 10, members.filter({ sym($0) == "C" }).count == 4 else { continue }
            for (k, b) in m.bonds.enumerated() where (b.a == c3 || b.a == c5) && (b.stereo == 1 || b.stereo == 6) {
                m.setBondStereo(k, 0); changed = true
            }
        }
        return changed
    }

    /// Straightens non-ring triple bonds and allenes in 2D drawings (ChEMBL cleanup_drawing).
    static func straighten(_ m: inout Mol) -> Bool {
        guard m.atoms.allSatisfy({ abs($0.z) < 0.0001 }), m.atoms.count > 2 else { return false }
        var changed = false
        // (a, b, c): make the angle a–b–c 180° by turning the c side about b.
        var triples: [(Int, Int, Int)] = []
        for (k, bd) in m.bonds.enumerated() where bd.type == 3 && !m.ringBond[k] {
            for (a, b) in [(bd.a, bd.b), (bd.b, bd.a)] where m.degree(b) == 2 {
                if let c = m.neighbours[b].first(where: { $0.atom != a }), !m.ringBond[c.bond] { triples.append((a, b, c.atom)) }
            }
        }
        for b in m.atoms.indices where m.atoms[b].symbol == "C" && m.degree(b) == 2 {
            let nb = m.neighbours[b]
            if nb.allSatisfy({ m.bonds[$0.bond].type == 2 && !m.ringBond[$0.bond] }) { triples.append((nb[0].atom, b, nb[1].atom)) }
        }
        for (a, b, c) in triples {
            let pa = (m.atoms[a].x - m.atoms[b].x, m.atoms[a].y - m.atoms[b].y)
            let pc = (m.atoms[c].x - m.atoms[b].x, m.atoms[c].y - m.atoms[b].y)
            let la = (pa.0 * pa.0 + pa.1 * pa.1).squareRoot(), lc = (pc.0 * pc.0 + pc.1 * pc.1).squareRoot()
            guard la > 1e-6, lc > 1e-6 else { continue }
            let cosAngle = max(-1, min(1, (pa.0 * pc.0 + pa.1 * pc.1) / (la * lc)))
            guard abs(acos(cosAngle) - .pi) > 0.017 else { continue }
            // Rotate every atom on c's side (reachable from c without passing b) about b.
            var side = Set([c])
            var stack = [c]
            while let v = stack.popLast() {
                for (w, _) in m.neighbours[v] where w != b && !side.contains(w) { side.insert(w); stack.append(w) }
            }
            guard !side.contains(a) else { continue }   // c's side reaches a: in a ring after all
            let target = atan2(-pa.1, -pa.0)
            let current = atan2(pc.1, pc.0)
            let t = target - current
            let (cx, cy) = (m.atoms[b].x, m.atoms[b].y)
            for v in side {
                let dx = m.atoms[v].x - cx, dy = m.atoms[v].y - cy
                m.move(v, x: cx + dx * cos(t) - dy * sin(t), y: cy + dx * sin(t) + dy * cos(t))
            }
            changed = true
        }
        return changed
    }

    /// The ChEMBL standardiser on one kekulé record. Returns the changes made.
    static func standardise(_ m: inout Mol) -> [String] {
        var changes: [String] = []
        if m.removeSgroups() { changes.append("S-groups removed") }
        if removeHydrogens(&m) { changes.append("hydrogens removed") }
        if breakAlkaliBonds(&m) { changes.append("alkali metal bonds broken") }
        var seen: [String] = []
        for r in normalise(&m) where !seen.contains(r) { seen.append(r) }
        changes += seen
        if uncharge(&m) { changes.append("uncharged") }
        if flattenTartrate(&m) { changes.append("tartrate stereo flattened") }
        if straighten(&m) { changes.append("triple bond/allene straightened") }
        return changes
    }

    // MARK: Options and results

    struct Options: Sendable {
        var input: URL
        var output: URL
        var rejects: URL
        var sdf: Bool
        var standardise = true
        var parent = false
        var inchiChecks = true
        var addFields = true
        var rejectPenalty = 6
        var saltList: URL?
        var solventList: URL?
        var existingFields: [String] = []
        var obabel: URL?
        var workers = max(1, ProcessInfo.processInfo.activeProcessorCount)
    }

    struct Row: Identifiable, Sendable {
        let index: Int
        var title: String
        var penalty: Int
        var issues: String
        var changes: String
        var rejected: Bool
        var id: Int { index }
    }

    struct Summary: Sendable {
        var records = 0
        var accepted = 0
        var rejected = 0
        var standardised = 0        // records the standardiser changed
        var parentChanged = 0       // records get-parent changed
        var unchanged = 0
        var excluded = 0
        var kekulised = 0
        var issues: [String: Int] = [:]
        var rules: [String: Int] = [:]
        var removed: [String: Int] = [:]
        var unreadableEntries: [String] = []
        var indexSeconds = 0.0
        var processSeconds = 0.0

        mutating func add(_ o: Summary) {
            accepted += o.accepted; rejected += o.rejected; standardised += o.standardised
            parentChanged += o.parentChanged; unchanged += o.unchanged; excluded += o.excluded; kekulised += o.kekulised
            for (k, v) in o.issues { issues[k, default: 0] += v }
            for (k, v) in o.rules { rules[k, default: 0] += v }
            for (k, v) in o.removed { removed[k, default: 0] += v }
        }
    }

    struct Outcome: Sendable {
        var rows: [Row]
        var summary: Summary
    }

    static let rowLimit = 10_000
    /// Records per second per core (InChIs for every record dominate).
    static let assumedRatePerCore = 230.0
    static var assumedRate: Double { assumedRatePerCore * Double(max(1, ProcessInfo.processInfo.activeProcessorCount)) }
    static let fieldNames = ["chembl_issues", "max_penalty", "std_changes"]

    static func estimate(fileSize: Int, inchi: Bool) -> Double {
        let rate = inchi ? assumedRate : assumedRate * 4
        return Double(fileSize) / RandomSelection.indexBytesPerSecond + Double(fileSize / 2_800) / rate
    }

    /// `<input>_std.<ext>`.
    static func outputPath(for input: URL) -> String {
        let ext = input.pathExtension.isEmpty ? "sdf" : input.pathExtension
        return input.deletingPathExtension().path + "_std." + ext
    }

    /// The rejects file beside the output: `x_std.sdf` → `x_rejects.sdf`, otherwise `<output>_rejects.<ext>`.
    static func rejectsURL(for output: URL) -> URL {
        let ext = output.pathExtension.isEmpty ? "sdf" : output.pathExtension
        var base = output.deletingPathExtension().lastPathComponent
        if base.hasSuffix("_std") { base.removeLast(4) }
        return output.deletingLastPathComponent().appendingPathComponent(base + "_rejects." + ext)
    }

    // MARK: Running

    private struct BatchResult: Sendable {
        var start: Int
        var output: Data
        var rejects: Data
        var rows: [Row]
        var summary: Summary
    }

    static func run(_ o: Options,
                    progress: @escaping @Sendable (RandomSelection.Progress) -> Void) async throws -> Outcome {
        guard let obabel = o.obabel else { throw RandomSelection.SelectionError.noObabel }
        var summary = Summary()
        let size = RandomSelection.fileSize(o.input)
        let rough = estimate(fileSize: size, inchi: o.inchiChecks)

        let lists = try await SaltStripper.loadLists(salts: o.saltList, solvents: o.solventList, obabel: obabel)
        summary.unreadableEntries = lists.unreadable

        let indexStart = Date()
        progress(.init(phase: .indexing, fraction: 0, secondsLeft: rough))
        let ends = try await RandomSelection.indexRecords(o.input, sdf: o.sdf) { f in
            let elapsed = Date().timeIntervalSince(indexStart)
            let indexLeft = f > 0.02 ? elapsed * (1 - f) / f : Double(size) / RandomSelection.indexBytesPerSecond * (1 - f)
            progress(.init(phase: .indexing, fraction: f, secondsLeft: indexLeft + rough - Double(size) / RandomSelection.indexBytesPerSecond))
        }
        summary.indexSeconds = Date().timeIntervalSince(indexStart)
        summary.records = ends.count
        guard !ends.isEmpty else { throw RandomSelection.SelectionError.empty }
        let n = ends.count
        let rate0 = o.inchiChecks ? assumedRate : assumedRate * 4
        progress(.init(phase: .selecting, fraction: 0, secondsLeft: Double(n) / rate0, total: n))

        let reader = try RandomSelection.RecordReader(url: o.input, ends: ends, latin1File: FileScanner.isLatin1(o.input))
        func tempURL(_ url: URL) -> URL {
            url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString.prefix(8)).partial")
        }
        let temp = tempURL(o.output), rejectTemp = tempURL(o.rejects)
        FileManager.default.createFile(atPath: temp.path, contents: nil)
        FileManager.default.createFile(atPath: rejectTemp.path, contents: nil)
        let handle = try FileHandle(forWritingTo: temp)
        let rejectHandle = try FileHandle(forWritingTo: rejectTemp)
        let processStart = Date()
        var rows: [Row] = []
        do {
            var next = 0, completed = 0, nextToWrite = 0
            var waiting: [Int: BatchResult] = [:]
            try await withThrowingTaskGroup(of: BatchResult.self) { group in
                func launch() {
                    guard next < n else { return }
                    let start = next, end = min(n, next + 1_000)
                    next = end
                    group.addTask { try await process(start ..< end, reader: reader, lists: lists, options: o, obabel: obabel) }
                }
                for _ in 0 ..< o.workers { launch() }
                while let r = try await group.next() {
                    waiting[r.start] = r
                    while let ready = waiting.removeValue(forKey: nextToWrite) {
                        try handle.write(contentsOf: ready.output)
                        try rejectHandle.write(contentsOf: ready.rejects)
                        summary.add(ready.summary)
                        for row in ready.rows where rows.count < rowLimit { rows.append(row) }
                        nextToWrite = min(n, ready.start + 1_000)
                    }
                    completed += r.summary.records
                    let elapsed = Date().timeIntervalSince(processStart)
                    let rate = elapsed > 0.5 && completed > 0 ? Double(completed) / elapsed : rate0
                    progress(.init(phase: .selecting, fraction: Double(completed) / Double(n),
                                   secondsLeft: Double(n - completed) / rate,
                                   examined: completed, accepted: summary.standardised + summary.parentChanged, total: n))
                    try Task.checkCancellation()
                    launch()
                }
            }
            try Task.checkCancellation()
            try handle.close()
            try rejectHandle.close()
            for (t, url) in [(temp, o.output), (rejectTemp, o.rejects)] {
                if url == o.rejects && summary.rejected == 0 {
                    try? FileManager.default.removeItem(at: t)
                    continue
                }
                if FileManager.default.fileExists(atPath: url.path) {
                    _ = try FileManager.default.replaceItemAt(url, withItemAt: t)
                } else {
                    try FileManager.default.moveItem(at: t, to: url)
                }
            }
        } catch {
            try? handle.close(); try? rejectHandle.close()
            try? FileManager.default.removeItem(at: temp); try? FileManager.default.removeItem(at: rejectTemp)
            throw error
        }
        summary.processSeconds = Date().timeIntervalSince(processStart)
        return Outcome(rows: rows, summary: summary)
    }

    /// One record on its way through a batch.
    private struct Work {
        let source: RecordText
        var original: String { source.text }
        var title = ""
        var smilesRest: Substring = ""
        var molText: String?         // the connection table worked on (SDF, or from SMILES)
        var mol: Mol?
        var issues: [Issue] = []
        var changes: [String] = []
        var removedNames: [String] = []
        var excluded = false
        var rejected = false
        var kekulised = false
        var empty = false
        var smilesFailed = false
    }

    /// "InChI=… slot" on stdout; warnings as "  slot :message" on stderr.
    static func inchis(_ items: [(slot: Int, text: String)], obabel: URL) async throws -> (inchi: [Int: String], warnings: [Int: [String]]) {
        var values: [Int: String] = [:]
        var warnings: [Int: [String]] = [:]
        var pending = items
        while !pending.isEmpty {
            try Task.checkCancellation()
            let result = try await ProcessRunner.run(obabel, ["-isdf", "-", "-e", "-oinchi", "-xt"],
                                                     stdin: Data(pending.map(\.text).joined().utf8))
            try Task.checkCancellation()
            for line in result.errorOutput.split(separator: "\n") {
                let t = line.trimmingCharacters(in: .whitespaces)
                guard let colon = t.firstIndex(of: ":"), let slot = Int(t[..<colon].trimmingCharacters(in: .whitespaces)) else { continue }
                warnings[slot, default: []].append(String(t[t.index(after: colon)...]).trimmingCharacters(in: .whitespaces))
            }
            let position = Dictionary(pending.enumerated().map { ($1.slot, $0) }, uniquingKeysWith: { a, _ in a })
            var last = -1
            for (slot, value) in SaltStripper.parseKeyLines(result.output) {
                guard let pos = position[slot], values[slot] == nil else { continue }
                values[slot] = value
                last = max(last, pos)
            }
            if last + 2 >= pending.count { break }
            pending = Array(pending[(last + 2)...])
        }
        return (values, warnings)
    }

    private static func process(_ range: Range<Int>, reader: RandomSelection.RecordReader, lists: SaltStripper.Lists,
                                options o: Options, obabel: URL) async throws -> BatchResult {
        var r = BatchResult(start: range.lowerBound, output: Data(), rejects: Data(), rows: [], summary: Summary())
        r.summary.records = range.count
        var work: [Work] = []
        work.reserveCapacity(range.count)

        // 1. Read; SMILES are turned into connection tables by Open Babel.
        var smilesItems: [(slot: Int, text: String)] = []
        for k in range {
            let source = reader.text(k), text = source.text
            var w = Work(source: source)
            if text.allSatisfy({ $0.isWhitespace }) { w.empty = true; work.append(w); continue }
            if o.sdf {
                w.title = RandomSelection.sdTitle(text)
                if w.title.isEmpty { w.title = RandomSelection.firstFieldValue(text) ?? "" }
                w.molText = text
            } else {
                let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
                let smiles = line.prefix { $0 != " " && $0 != "\t" }
                w.smilesRest = line[smiles.endIndex...].drop { $0 == " " || $0 == "\t" }
                w.title = String(w.smilesRest)
                smilesItems.append((work.count, "\(smiles) \(work.count)\n"))
            }
            work.append(w)
        }
        if !smilesItems.isEmpty {
            let sd = try await SaltStripper.runBySlot(smilesItems, args: ["-ismi", "-", "-e", "-osdf"], obabel: obabel,
                                                      parse: SaltStripper.parseSDRecords)
            for (slot, _) in smilesItems {
                if let t = sd[slot] { work[slot].molText = t } else { work[slot].smilesFailed = true }
            }
        }

        // 2. Native checks.
        for i in work.indices where !work[i].empty {
            if work[i].smilesFailed { work[i].issues = [Issue(penalty: 7, message: "Illegal input")]; continue }
            guard let text = work[i].molText else { continue }
            let m = Mol(text)
            work[i].mol = m
            work[i].issues = check(text, mol: m, coordinates: o.sdf)
            if let m, excluded(m) { work[i].excluded = true }
        }

        // 3. InChI checks.
        if o.inchiChecks {
            var items: [(slot: Int, text: String)] = []
            for i in work.indices where work[i].mol != nil {
                items.append((i, RandomSelection.withTitle(work[i].molText!, String(i))))
            }
            if !items.isEmpty {
                let (inchi, warnings) = try await inchis(items, obabel: obabel)
                for (i, _) in items {
                    work[i].issues += inchiIssues(inchi: inchi[i], warnings: warnings[i] ?? [], mol: o.sdf ? work[i].mol : nil)
                }
            }
        }

        // 4. Reject; kekulise what is left to standardise.
        var kekule: [(slot: Int, text: String)] = []
        for i in work.indices where !work[i].empty {
            let top = work[i].issues.map(\.penalty).max() ?? 0
            if top >= o.rejectPenalty || work[i].mol == nil { work[i].rejected = true; continue }
            if o.standardise && !work[i].excluded, let m = work[i].mol, m.bonds.contains(where: { $0.type == 4 }) {
                kekule.append((i, RandomSelection.withTitle(work[i].molText!, String(i))))
            }
        }
        if !kekule.isEmpty {
            let out = try await SaltStripper.runBySlot(kekule, args: ["-isdf", "-", "-e", "-osdf"], obabel: obabel,
                                                       parse: SaltStripper.parseSDRecords)
            for (i, _) in kekule {
                guard let t = out[i], let m = Mol(SaltStripper.withHeader(of: work[i].molText!, on: t)),
                      !m.bonds.contains(where: { $0.type == 4 }) else { continue }
                var km = m
                km.modified = true
                work[i].mol = km
                work[i].kekulised = true
                work[i].changes.append("kekulised")
            }
        }

        // 5. Standardise.
        if o.standardise {
            for i in work.indices where !work[i].rejected && !work[i].empty && !work[i].excluded {
                guard var m = work[i].mol else { continue }
                if m.bonds.contains(where: { $0.type == 4 }) { continue }   // couldn't kekulise
                work[i].changes += standardise(&m)
                work[i].mol = m
            }
        }

        // 6. Fragments on the lists (information, and the parent).
        var candidates: [(slot: Int, text: String)] = []
        var owner: [(record: Int, fragment: Int)] = []
        var fragmentOf: [Int: [Int]] = [:]
        var fragmentCount: [Int: Int] = [:]
        for i in work.indices where !work[i].empty {
            guard let m = work[i].mol else { continue }
            let f = m.fragments()
            guard f.count > 1 else { continue }
            fragmentOf[i] = f.of; fragmentCount[i] = f.count
            for frag in 0 ..< f.count {
                var counts: [String: Int] = [:]
                for (a, l) in f.of.enumerated() where l == frag { counts[m.atoms[a].symbol, default: 0] += 1 }
                guard lists.signatures.contains(SaltStripper.signature(counts)) else { continue }
                var copy = m
                copy.delete(atoms: Set(f.of.indices.filter { f.of[$0] != frag }))
                copy.modified = true
                var text = copy.text(title: String(candidates.count))
                if let end = text.range(of: "M  END") { text = String(text[..<end.upperBound]) + "\n$$$$\n" }
                candidates.append((candidates.count, text))
                owner.append((i, frag))
            }
        }
        var saltName: [Int: [Int: String]] = [:], solventName: [Int: [Int: String]] = [:]
        if !candidates.isEmpty {
            let keys = try await SaltStripper.runBySlot(candidates, args: ["-isdf", "-", "-e"] + SaltStripper.keyArguments,
                                                        obabel: obabel, parse: SaltStripper.parseKeyLines)
            for (slot, ow) in owner.enumerated() {
                guard let key = keys[slot] else { continue }
                if let name = lists.salts[key] { saltName[ow.record, default: [:]][ow.fragment] = name }
                if let name = lists.solvents[key] { solventName[ow.record, default: [:]][ow.fragment] = name }
            }
        }
        for i in Set(saltName.keys).union(solventName.keys) {
            var names: [String] = []
            for (_, v) in (saltName[i] ?? [:]).merging(solventName[i] ?? [:], uniquingKeysWith: { a, _ in a }).sorted(by: { $0.key < $1.key }) {
                if !names.contains(v) { names.append(v) }
            }
            for nm in names { work[i].issues.append(Issue(penalty: 0, message: "\(nm) is present")) }
        }

        // 7. Get parent: isotopes, solvents, salts (unless that removes everything), uncharge.
        if o.parent {
            for i in work.indices where !work[i].rejected && !work[i].empty {
                guard var m = work[i].mol else { continue }
                var steps: [String] = []
                if !work[i].excluded {
                    let had = m.atoms.contains { $0.isotope != 0 }
                    m.removeIsotopes()
                    if had { steps.append("isotopes removed") }
                }
                if let f = fragmentOf[i], let count = fragmentCount[i] {
                    var remove = Set<Int>()
                    var names: [Int: String] = [:]
                    let solvents = solventName[i] ?? [:]
                    if !solvents.isEmpty && solvents.count < count {
                        for (fr, nm) in solvents { remove.insert(fr); names[fr] = nm }
                    }
                    if !work[i].excluded {
                        let left = (0 ..< count).filter { !remove.contains($0) }
                        let salts = (saltName[i] ?? [:]).filter { left.contains($0.key) }
                        if !salts.isEmpty && salts.count < left.count {
                            for (fr, nm) in salts { remove.insert(fr); names[fr] = nm }
                        }
                    }
                    if !remove.isEmpty {
                        m.delete(atoms: Set(f.indices.filter { remove.contains(f[$0]) }))
                        work[i].removedNames = names.keys.sorted().compactMap { names[$0] }
                        steps.append("removed " + SaltStripper.describe(work[i].removedNames))
                    }
                }
                if !work[i].excluded && !(excluded(m)) && uncharge(&m) { steps.append("parent uncharged") }
                work[i].changes += steps
                work[i].mol = m
            }
        }

        // 8. Write.
        let sdFields = o.sdf
        let replaced = fieldNames.filter { o.existingFields.contains($0) }
        var smilesBack: [(slot: Int, text: String)] = []
        for i in work.indices where !work[i].empty && !work[i].rejected && !o.sdf {
            guard let m = work[i].mol else { continue }
            if m.modified { smilesBack.append((i, m.text(title: String(i)))) }
        }
        var smilesOut: [Int: String] = [:]
        if !smilesBack.isEmpty {
            smilesOut = try await SaltStripper.runBySlot(smilesBack, args: ["-isdf", "-", "-e", "-ocan"], obabel: obabel,
                                                         parse: SaltStripper.parseSmilesLines)
        }
        for (offset, w) in work.enumerated() {
            if w.empty { continue }
            let issues = w.issues.sorted { $0.penalty != $1.penalty ? $0.penalty > $1.penalty : $0.message < $1.message }
            let top = issues.first?.penalty ?? 0
            let issueText = issues.map(\.text).joined(separator: "; ")
            let std = w.changes.filter { !$0.hasPrefix("removed ") && $0 != "isotopes removed" && $0 != "parent uncharged" }
            let parentSteps = w.changes.filter { $0.hasPrefix("removed ") || $0 == "isotopes removed" || $0 == "parent uncharged" }
            var changeText = w.changes.joined(separator: "; ")
            if w.excluded { changeText = (["excluded (metal or boron): not standardised"] + w.changes).joined(separator: "; ") }

            for issue in issues { r.summary.issues[issue.text, default: 0] += 1 }
            if w.excluded { r.summary.excluded += 1 }
            if w.kekulised { r.summary.kekulised += 1 }
            var text: String
            if w.rejected {
                r.summary.rejected += 1
                text = w.original
            } else {
                r.summary.accepted += 1
                if !std.isEmpty { r.summary.standardised += 1 }
                if !parentSteps.isEmpty { r.summary.parentChanged += 1 }
                if w.changes.isEmpty { r.summary.unchanged += 1 }
                for c in w.changes where !c.hasPrefix("removed ") { r.summary.rules[c, default: 0] += 1 }
                for nm in w.removedNames { r.summary.removed[nm, default: 0] += 1 }
                if o.sdf {
                    text = w.mol?.text() ?? w.original
                } else if let s = smilesOut[offset] {
                    text = s + (w.smilesRest.isEmpty ? "" : " " + w.smilesRest) + "\n"
                } else {
                    text = w.original
                }
            }
            if !issues.isEmpty || !w.changes.isEmpty || w.rejected || w.excluded {
                r.rows.append(Row(index: range.lowerBound + offset, title: w.title, penalty: top, issues: issueText,
                                  changes: changeText, rejected: w.rejected))
            }
            if o.addFields {
                if sdFields {
                    if !replaced.isEmpty { text = DuplicateCheck.removingFields(replaced, from: text) }
                    text = RandomSelection.addingFields([("chembl_issues", issueText), ("max_penalty", String(top)),
                                                         ("std_changes", w.rejected ? "rejected" : changeText)], to: text)
                } else {
                    var values = ["max_penalty=\(top)"]
                    if !issueText.isEmpty { values.append("issues=" + issueText.replacingOccurrences(of: " ", with: "_")) }
                    if !changeText.isEmpty && !w.rejected { values.append("changes=" + changeText.replacingOccurrences(of: " ", with: "_")) }
                    text = RandomSelection.addingToSmilesTitle(values, to: text)
                }
            }
            if !text.hasSuffix("\n") { text += "\n" }
            if w.rejected { r.rejects.append(w.source.data(text)) } else { r.output.append(w.source.data(text)) }
        }
        return r
    }
}
