//
//  SaltStripper.swift
//  iBabel
//
//  Writes the parent molecule of each record, following the ChEMBL Structure Pipeline
//  (Bento et al., J Cheminform 2020, 12:51):
//    1. fragments on the salt list are removed, unless that would remove every fragment;
//    2. the same for the solvent list, on what is left;
//    3. what is left is neutralised (Open Babel --neutralize), unless that would leave a
//       net charge on a molecule that had none.
//  A fragment matches a list entry only when it is the same whole structure: both are
//  compared as InChI ignoring charge, protonation and stereo (after neutralising), so a
//  salt never matches part of a larger molecule.
//
//  Fragments are found natively (V2000 molfile bonds, or SMILES "." parts) and removed
//  natively, keeping coordinates and SD fields. Only fragments whose heavy atoms match a
//  list entry's are sent to Open Babel for their InChI, and only records still carrying
//  charges are sent to be neutralised, so most records never leave Swift.
//

import Foundation

enum SaltStripper {

    // MARK: Lists

    enum ListKind: String, CaseIterable, Sendable {
        case salts, solvents
        var fileName: String { rawValue + ".smi" }
        var title: String { self == .salts ? "Salts" : "Solvents" }
    }

    struct ListEntry: Equatable, Sendable {
        var name: String
        var smiles: String
    }

    /// `name<TAB>SMILES` lines; `#` starts a comment. Without a tab the SMILES is the last word.
    static func parseList(_ text: String) -> [ListEntry] {
        text.split(whereSeparator: \.isNewline).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
            let cut = line.lastIndex(of: "\t") ?? line.lastIndex(of: " ")
            guard let cut else { return ListEntry(name: line, smiles: line) }
            let name = line[..<cut].trimmingCharacters(in: .whitespaces)
            let smiles = line[line.index(after: cut)...].trimmingCharacters(in: .whitespaces)
            guard !smiles.isEmpty else { return nil }
            return ListEntry(name: name.isEmpty ? smiles : name, smiles: smiles)
        }
    }

    /// The editable copies live in Application Support; the app bundle holds the defaults.
    static var userListFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("iBabel", isDirectory: true)
    }

    static func defaultListURL(_ kind: ListKind) -> URL? {
        Bundle.main.url(forResource: kind.rawValue, withExtension: "smi", subdirectory: "ParentLists")
    }

    /// The user's copy of a list, made from the default the first time it is needed.
    static func userListURL(_ kind: ListKind) throws -> URL {
        let url = userListFolder.appendingPathComponent(kind.fileName)
        if !FileManager.default.fileExists(atPath: url.path) { try restoreDefault(kind) }
        return url
    }

    static func restoreDefault(_ kind: ListKind) throws {
        guard let source = defaultListURL(kind) else { throw StripError.noDefaultList(kind.fileName) }
        try FileManager.default.createDirectory(at: userListFolder, withIntermediateDirectories: true)
        let url = userListFolder.appendingPathComponent(kind.fileName)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        try FileManager.default.copyItem(at: source, to: url)
    }

    /// List keys: InChI (no charge, protonation or stereo) → entry name, for each list.
    struct Lists: Sendable {
        var salts: [String: String] = [:]
        var solvents: [String: String] = [:]
        /// Heavy-atom compositions of every entry, to skip fragments that can't match.
        var signatures: Set<String> = []
        var saltEntries = 0
        var solventEntries = 0
        /// Entries Open Babel could not read ("name  SMILES").
        var unreadable: [String] = []
    }

    static let keyArguments = ["--neutralize", "-oinchi", "-xT", "/nochg/nostereo", "-xt"]

    /// Reads the lists and calculates their keys. A list entry with several parts ("A.B")
    /// contributes each part.
    static func loadLists(salts: URL?, solvents: URL?, obabel: URL) async throws -> Lists {
        var lists = Lists()
        var items: [(slot: Int, text: String)] = []
        var owner: [Int: (ListKind, ListEntry)] = [:]
        for (kind, url) in [(ListKind.salts, salts), (.solvents, solvents)] {
            guard let url else { continue }
            let entries = parseList(try String(contentsOf: url, encoding: .utf8))
            if kind == .salts { lists.saltEntries = entries.count } else { lists.solventEntries = entries.count }
            for e in entries {
                for part in e.smiles.split(separator: ".") where !part.isEmpty {
                    let slot = items.count
                    items.append((slot, "\(part) \(slot)\n"))
                    owner[slot] = (kind, e)
                }
            }
        }
        let keys = try await runBySlot(items, args: ["-ismi", "-", "-e"] + keyArguments, obabel: obabel, parse: parseKeyLines)
        var bad: [String] = []
        for (slot, _) in items {
            guard let (kind, entry) = owner[slot] else { continue }
            guard let key = keys[slot] else { bad.append("\(entry.name)  \(entry.smiles)"); continue }
            if kind == .salts { if lists.salts[key] == nil { lists.salts[key] = entry.name } }
            else if lists.solvents[key] == nil { lists.solvents[key] = entry.name }
            lists.signatures.insert(signature(ofInChI: key))
        }
        var seen = Set<String>()
        lists.unreadable = bad.filter { seen.insert($0).inserted }
        return lists
    }

    // MARK: Heavy-atom signatures

    /// Heavy-atom composition, e.g. "C2O2"; hydrogens (H, D, T) are left out.
    static func signature(_ counts: [String: Int]) -> String {
        counts.filter { $0.key != "H" && $0.key != "D" && $0.key != "T" && $0.value > 0 }
            .sorted { $0.key < $1.key }
            .map { $0.value == 1 ? $0.key : "\($0.key)\($0.value)" }.joined()
    }

    /// The signature of an InChI's formula layer ("InChI=1S/C2H4O2/c…" → "C2O2").
    static func signature(ofInChI inchi: String) -> String {
        guard let slash = inchi.firstIndex(of: "/") else { return "" }
        let formula = inchi[inchi.index(after: slash)...].prefix { $0 != "/" }
        var counts: [String: Int] = [:]
        for component in formula.split(separator: ".") {
            var c = Substring(component)
            let multiplier = Int(c.prefix { $0.isNumber }) ?? 1
            c = c.drop { $0.isNumber }
            var i = c.startIndex
            while i < c.endIndex {
                guard c[i].isUppercase else { i = c.index(after: i); continue }
                var j = c.index(after: i)
                while j < c.endIndex, c[j].isLowercase { j = c.index(after: j) }
                let element = String(c[i ..< j])
                var k = j
                while k < c.endIndex, c[k].isNumber { k = c.index(after: k) }
                counts[element, default: 0] += (Int(c[j ..< k]) ?? 1) * multiplier
                i = k
            }
        }
        return signature(counts)
    }

    // MARK: Molfiles (V2000)

    /// A V2000 record split into its blocks, with fragments (connected components) found
    /// from the bonds. Lines keep any trailing "\r".
    struct Molfile {
        var header: [Substring]
        var counts: Substring
        var atoms: [Substring]
        var bonds: [Substring]
        var bondAtoms: [(Int, Int)]
        /// Bond orders (aromatic 1.5; query bonds 1).
        var bondOrders: [Double]
        var properties: [Substring]
        /// From the "M  END" line to the end of the record (SD fields and $$$$).
        var tail: Substring
        var symbols: [String]
        /// Formal charge per atom (M  CHG when present, otherwise the atom block).
        var charges: [Int]
        var fragment: [Int]
        var fragmentCount: Int

        init?(_ record: String) {
            // Split on bytes: splitting by Character (grapheme clusters) is several times slower.
            let lines = record.utf8.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false).map { Substring($0) }
            guard lines.count >= 5 else { return nil }
            let countsLine = lines[3]
            guard !countsLine.contains("V3000"), countsLine.utf8.count >= 6,
                  let na = Self.int(countsLine.utf8.prefix(3)),
                  let nb = Self.int(countsLine.utf8.dropFirst(3).prefix(3)),
                  lines.count > 4 + na + nb else { return nil }
            var endLine = -1
            for i in (4 + na + nb) ..< lines.count where lines[i].hasPrefix("M  END") { endLine = i; break }
            guard endLine >= 0 else { return nil }
            let atomLines = Array(lines[4 ..< 4 + na])
            let bondLines = Array(lines[4 + na ..< 4 + na + nb])
            let propertyLines = Array(lines[(4 + na + nb) ..< endLine])

            var symbols: [String] = []
            symbols.reserveCapacity(na)
            var blockCharges = [Int](repeating: 0, count: na)
            for (i, line) in atomLines.enumerated() {
                let u = line.utf8
                guard u.count >= 34 else { return nil }
                symbols.append(String(decoding: u.dropFirst(31).prefix(3), as: UTF8.self).trimmingCharacters(in: .whitespaces))
                if let code = Self.int(u.dropFirst(36).prefix(3)) {
                    blockCharges[i] = [0, 3, 2, 1, 0, -1, -2, -3][max(0, min(7, code))]
                }
            }
            var bondAtoms: [(Int, Int)] = []
            var bondOrders: [Double] = []
            bondAtoms.reserveCapacity(nb)
            bondOrders.reserveCapacity(nb)
            for line in bondLines {
                guard let a = Self.int(line.utf8.prefix(3)), let b = Self.int(line.utf8.dropFirst(3).prefix(3)),
                      a >= 1, b >= 1, a <= na, b <= na else { return nil }
                bondAtoms.append((a - 1, b - 1))
                switch Self.int(line.utf8.dropFirst(6).prefix(3)) {
                case 2: bondOrders.append(2)
                case 3: bondOrders.append(3)
                case 4: bondOrders.append(1.5)
                default: bondOrders.append(1)
                }
            }
            // M  CHG lines replace every charge in the atom block.
            var propertyCharges: [Int]?
            for line in propertyLines where line.hasPrefix("M  CHG") {
                if propertyCharges == nil { propertyCharges = [Int](repeating: 0, count: na) }
                for (atom, value) in Self.pairs(line) where atom >= 1 && atom <= na { propertyCharges![atom - 1] = value }
            }

            // Connected components.
            var parent = Array(0 ..< na)
            func find(_ x: Int) -> Int { var x = x; while parent[x] != x { parent[x] = parent[parent[x]]; x = parent[x] }; return x }
            for (a, b) in bondAtoms { let ra = find(a), rb = find(b); if ra != rb { parent[max(ra, rb)] = min(ra, rb) } }
            var label = [Int](repeating: -1, count: na)
            var fragment = [Int](repeating: 0, count: na)
            var count = 0
            for i in 0 ..< na {
                let root = find(i)
                if label[root] < 0 { label[root] = count; count += 1 }
                fragment[i] = label[root]
            }

            self.header = Array(lines[0 ..< 3])
            self.counts = countsLine
            self.atoms = atomLines
            self.bonds = bondLines
            self.bondAtoms = bondAtoms
            self.bondOrders = bondOrders
            self.properties = propertyLines
            self.tail = record[lines[endLine].startIndex...]
            self.symbols = symbols
            self.charges = propertyCharges ?? blockCharges
            self.fragment = fragment
            self.fragmentCount = count
        }

        /// A right-aligned integer field ("  3", " -1"); nil when blank or not a number.
        static func int<S: Sequence>(_ bytes: S) -> Int? where S.Element == UInt8 {
            var value = 0, sign = 1, digits = 0
            for b in bytes {
                if b == 32 || b == 13 { continue }
                if b == 45 && digits == 0 { sign = -1; continue }
                guard b >= 48 && b <= 57 else { return nil }
                value = value * 10 + Int(b - 48); digits += 1
            }
            return digits > 0 ? sign * value : nil
        }

        /// (atom, value) pairs of an "M  CHG/ISO/RAD" line.
        static func pairs(_ line: Substring) -> [(Int, Int)] {
            let tokens = line.split(separator: " ").dropFirst(3).compactMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            return stride(from: 0, to: tokens.count - 1, by: 2).map { (tokens[$0], tokens[$0 + 1]) }
        }

        /// Bond-order sums, hydrogen neighbours and positively charged neighbours of the kept atoms.
        private func neighbourhood(_ keep: [Bool]) -> (sum: [Double], hydrogens: [Int], positive: [Bool]) {
            var sum = [Double](repeating: 0, count: symbols.count)
            var hydrogens = [Int](repeating: 0, count: symbols.count)
            var positive = [Bool](repeating: false, count: symbols.count)
            for (k, (a, b)) in bondAtoms.enumerated() where keep[a] && keep[b] {
                sum[a] += bondOrders[k]; sum[b] += bondOrders[k]
                if symbols[b] == "H" { hydrogens[a] += 1 }
                if symbols[a] == "H" { hydrogens[b] += 1 }
                if charges[b] > 0 { positive[a] = true }
                if charges[a] > 0 { positive[b] = true }
            }
            return (sum, hydrogens, positive)
        }

        /// True when some charge on the kept atoms can be neutralised by moving a hydrogen: a
        /// positive atom that carries one, or a negative atom not bonded to a positive atom.
        /// Nitro groups, N-oxides and quaternary ammonium can't be, so they never reach Open Babel.
        func hasNeutralisableCharge(keeping keep: [Bool]) -> Bool {
            guard charges.contains(where: { $0 != 0 }) else { return false }
            let n = neighbourhood(keep)
            for i in symbols.indices where keep[i] && charges[i] != 0 {
                if charges[i] < 0 { if !n.positive[i] { return true }; continue }
                if n.hydrogens[i] > 0 { return true }
                let full: Double? = ["N": 4, "P": 4, "O": 3, "S": 3, "As": 4][symbols[i]]
                if let full, charges[i] == 1, n.sum[i] < full - 0.01 { return true }   // implicit H
            }
            return false
        }

        /// True when the kept atoms have all their hydrogens drawn (every carbon has four bonds),
        /// as in 3D files; such records get their hydrogens back after neutralising.
        func allHydrogensExplicit(keeping keep: [Bool]) -> Bool {
            guard symbols.indices.contains(where: { keep[$0] && symbols[$0] == "H" }) else { return false }
            let n = neighbourhood(keep)
            return !symbols.indices.contains { keep[$0] && symbols[$0] == "C" && charges[$0] == 0 && n.sum[$0] < 3.99 }
        }

        func signature(ofFragment f: Int) -> String {
            var counts: [String: Int] = [:]
            for (i, s) in symbols.enumerated() where fragment[i] == f { counts[s, default: 0] += 1 }
            return SaltStripper.signature(counts)
        }

        /// The record with only the atoms in `keep`, renumbered. Charge, isotope and radical
        /// lines and atom aliases/values are renumbered; other property lines refer to atoms
        /// in ways that can't be safely renumbered, so they are dropped (`dropped` is set).
        /// With `tail` nil the record ends at "M  END" plus `$$$$` (a bare fragment).
        func text(keeping keep: [Bool], title: String? = nil, tail newTail: String? = nil,
                  dropped: inout Bool) -> String {
            var number = [Int](repeating: 0, count: keep.count)
            var n = 0
            for i in keep.indices where keep[i] { n += 1; number[i] = n }
            var out: [String] = []
            out.append(title ?? String(header[0]))
            out.append(String(header[1])); out.append(String(header[2]))
            var keptBonds: [String] = []
            for (k, (a, b)) in bondAtoms.enumerated() where keep[a] && keep[b] {
                keptBonds.append(String(format: "%3d%3d", number[a], number[b]) + bonds[k].dropFirst(6))
            }
            out.append(String(format: "%3d%3d", n, keptBonds.count) + counts.dropFirst(6))
            for (i, line) in atoms.enumerated() where keep[i] { out.append(String(line)) }
            out.append(contentsOf: keptBonds)
            var i = 0
            while i < properties.count {
                let line = properties[i]
                let cr = line.hasSuffix("\r") ? "\r" : ""
                if line.hasPrefix("M  CHG") || line.hasPrefix("M  ISO") || line.hasPrefix("M  RAD") {
                    let kept = Self.pairs(line).filter { $0.0 >= 1 && $0.0 <= keep.count && keep[$0.0 - 1] }
                    for start in stride(from: 0, to: kept.count, by: 8) {
                        let chunk = kept[start ..< min(start + 8, kept.count)]
                        out.append(String(line.prefix(6)) + String(format: "%3d", chunk.count)
                                   + chunk.map { String(format: " %3d %3d", number[$0.0 - 1], $0.1) }.joined() + cr)
                    }
                    i += 1
                } else if line.hasPrefix("A  ") || line.hasPrefix("V  ") {
                    let atom = Int(line.dropFirst(3).prefix(3).trimmingCharacters(in: .whitespaces)) ?? 0
                    let twoLines = line.hasPrefix("A  ")
                    if atom >= 1 && atom <= keep.count && keep[atom - 1] {
                        out.append(String(line.prefix(3)) + String(format: "%3d", number[atom - 1]) + line.dropFirst(6))
                        if twoLines && i + 1 < properties.count { out.append(String(properties[i + 1])) }
                    }
                    i += twoLines ? 2 : 1
                } else {
                    dropped = true
                    i += 1
                }
            }
            var result = out.joined(separator: "\n") + "\n"
            if let newTail { result += newTail } else { result += String(tail) }
            if !result.hasSuffix("\n") { result += "\n" }
            return result
        }
    }

    // MARK: SMILES

    /// Heavy-atom signature and charges of one SMILES fragment. `neutralisable` is a quick test
    /// that some charge can be neutralised: a positive atom with H, or more negative atoms than
    /// positive atoms without H to pair with (so nitro groups and N-oxides don't count).
    static func smilesInfo(_ s: Substring) -> (signature: String, net: Int, absolute: Int, neutralisable: Bool) {
        var counts: [String: Int] = [:]
        var net = 0, absolute = 0
        var positiveWithH = 0, positiveNoH = 0, negative = 0
        let c = Array(s)
        var i = 0
        let organic: Set<Character> = ["B", "C", "N", "O", "P", "S", "F", "I"]
        let aromatic: Set<Character> = ["b", "c", "n", "o", "p", "s"]
        while i < c.count {
            let ch = c[i]
            if ch == "[" {
                var j = i + 1
                while j < c.count, c[j].isNumber { j += 1 }
                var element = ""
                if j < c.count {
                    if c[j].isUppercase {
                        element = String(c[j]); j += 1
                        if j < c.count, c[j].isLowercase { element.append(c[j]); j += 1 }
                    } else if c[j].isLowercase {
                        element = String(c[j]).uppercased(); j += 1
                        if j < c.count, c[j].isLowercase, ["se", "as", "te"].contains(element.lowercased() + String(c[j])) {
                            element.append(c[j]); j += 1
                        }
                    } else if c[j] == "*" { element = "*"; j += 1 }
                }
                if !element.isEmpty { counts[element, default: 0] += 1 }
                var charge = 0
                var hasH = false
                while j < c.count, c[j] != "]" {
                    if c[j] == "H" { hasH = true }
                    if c[j] == "+" || c[j] == "-" {
                        let sign = c[j] == "+" ? 1 : -1
                        var k = j + 1
                        while k < c.count, c[k].isNumber { k += 1 }
                        if k > j + 1 { charge += sign * (Int(String(c[(j + 1) ..< k])) ?? 1); j = k; continue }
                        charge += sign
                    }
                    j += 1
                }
                net += charge; absolute += abs(charge)
                if charge > 0 { if hasH { positiveWithH += 1 } else { positiveNoH += 1 } }
                if charge < 0 { negative += 1 }
                i = j + 1
            } else if ch == "C", i + 1 < c.count, c[i + 1] == "l" { counts["Cl", default: 0] += 1; i += 2 }
            else if ch == "B", i + 1 < c.count, c[i + 1] == "r" { counts["Br", default: 0] += 1; i += 2 }
            else if organic.contains(ch) { counts[String(ch), default: 0] += 1; i += 1 }
            else if aromatic.contains(ch) { counts[ch.uppercased(), default: 0] += 1; i += 1 }
            else if ch == "*" { counts["*", default: 0] += 1; i += 1 }
            else { i += 1 }
        }
        return (signature(counts), net, absolute, positiveWithH > 0 || negative > positiveNoH)
    }

    // MARK: Open Babel by slot

    /// Runs Open Babel over records that carry their slot number as the title, and returns the
    /// parsed value per slot. Open Babel stops reading SMILES at the first one it can't parse,
    /// and may crash on a bad record, so when the output stops short the record after the last
    /// one seen is skipped and the rest are run again.
    static func runBySlot(_ items: [(slot: Int, text: String)], args: [String], obabel: URL,
                          parse: (String) -> [(Int, String)]) async throws -> [Int: String] {
        var values: [Int: String] = [:]
        var pending = items
        while !pending.isEmpty {
            try Task.checkCancellation()
            let input = pending.map(\.text).joined()
            let result = try await ProcessRunner.run(obabel, args, stdin: Data(input.utf8))
            try Task.checkCancellation()
            let position = Dictionary(pending.enumerated().map { ($1.slot, $0) }, uniquingKeysWith: { a, _ in a })
            var last = -1
            for (slot, value) in parse(result.output) {
                guard let pos = position[slot], values[slot] == nil else { continue }
                values[slot] = value
                last = max(last, pos)
            }
            // Done when it got to the end, or only the last record is missing.
            if last + 2 >= pending.count { break }
            // Skip the record it stopped on and run the rest again.
            pending = Array(pending[(last + 2)...])
        }
        return values
    }

    /// "InChI=1S/… slot" lines.
    static func parseKeyLines(_ output: String) -> [(Int, String)] {
        output.split(separator: "\n").compactMap { line in
            let l = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard l.hasPrefix("InChI="), let gap = l.lastIndex(where: { $0 == " " || $0 == "\t" }),
                  let slot = Int(l[l.index(after: gap)...]) else { return nil }
            return (slot, String(l[..<gap]).trimmingCharacters(in: .whitespaces))
        }
    }

    /// SD records whose title line is the slot.
    static func parseSDRecords(_ output: String) -> [(Int, String)] {
        output.components(separatedBy: "$$$$\n").compactMap { chunk in
            guard !chunk.allSatisfy({ $0.isWhitespace }) else { return nil }
            let title = chunk.prefix { $0 != "\n" && $0 != "\r" }.trimmingCharacters(in: .whitespaces)
            guard let slot = Int(title) else { return nil }
            return (slot, chunk + "$$$$\n")
        }
    }

    /// "SMILES<TAB>slot" lines.
    static func parseSmilesLines(_ output: String) -> [(Int, String)] {
        output.split(separator: "\n").compactMap { line in
            let l = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let gap = l.lastIndex(where: { $0 == " " || $0 == "\t" }),
                  let slot = Int(l[l.index(after: gap)...]) else { return nil }
            return (slot, String(l[..<gap]).trimmingCharacters(in: .whitespaces))
        }
    }

    // MARK: Options and results

    struct Options: Sendable {
        var input: URL
        var output: URL
        var sdf: Bool
        var stripSalts = true
        var stripSolvents = true
        var neutralise = true
        var addFields = true
        var saltList: URL?
        var solventList: URL?
        var existingFields: [String] = []
        var obabel: URL?
        var workers = max(1, ProcessInfo.processInfo.activeProcessorCount)
    }

    struct Changed: Identifiable, Sendable {
        let index: Int
        var title: String
        var removed: String
        var status: String
        var id: Int { index }
    }

    struct Summary: Sendable {
        var records = 0
        var written = 0
        var stripped = 0            // records with at least one fragment removed
        var saltRecords = 0
        var solventRecords = 0
        var neutralised = 0
        var unchanged = 0
        var allSaltsKept = 0        // every fragment was a salt
        var allSolventsKept = 0
        var notProcessed = 0        // V3000 or unreadable connection table: written as read
        var propertiesDropped = 0   // records that lost property lines (S-groups…) with a fragment
        var neutraliseKept = 0      // neutralising would have left a net charge: not applied
        var fragmentsChecked = 0    // fragments sent to Open Babel for their InChI
        var removed: [String: Int] = [:]
        var saltEntries = 0
        var solventEntries = 0
        var unreadableEntries: [String] = []
        var indexSeconds = 0.0
        var listSeconds = 0.0
        var processSeconds = 0.0

        mutating func add(_ o: Summary) {
            stripped += o.stripped; saltRecords += o.saltRecords; solventRecords += o.solventRecords
            neutralised += o.neutralised; unchanged += o.unchanged
            allSaltsKept += o.allSaltsKept; allSolventsKept += o.allSolventsKept
            notProcessed += o.notProcessed; propertiesDropped += o.propertiesDropped
            neutraliseKept += o.neutraliseKept; fragmentsChecked += o.fragmentsChecked
            written += o.written
            for (k, v) in o.removed { removed[k, default: 0] += v }
        }
    }

    struct Outcome: Sendable {
        var changed: [Changed]      // capped at `rowLimit`
        var summary: Summary
    }

    enum StripError: LocalizedError {
        case nothingToDo
        case noDefaultList(String)
        var errorDescription: String? {
            switch self {
            case .nothingToDo: return "Choose at least one of: strip salts, strip solvents, neutralise."
            case .noDefaultList(let name): return "The default list \(name) is missing from the app."
            }
        }
    }

    static let rowLimit = 10_000
    /// Records per second for the whole run with 24 cores (most records never reach Open
    /// Babel); ChEMBL 37's 2.9 million 2D records take about 95 s.
    static let assumedRatePerCore = 1_300.0
    static var assumedRate: Double { assumedRatePerCore * Double(max(1, ProcessInfo.processInfo.activeProcessorCount)) }
    static let fieldNames = ["removed", "parent_status"]

    static func estimate(fileSize: Int) -> Double {
        Double(fileSize) / RandomSelection.indexBytesPerSecond + Double(fileSize / 2_800) / assumedRate
    }

    // MARK: Running

    private struct BatchResult: Sendable {
        var start: Int
        var output: Data
        var changed: [Changed]
        var summary: Summary
    }

    static func run(_ o: Options,
                    progress: @escaping @Sendable (RandomSelection.Progress) -> Void) async throws -> Outcome {
        guard let obabel = o.obabel else { throw RandomSelection.SelectionError.noObabel }
        guard o.stripSalts || o.stripSolvents || o.neutralise else { throw StripError.nothingToDo }
        var summary = Summary()
        let size = RandomSelection.fileSize(o.input)
        let rough = estimate(fileSize: size)

        // Lists.
        let listStart = Date()
        let lists = try await loadLists(salts: o.stripSalts ? o.saltList : nil,
                                        solvents: o.stripSolvents ? o.solventList : nil, obabel: obabel)
        summary.listSeconds = Date().timeIntervalSince(listStart)
        summary.saltEntries = lists.saltEntries
        summary.solventEntries = lists.solventEntries
        summary.unreadableEntries = lists.unreadable

        // Index.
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
        progress(.init(phase: .selecting, fraction: 0, secondsLeft: Double(n) / assumedRate, total: n))

        // Process in parallel batches, writing them in file order as they complete.
        let reader = try RandomSelection.RecordReader(url: o.input, ends: ends, latin1File: FileScanner.isLatin1(o.input))
        let temp = o.output.deletingLastPathComponent()
            .appendingPathComponent(".\(o.output.lastPathComponent).\(UUID().uuidString.prefix(8)).partial")
        FileManager.default.createFile(atPath: temp.path, contents: nil)
        let handle = try FileHandle(forWritingTo: temp)
        let processStart = Date()
        var changed: [Changed] = []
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
                        summary.add(ready.summary)
                        for row in ready.changed where changed.count < rowLimit { changed.append(row) }
                        nextToWrite = min(n, ready.start + 1_000)
                    }
                    completed += r.summary.records
                    let elapsed = Date().timeIntervalSince(processStart)
                    let rate = elapsed > 0.5 && completed > 0 ? Double(completed) / elapsed : assumedRate
                    progress(.init(phase: .selecting, fraction: Double(completed) / Double(n),
                                   secondsLeft: Double(n - completed) / rate,
                                   examined: completed, accepted: summary.stripped + summary.neutralised, total: n))
                    try Task.checkCancellation()
                    launch()
                }
            }
            try Task.checkCancellation()
            try handle.close()
            if FileManager.default.fileExists(atPath: o.output.path) {
                _ = try FileManager.default.replaceItemAt(o.output, withItemAt: temp)
            } else {
                try FileManager.default.moveItem(at: temp, to: o.output)
            }
        } catch {
            try? handle.close()
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
        summary.processSeconds = Date().timeIntervalSince(processStart)
        return Outcome(changed: changed, summary: summary)
    }

    /// One record on its way through a batch.
    private struct Work {
        let source: RecordText
        var text: String
        var title: String
        var mol: Molfile?
        var smilesParts: [Substring] = []
        var smilesRest: Substring = ""
        var fragmentCount = 1
        var remove: [Bool] = []          // per fragment
        var removedNames: [String] = []
        var allSalts = false
        var allSolvents = false
        var processed = true
        var dropped = false
        var neutralised = false
        var neutraliseKept = false
        var saltRemoved = false
        var solventRemoved = false
        var neutraliseSlot: Int?
        var explicitH = false            // kept atoms include H atoms (re-added after neutralising)
    }

    private static func process(_ range: Range<Int>, reader: RandomSelection.RecordReader, lists: Lists,
                                options o: Options, obabel: URL) async throws -> BatchResult {
        var r = BatchResult(start: range.lowerBound, output: Data(), changed: [], summary: Summary())
        r.summary.records = range.count
        var work: [Work] = []
        work.reserveCapacity(range.count)
        let matching = o.stripSalts || o.stripSolvents

        // 1. Parse; collect fragments that could be on a list.
        var candidates: [(slot: Int, text: String)] = []
        var candidateOwner: [(record: Int, fragment: Int)] = []
        for k in range {
            let source = reader.text(k), text = source.text
            var w = Work(source: source, text: text, title: "")
            if text.allSatisfy({ $0.isWhitespace }) { w.processed = false; work.append(w); continue }
            if o.sdf {
                w.title = RandomSelection.sdTitle(text)
                if w.title.isEmpty { w.title = RandomSelection.firstFieldValue(text) ?? "" }
                guard let mol = Molfile(text) else { w.processed = false; work.append(w); continue }
                w.mol = mol
                w.fragmentCount = mol.fragmentCount
            } else {
                let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
                let smiles = line.prefix { $0 != " " && $0 != "\t" }
                w.smilesRest = line[smiles.endIndex...].drop { $0 == " " || $0 == "\t" }
                w.title = String(w.smilesRest)
                w.smilesParts = smiles.split(separator: ".", omittingEmptySubsequences: true)
                w.fragmentCount = w.smilesParts.count
            }
            w.remove = [Bool](repeating: false, count: w.fragmentCount)
            let index = work.count
            if matching && w.fragmentCount > 1 {
                for f in 0 ..< w.fragmentCount {
                    let sig: String
                    if let mol = w.mol { sig = mol.signature(ofFragment: f) } else { sig = smilesInfo(w.smilesParts[f]).signature }
                    guard lists.signatures.contains(sig) else { continue }
                    let slot = candidates.count
                    if let mol = w.mol {
                        var unused = false
                        let keep = mol.fragment.map { $0 == f }
                        candidates.append((slot, mol.text(keeping: keep, title: String(slot), tail: "M  END\n$$$$\n", dropped: &unused)))
                    } else {
                        candidates.append((slot, "\(w.smilesParts[f]) \(slot)\n"))
                    }
                    candidateOwner.append((index, f))
                }
            }
            work.append(w)
        }

        // 2. Keys for the candidates; decide what to remove.
        if !candidates.isEmpty {
            r.summary.fragmentsChecked = candidates.count
            let keys = try await runBySlot(candidates, args: [o.sdf ? "-isdf" : "-ismi", "-", "-e"] + keyArguments,
                                           obabel: obabel, parse: parseKeyLines)
            var saltName: [Int: [Int: String]] = [:]     // record → fragment → name
            var solventName: [Int: [Int: String]] = [:]
            for (slot, owner) in candidateOwner.enumerated() {
                guard let key = keys[slot] else { continue }
                if let name = lists.salts[key] { saltName[owner.record, default: [:]][owner.fragment] = name }
                if let name = lists.solvents[key] { solventName[owner.record, default: [:]][owner.fragment] = name }
            }
            for i in Set(saltName.keys).union(solventName.keys) {
                var w = work[i]
                var names: [Int: String] = [:]
                if let salts = saltName[i] {
                    if salts.count == w.fragmentCount { w.allSalts = true }
                    else { for (f, name) in salts { w.remove[f] = true; names[f] = name }; w.saltRemoved = true }
                }
                if let solvents = solventName[i] {
                    let left = (0 ..< w.fragmentCount).filter { !w.remove[$0] }
                    let hits = left.filter { solvents[$0] != nil }
                    if !hits.isEmpty {
                        if hits.count == left.count { w.allSolvents = true }
                        else { for f in hits { w.remove[f] = true; names[f] = solvents[f] }; w.solventRemoved = true }
                    }
                }
                w.removedNames = names.keys.sorted().compactMap { names[$0] }
                work[i] = w
            }
        }

        // 3. Remove fragments; collect records still carrying charges.
        var toNeutralise: [(slot: Int, text: String)] = []
        var charge: [Int: (net: Int, absolute: Int)] = [:]   // record → charges before
        for i in work.indices where work[i].processed {
            var w = work[i]
            let removing = w.remove.contains(true)
            var net = 0, absolute = 0
            var neutralisable = false
            if let mol = w.mol {
                let keepAtom = mol.fragment.map { !w.remove[$0] }
                if removing {
                    var dropped = false
                    w.text = mol.text(keeping: keepAtom, dropped: &dropped)
                    w.dropped = dropped
                }
                for (a, c) in mol.charges.enumerated() where keepAtom[a] { net += c; absolute += abs(c) }
                if o.neutralise && absolute > 0 {
                    neutralisable = mol.hasNeutralisableCharge(keeping: keepAtom)
                    w.explicitH = neutralisable && mol.allHydrogensExplicit(keeping: keepAtom)
                }
            } else {
                let kept = w.smilesParts.indices.filter { !w.remove[$0] }.map { w.smilesParts[$0] }
                if removing {
                    w.text = kept.joined(separator: ".") + (w.smilesRest.isEmpty ? "" : " " + w.smilesRest) + "\n"
                }
                for p in kept {
                    let info = smilesInfo(p)
                    net += info.net; absolute += info.absolute
                    if info.neutralisable { neutralisable = true }
                }
            }
            // A record made only of salts or solvents is left exactly as it was.
            let untouchable = (w.allSalts || w.allSolvents) && !removing
            if o.neutralise && neutralisable && !untouchable {
                let slot = toNeutralise.count
                let titled = o.sdf ? RandomSelection.withTitle(w.text, String(slot)) : RandomSelection.smilesWithTitle(w.text, String(slot))
                toNeutralise.append((slot, titled))
                charge[i] = (net, absolute)
                w.neutraliseSlot = slot
            }
            work[i] = w
        }

        // 4. Neutralise.
        if !toNeutralise.isEmpty {
            let args = o.sdf ? ["-isdf", "-", "-e", "--neutralize", "-osdf"] : ["-ismi", "-", "-e", "--neutralize", "-osmi"]
            var results = try await runBySlot(toNeutralise, args: args, obabel: obabel,
                                              parse: o.sdf ? parseSDRecords : parseSmilesLines)
            // --neutralize drops explicit hydrogens; put them back where the record had them.
            let needH = work.compactMap { w in w.explicitH ? w.neutraliseSlot : nil }.compactMap { slot in results[slot].map { (slot, $0) } }
            if !needH.isEmpty {
                let withH = try await runBySlot(needH, args: ["-isdf", "-", "-e", "-h", "-osdf"], obabel: obabel, parse: parseSDRecords)
                for (slot, text) in withH { results[slot] = text }
            }
            for i in work.indices {
                guard let slot = work[i].neutraliseSlot, let before = charge[i], let out = results[slot] else { continue }
                var after = (net: 0, absolute: 0)
                if o.sdf {
                    guard let m = Molfile(out) else { continue }
                    for c in m.charges { after.net += c; after.absolute += abs(c) }
                } else {
                    for p in out.split(separator: ".") { let info = smilesInfo(p); after.net += info.net; after.absolute += info.absolute }
                }
                if after.absolute >= before.absolute { continue }         // nothing it could neutralise
                if before.net == 0 && after.net != 0 { work[i].neutraliseKept = true; continue }
                if o.sdf {
                    work[i].text = withHeader(of: work[i].text, on: out)
                } else {
                    work[i].text = out + (work[i].smilesRest.isEmpty ? "" : " " + work[i].smilesRest) + "\n"
                }
                work[i].neutralised = true
            }
        }

        // 5. Fields and output.
        let replaced = fieldNames.filter { o.existingFields.contains($0) }
        var buffer = Data()
        for (offset, w) in work.enumerated() {
            if w.text.allSatisfy({ $0.isWhitespace }) { continue }
            var text = w.text
            var status: [String] = []
            if !w.processed { status.append("not processed") }
            if w.saltRemoved || w.solventRemoved { status.append("stripped") }
            if w.neutralised { status.append("neutralised") }
            // "Kept" only describes records nothing was removed from.
            let keptWhole = !(w.saltRemoved || w.solventRemoved)
            if w.allSalts && keptWhole { status.append("all salts, kept") }
            if w.allSolvents && keptWhole { status.append("all solvents, kept") }
            let statusText = status.isEmpty ? "unchanged" : status.joined(separator: ", ")
            let removedText = describe(w.removedNames)

            r.summary.written += 1
            if !w.processed { r.summary.notProcessed += 1 }
            if w.saltRemoved || w.solventRemoved { r.summary.stripped += 1 }
            if w.saltRemoved { r.summary.saltRecords += 1 }
            if w.solventRemoved { r.summary.solventRecords += 1 }
            if w.neutralised { r.summary.neutralised += 1 }
            if w.allSalts && keptWhole { r.summary.allSaltsKept += 1 }
            if w.allSolvents && keptWhole { r.summary.allSolventsKept += 1 }
            if w.dropped { r.summary.propertiesDropped += 1 }
            if w.neutraliseKept { r.summary.neutraliseKept += 1 }
            if statusText == "unchanged" { r.summary.unchanged += 1 }
            for name in w.removedNames { r.summary.removed[name, default: 0] += 1 }
            if statusText != "unchanged" {
                r.changed.append(Changed(index: range.lowerBound + offset, title: w.title, removed: removedText, status: statusText))
            }

            if o.addFields {
                if o.sdf {
                    if !replaced.isEmpty { text = DuplicateCheck.removingFields(replaced, from: text) }
                    text = RandomSelection.addingFields([("removed", removedText), ("parent_status", statusText)], to: text)
                } else {
                    var values: [String] = []
                    if !removedText.isEmpty { values.append("removed=" + removedText.replacingOccurrences(of: " ", with: "_")) }
                    values.append("parent_status=" + statusText.replacingOccurrences(of: ", ", with: ",").replacingOccurrences(of: " ", with: "_"))
                    text = RandomSelection.addingToSmilesTitle(values, to: text)
                }
            }
            buffer.append(w.source.data(text))
        }
        r.output = buffer
        return r
    }

    /// `record` with its first three lines (title, program/timestamp, comment) taken from
    /// `original`, so a record Open Babel rewrote keeps its header and re-runs are identical.
    static func withHeader(of original: String, on record: String) -> String {
        func split3(_ s: String) -> (head: Substring, rest: Substring) {
            var i = s.startIndex
            for _ in 0 ..< 3 {
                guard let nl = s[i...].firstIndex(of: "\n") else { return (s[...], "") }
                i = s.index(after: nl)
            }
            return (s[..<i], s[i...])
        }
        return String(split3(original).head) + String(split3(record).rest)
    }

    /// "Chloride; Water ×2" from the removed fragments' names.
    static func describe(_ names: [String]) -> String {
        var order: [String] = []
        var count: [String: Int] = [:]
        for n in names { if count[n] == nil { order.append(n) }; count[n, default: 0] += 1 }
        return order.map { count[$0]! > 1 ? "\($0) ×\(count[$0]!)" : $0 }.joined(separator: "; ")
    }
}
