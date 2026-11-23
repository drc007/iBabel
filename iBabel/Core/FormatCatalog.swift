//
//  FormatCatalog.swift
//  iBabel
//
//  The Open Babel file formats (from the Open Babel 3.2 documentation and
//  `obabel -L formats` of 3.2.1), plus per-format read/write options parsed from `obabel -H<code>`.
//

import Foundation

struct ChemFormat: Hashable {
    let code: String
    let description: String
    let read: Bool
    let write: Bool

    init(_ code: String, _ description: String, read: Bool, write: Bool) {
        self.code = code
        self.description = description
        self.read = read
        self.write = write
    }

    /// Popup title, e.g. "sdf -- MDL MOL format".
    var title: String { "\(code) -- \(description)" }
}

/// A format-specific option such as `-xt` or `-xfFP4`.
struct FormatOption: Hashable {
    enum Kind { case read, write }
    let kind: Kind
    /// Option letters, e.g. "t", "f", "ii".
    let letters: String
    let summary: String
    /// True when the option takes a value (`f#`, `b <color>`).
    let takesValue: Bool

    var prefix: String { kind == .read ? "-a" : "-x" }

    /// Popup title, e.g. "-xt  Only molecule name".
    var title: String { "\(prefix)\(letters)\(takesValue ? " <value>" : "")  \(summary)" }

    /// The obabel argument for this option.
    func argument(value: String = "") -> String {
        prefix + letters + (takesValue ? value.trimmingCharacters(in: .whitespaces) : "")
    }
}

enum FormatCatalog {

    static let autodetectTitle = "autodetect from extension"

    static let all: [ChemFormat] = [
        .init("abinit", "ABINIT Output Format", read: true, write: false),
        .init("acesin", "ACES input format", read: false, write: true),
        .init("acesout", "ACES output format", read: true, write: false),
        .init("acr", "ACR format", read: true, write: false),
        .init("adf", "ADF cartesian input format", read: false, write: true),
        .init("adfband", "ADF Band output format", read: true, write: false),
        .init("adfdftb", "ADF DFTB output format", read: true, write: false),
        .init("adfout", "ADF output format", read: true, write: false),
        .init("alc", "Alchemy format", read: true, write: true),
        .init("aoforce", "Turbomole AOFORCE output format", read: true, write: false),
        .init("arc", "Accelrys/MSI Biosym/Insight II CAR format", read: true, write: false),
        .init("ascii", "ASCII format", read: false, write: true),
        .init("axsf", "XCrySDen Structure Format", read: true, write: false),
        .init("bgf", "MSI BGF format", read: true, write: true),
        .init("box", "Dock 3.5 Box format", read: true, write: true),
        .init("bs", "Ball and Stick format", read: true, write: true),
        .init("c09out", "Crystal 09 output format", read: true, write: false),
        .init("c3d1", "Chem3D Cartesian 1 format", read: true, write: true),
        .init("c3d2", "Chem3D Cartesian 2 format", read: true, write: true),
        .init("cac", "CAChe MolStruct format", read: false, write: true),
        .init("caccrt", "Cacao Cartesian format", read: true, write: true),
        .init("cache", "CAChe MolStruct format", read: false, write: true),
        .init("cacint", "Cacao Internal format", read: false, write: true),
        .init("can", "Canonical SMILES format", read: true, write: true),
        .init("car", "Accelrys/MSI Biosym/Insight II CAR format", read: true, write: false),
        .init("castep", "CASTEP format", read: true, write: false),
        .init("ccc", "CCC format", read: true, write: false),
        .init("cdjson", "ChemDoodle JSON", read: true, write: true),
        .init("cdx", "ChemDraw binary format", read: true, write: false),
        .init("cdxml", "ChemDraw CDXML format", read: true, write: true),
        .init("cht", "Chemtool format", read: false, write: true),
        .init("cif", "Crystallographic Information File", read: true, write: true),
        .init("cjson", "Chemical JSON", read: true, write: true),
        .init("ck", "ChemKin format", read: true, write: true),
        .init("cml", "Chemical Markup Language", read: true, write: true),
        .init("cmlr", "CML Reaction format", read: true, write: true),
        .init("cof", "Culgi object file format", read: true, write: true),
        .init("com", "Gaussian Input", read: false, write: true),
        .init("confabreport", "Confab report format", read: false, write: true),
        .init("CONFIG", "DL-POLY CONFIG", read: true, write: true),
        .init("CONTCAR", "VASP format", read: true, write: true),
        .init("CONTFF", "MDFF format", read: true, write: true),
        .init("copy", "Copy raw text", read: false, write: true),
        .init("crk2d", "Chemical Resource Kit diagram(2D)", read: true, write: true),
        .init("crk3d", "Chemical Resource Kit 3D format", read: true, write: true),
        .init("csr", "Accelrys/MSI Quanta CSR format", read: false, write: true),
        .init("cssr", "CSD CSSR format", read: false, write: true),
        .init("ct", "ChemDraw Connection Table format", read: true, write: true),
        .init("cub", "Gaussian cube format", read: true, write: true),
        .init("cube", "Gaussian cube format", read: true, write: true),
        .init("dallog", "DALTON output format", read: true, write: false),
        .init("dalmol", "DALTON input format", read: true, write: true),
        .init("dat", "Generic Output file format", read: true, write: false),
        .init("dmol", "DMol3 coordinates format", read: true, write: true),
        .init("dx", "OpenDX cube format for APBS", read: true, write: true),
        .init("ent", "Protein Data Bank format", read: true, write: true),
        .init("exyz", "Extended XYZ cartesian coordinates format", read: true, write: true),
        .init("fa", "FASTA format", read: true, write: true),
        .init("fasta", "FASTA format", read: true, write: true),
        .init("fch", "Gaussian formatted checkpoint file format", read: true, write: false),
        .init("fchk", "Gaussian formatted checkpoint file format", read: true, write: false),
        .init("fck", "Gaussian formatted checkpoint file format", read: true, write: false),
        .init("feat", "Feature format", read: true, write: true),
        .init("fh", "Fenske-Hall Z-Matrix format", read: false, write: true),
        .init("fhiaims", "FHIaims XYZ format", read: true, write: true),
        .init("fix", "SMILES FIX format", read: false, write: true),
        .init("fps", "FPS text fingerprint format (Dalke)", read: false, write: true),
        .init("fpt", "Fingerprint format", read: false, write: true),
        .init("fract", "Free Form Fractional format", read: true, write: true),
        .init("fs", "Fastsearch format", read: true, write: true),
        .init("fsa", "FASTA format", read: true, write: true),
        .init("g03", "Gaussian Output", read: true, write: false),
        .init("g09", "Gaussian Output", read: true, write: false),
        .init("g16", "Gaussian Output", read: true, write: false),
        .init("g92", "Gaussian Output", read: true, write: false),
        .init("g94", "Gaussian Output", read: true, write: false),
        .init("g98", "Gaussian Output", read: true, write: false),
        .init("gal", "Gaussian Output", read: true, write: false),
        .init("gam", "GAMESS Output", read: true, write: false),
        .init("gamess", "GAMESS Output", read: true, write: false),
        .init("gamin", "GAMESS Input", read: true, write: true),
        .init("gamout", "GAMESS Output", read: true, write: false),
        .init("gau", "Gaussian Input", read: false, write: true),
        .init("gjc", "Gaussian Input", read: false, write: true),
        .init("gjf", "Gaussian Input", read: false, write: true),
        .init("got", "GULP format", read: true, write: false),
        .init("gpr", "Ghemical format", read: true, write: true),
        .init("gr96", "GROMOS96 format", read: false, write: true),
        .init("gro", "GRO format", read: true, write: true),
        .init("gukin", "GAMESS-UK Input", read: true, write: true),
        .init("gukout", "GAMESS-UK Output", read: true, write: true),
        .init("gzmat", "Gaussian Z-Matrix Input", read: true, write: true),
        .init("hin", "HyperChem HIN format", read: true, write: true),
        .init("HISTORY", "DL-POLY HISTORY", read: true, write: false),
        .init("inchi", "InChI format", read: true, write: true),
        .init("inchikey", "InChIKey", read: false, write: true),
        .init("inp", "GAMESS Input", read: true, write: true),
        .init("ins", "ShelX format", read: true, write: false),
        .init("jin", "Jaguar input format", read: true, write: true),
        .init("jout", "Jaguar output format", read: true, write: false),
        .init("k", "Compare molecules using InChI", read: false, write: true),
        .init("ket", "Ketcher KET JSON format", read: true, write: true),
        .init("lmpdat", "The LAMMPS data format", read: false, write: true),
        .init("log", "Generic Output file format", read: true, write: false),
        .init("lpmd", "LPMD format", read: true, write: true),
        .init("mae", "Maestro format", read: true, write: true),
        .init("maegz", "Maestro format", read: true, write: true),
        .init("mcdl", "MCDL format", read: true, write: true),
        .init("mcif", "Macromolecular Crystallographic Info", read: true, write: true),
        .init("MDFF", "MDFF format", read: true, write: true),
        .init("mdl", "MDL MOL format", read: true, write: true),
        .init("ml2", "Sybyl Mol2 format", read: true, write: true),
        .init("mmcif", "Macromolecular Crystallographic Info", read: true, write: true),
        .init("mmd", "MacroModel format", read: true, write: true),
        .init("mmod", "MacroModel format", read: true, write: true),
        .init("mna", "Multilevel Neighborhoods of Atoms (MNA)", read: false, write: true),
        .init("mol", "MDL MOL format", read: true, write: true),
        .init("mol2", "Sybyl Mol2 format", read: true, write: true),
        .init("mold", "Molden format", read: true, write: true),
        .init("molden", "Molden format", read: true, write: true),
        .init("molf", "Molden format", read: true, write: true),
        .init("molreport", "Open Babel molecule report", read: false, write: true),
        .init("moo", "MOPAC Output format", read: true, write: false),
        .init("mop", "MOPAC Cartesian format", read: true, write: true),
        .init("mopcrt", "MOPAC Cartesian format", read: true, write: true),
        .init("mopin", "MOPAC Internal", read: true, write: true),
        .init("mopout", "MOPAC Output format", read: true, write: false),
        .init("mp", "Molpro input format", read: false, write: true),
        .init("mpc", "MOPAC Cartesian format", read: true, write: true),
        .init("mpd", "MolPrint2D format", read: false, write: true),
        .init("mpo", "Molpro output format", read: true, write: false),
        .init("mpqc", "MPQC output format", read: true, write: false),
        .init("mpqcin", "MPQC simplified input format", read: false, write: true),
        .init("mrv", "Chemical Markup Language", read: true, write: true),
        .init("msi", "Accelrys/MSI Cerius II MSI format", read: true, write: false),
        .init("msms", "M.F. Sanner's MSMS input format", read: false, write: true),
        .init("nul", "Outputs nothing", read: false, write: true),
        .init("nw", "NWChem input format", read: false, write: true),
        .init("nwo", "NWChem output format", read: true, write: false),
        .init("orca", "ORCA output format", read: true, write: false),
        .init("orcainp", "ORCA input format", read: false, write: true),
        .init("out", "Generic Output file format", read: true, write: false),
        .init("outmol", "DMol3 coordinates format", read: true, write: true),
        .init("output", "Generic Output file format", read: true, write: false),
        .init("paint", "Painter format", read: false, write: true),
        .init("pc", "PubChem format", read: true, write: false),
        .init("pcjson", "PubChem JSON", read: true, write: true),
        .init("pcm", "PCModel Format", read: true, write: true),
        .init("pdb", "Protein Data Bank format", read: true, write: true),
        .init("pdbqt", "AutoDock PDBQT format", read: true, write: true),
        .init("png", "PNG 2D depiction", read: true, write: true),
        .init("pointcloud", "Point cloud on VDW surface", read: false, write: true),
        .init("pos", "POS cartesian coordinates format", read: true, write: false),
        .init("POSCAR", "VASP format", read: true, write: true),
        .init("POSFF", "MDFF format", read: true, write: true),
        .init("pov", "POV-Ray input format", read: false, write: true),
        .init("pqr", "PQR format", read: true, write: true),
        .init("pqs", "Parallel Quantum Solutions format", read: true, write: true),
        .init("prep", "Amber Prep format", read: true, write: false),
        .init("pwscf", "PWscf format", read: true, write: false),
        .init("qcin", "Q-Chem input format", read: false, write: true),
        .init("qcout", "Q-Chem output format", read: true, write: false),
        .init("report", "Open Babel report format", read: false, write: true),
        .init("res", "ShelX format", read: true, write: false),
        .init("rinchi", "RInChI", read: false, write: true),
        .init("rsmi", "Reaction SMILES format", read: true, write: true),
        .init("rxn", "MDL RXN format", read: true, write: true),
        .init("sd", "MDL MOL format", read: true, write: true),
        .init("sdf", "MDL MOL format", read: true, write: true),
        .init("siesta", "SIESTA format", read: true, write: false),
        .init("smi", "SMILES format", read: true, write: true),
        .init("smiles", "SMILES format", read: true, write: true),
        .init("smy", "SMILES format using Smiley parser", read: true, write: false),
        .init("stl", "STL 3D-printing format", read: false, write: true),
        .init("svg", "SVG 2D depiction", read: false, write: true),
        .init("sy2", "Sybyl Mol2 format", read: true, write: true),
        .init("t41", "ADF TAPE41 format", read: true, write: false),
        .init("tdd", "Thermo format", read: true, write: true),
        .init("text", "Read and write raw text", read: true, write: true),
        .init("therm", "Thermo format", read: true, write: true),
        .init("tmol", "TurboMole Coordinate format", read: true, write: true),
        .init("txt", "Title format", read: true, write: true),
        .init("txyz", "Tinker XYZ format", read: true, write: true),
        .init("unixyz", "UniChem XYZ format", read: true, write: true),
        .init("VASP", "VASP format", read: true, write: true),
        .init("vmol", "ViewMol format", read: true, write: true),
        .init("wln", "Wiswesser Line Notation", read: true, write: false),
        .init("xed", "XED format", read: false, write: true),
        .init("xml", "General XML format", read: true, write: false),
        .init("xsf", "XCrySDen Structure Format", read: true, write: false),
        .init("xtc", "XTC format", read: true, write: false),
        .init("xyz", "XYZ cartesian coordinates format", read: true, write: true),
        .init("yob", "YASARA.org YOB format", read: true, write: true),
        .init("zin", "ZINDO input format", read: false, write: true),
    ]

    static var inputFormats: [ChemFormat] { all.filter(\.read) }
    static var outputFormats: [ChemFormat] { all.filter(\.write) }

    static func format(code: String) -> ChemFormat? { all.first { $0.code == code } }

    /// The format code from a popup title ("sdf -- MDL MOL format" -> "sdf"), nil for autodetect.
    static func code(fromTitle title: String) -> String? {
        guard title != autodetectTitle, let first = title.components(separatedBy: " -- ").first,
              !first.isEmpty else { return nil }
        return first
    }

    /// Popup titles: autodetect first, then the formats in alphabetical order.
    static func titles(input: Bool) -> [String] {
        [autodetectTitle] + (input ? inputFormats : outputFormats).map(\.title)
    }

    // MARK: Format options from `obabel -H<code>`

    /// Parses the "Read Options" / "Write Options" sections of `obabel -H<code>` output.
    static func parseOptions(helpText: String) -> [FormatOption] {
        var options: [FormatOption] = []
        var kind: FormatOption.Kind?
        for raw in helpText.components(separatedBy: "\n") {
            let line = raw.replacingOccurrences(of: "\t", with: "    ")
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("Read Options") { kind = .read; continue }
            if trimmed.hasPrefix("Write Options") { kind = .write; continue }
            guard let current = kind else { continue }
            if trimmed.isEmpty { continue }
            let indent = line.prefix(while: { $0 == " " }).count
            if indent == 0 { kind = nil; continue }          // prose after the section ends it
            guard indent <= 2 else { continue }               // continuation of a description
            var scanner = Substring(trimmed)
            var token = String(scanner.prefix(while: { !$0.isWhitespace }))
            scanner = scanner.dropFirst(token.count)
            token = token.trimmingCharacters(in: CharacterSet(charactersIn: ",-"))
            if token.hasPrefix("a") && current == .read && token.count > 1 && trimmed.hasPrefix("-a") {
                token.removeFirst()
            }
            if token.hasPrefix("x") && current == .write && token.count > 1 && trimmed.hasPrefix("-x") {
                token.removeFirst()
            }
            var takesValue = false
            if token.hasSuffix("#") { takesValue = true; token.removeLast() }
            var summary = scanner.trimmingCharacters(in: .whitespaces)
            if summary.hasPrefix("<") || summary.hasPrefix("#") {
                takesValue = true
                if let close = summary.firstIndex(of: ">") {
                    summary = String(summary[summary.index(after: close)...]).trimmingCharacters(in: .whitespaces)
                } else if summary.hasPrefix("#") {
                    summary = String(summary.dropFirst()).trimmingCharacters(in: .whitespaces)
                }
            }
            guard !token.isEmpty, token.count <= 3,
                  token.allSatisfy({ $0.isLetter || $0.isNumber }) else { continue }
            options.append(FormatOption(kind: current, letters: token, summary: summary, takesValue: takesValue))
        }
        return options
    }

    static func options(for code: String, kind: FormatOption.Kind) async -> [FormatOption] {
        parseOptions(helpText: await OpenBabel.formatHelp(code)).filter { $0.kind == kind }
    }
}
