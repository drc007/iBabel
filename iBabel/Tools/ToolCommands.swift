//
//  ToolCommands.swift
//  iBabel
//
//  The Tools tab's settings and the command each tool runs. Tools that were separate
//  programs in Open Babel 2 (obgen, obconformer, obminimize, obenergy, obfit) now use the
//  equivalent obabel operations; the remaining standalone programs are run directly.
//

import Foundation

enum ToolKind: String, CaseIterable, Identifiable {
    // obabel operations
    case gen3D = "Generate 3D"
    case conformers = "Conformer search"
    case confab = "Confab conformers"
    case minimise = "Minimise"
    case energy = "Energy"
    case align = "Align / fit"
    // standalone programs
    case properties = "Properties (obprop)"
    case rmsd = "RMSD (obrms)"
    case rotate = "Rotate torsion (obrotate)"
    case spectrophore = "Spectrophores"
    case symmetry = "Symmetry (obsym)"
    case tautomers = "Tautomers (obtautomer)"
    case thermo = "Thermochemistry (obthermo)"
    case probe = "Probe grid (obprobe)"
    // native file utilities
    case fileUtilities = "File utilities"
    case randomSelection = "Random selection"
    case duplicates = "Duplicate check"
    case stripSalts = "Strip salts and solvents"
    case standardise = "Validate and standardise"
    case annotate = "Add filter annotation"

    var id: String { rawValue }

    static let obabelOps: [ToolKind] = [.gen3D, .conformers, .confab, .minimise, .energy, .align]
    static let programs: [ToolKind] = [.properties, .rmsd, .rotate, .spectrophore, .symmetry, .tautomers, .thermo, .probe]

    var symbol: String {
        switch self {
        case .gen3D: return "cube"
        case .conformers, .confab: return "square.stack.3d.up"
        case .minimise: return "arrow.down.right.circle"
        case .energy: return "bolt"
        case .align: return "arrow.triangle.merge"
        case .properties: return "list.bullet.rectangle"
        case .rmsd: return "ruler"
        case .rotate: return "arrow.triangle.2.circlepath"
        case .spectrophore: return "waveform.path.ecg"
        case .symmetry: return "circle.grid.cross"
        case .tautomers: return "arrow.left.arrow.right"
        case .thermo: return "thermometer.medium"
        case .probe: return "scope"
        case .fileUtilities: return "doc.text.magnifyingglass"
        case .randomSelection: return "dice"
        case .duplicates: return "square.on.square"
        case .stripSalts: return "drop.triangle"
        case .standardise: return "checkmark.seal"
        case .annotate: return "tag"
        }
    }

    var summary: String {
        switch self {
        case .gen3D: return "Generate 3D coordinates (obabel --gen3d), replacing obgen."
        case .conformers: return "Find low-energy conformers with a genetic algorithm or force-field search (obabel --conformer), replacing obconformer."
        case .confab: return "Generate a diverse set of conformers with Confab (obabel --confab)."
        case .minimise: return "Force-field energy minimisation (obabel --minimize), replacing obminimize."
        case .energy: return "Force-field energy of each molecule (obabel --energy), replacing obenergy."
        case .align: return "Align molecules to a reference on a SMARTS match (obabel -s … --align), replacing obfit."
        case .properties: return "Formula, mass, SMILES, InChI, rings, logP, PSA and MR for each molecule."
        case .rmsd: return "Heavy-atom RMSD between conformations of the same compound."
        case .rotate: return "Set a torsion angle on every molecule matching a SMARTS pattern."
        case .spectrophore: return "Calculate Spectrophore™ descriptors and rank a file by similarity to a query."
        case .symmetry: return "Point-group symmetry of each molecule."
        case .tautomers: return "Enumerate tautomers, or just the canonical tautomer."
        case .thermo: return "Thermochemistry from quantum-chemistry output files."
        case .probe: return "Interaction energy grid for an MMFF94 probe atom around a molecule."
        case .fileUtilities: return "Fast counts, first lines, listing and renaming SD fields, and splitting for large files."
        case .randomSelection: return "Pick a random sample of an SD or SMILES file, optionally only molecules inside a molecular-weight and logP range."
        case .duplicates: return "Find duplicate structures by InChIKey, mark them in a new duplicate field, and optionally remove them, keeping the first occurrence."
        case .stripSalts: return "Write the parent molecule of each record: remove listed salts and solvents (exact matches only, never part of a molecule) and neutralise what is left, as in the ChEMBL Structure Pipeline."
        case .standardise: return "Check structures and standardise them as the [ChEMBL Structure Pipeline](https://github.com/chembl/ChEMBL_Structure_Pipeline) (successor to [MolVS](https://github.com/mcs07/MolVS)) does: penalty scores for problems, normalised functional groups, uncharged, and optionally the parent molecule. Serious problems go to a separate rejects file."
        case .annotate: return "Mark every record with the filters it matches: a file of SMARTS patterns and their descriptions is searched for in each molecule, and the descriptions of the patterns it contains are written to a new field, comma separated. Nothing is removed — every record of the input file is written, with an empty field where nothing matched."
        }
    }

    /// True when the tool writes molecules that can be previewed in 3D.
    var produces3D: Bool { [.gen3D, .conformers, .confab, .minimise, .align, .rotate].contains(self) }
}

struct ToolSettings: Equatable {
    var inputPath = ""
    /// Filter annotation: the file of SMARTS patterns and descriptions, and the field to write.
    var annotateQuery = ""
    var annotateField = "Filter_matches"
    var inputFormat = ""
    var outputPath = ""

    // Force fields
    var forcefield = "MMFF94"

    // gen3D
    var gen3DSpeed = "med"

    // Conformers
    enum ConformerMethod: String, CaseIterable, Identifiable {
        case genetic = "Genetic algorithm"
        case systematic = "Systematic"
        case fast = "Fast systematic (central bonds)"
        case random = "Random"
        case weighted = "Weighted rotor search"
        var id: String { rawValue }
        var flag: String? {
            switch self {
            case .genetic: return nil
            case .systematic: return "--systematic"
            case .fast: return "--fast"
            case .random: return "--random"
            case .weighted: return "--weighted"
            }
        }
    }
    // The genetic algorithm (obabel's own default) aborts in Open Babel 3.2.1, so default to
    // a force-field search, which works in every 3.x version.
    var conformerMethod = ConformerMethod.random
    var nconf = "30"
    var children = "5"
    var mutability = "5"
    var convergence = "25"
    var score = "rmsd"
    var sampleRings = false
    var writeConformers = true
    var addHydrogensFirst = true
    var gen3DFirst = true
    var log = false

    // Confab
    var confabMax = "10000"
    var rcutoff = "0.5"
    var ecutoff = "50.0"
    var includeOriginal = false

    // Minimise
    var steps = "2500"
    var crit = "1e-6"
    enum MinAlgorithm: String, CaseIterable, Identifiable {
        case cg = "Conjugate gradients", sd = "Steepest descent"
        var id: String { rawValue }
    }
    var minAlgorithm = MinAlgorithm.cg
    var newton = false
    var useCutoff = false
    var rvdw = "6.0"
    var rele = "10.0"
    var freq = "10"

    // Align
    var referencePath = ""
    var alignSmarts = ""
    var appendRMSD = true

    // obrms
    var rmsTestPath = ""
    var rmsFirstOnly = false
    var rmsMinimize = false
    var rmsCross = false
    var rmsSeparate = false

    // obrotate
    var rotateSmarts = ""
    var rotateAtoms = "1 2 3 4"
    var rotateAngle = "180"

    // Spectrophore
    var normalization = "No"
    var accuracy = "20"
    var stereo = "No"
    var resolution = "3.0"
    var spectrophoreQueryPath = ""

    // obtautomer
    var canonicalTautomerOnly = false

    // obthermo
    var symmetryNumber = ""
    var rotors = ""
    var dbdt = ""
    var kJ = false

    // obprobe
    var probeType = "7"
    var probeCharge = "-0.57"
    var probeStep = ""
    var probePadding = ""

    // File utilities
    var headLines = "50"
    var splitSize = "1000"

    // Random selection
    var sampleSize = "1000"
    var filterMW = true
    var mwMin = "150"
    var mwMax = "600"
    var filterLogP = true
    var logPMin = "-1"
    var logPMax = "5"
    var mwSource = RandomSelection.Source.calculate
    var logPSource = RandomSelection.Source.calculate
    var seed = ""
    var keepFileOrder = true

    // Duplicate check
    var dupKeySource = DuplicateCheck.KeySource.calculate
    var dupMatch = DuplicateCheck.Match.full
    var deleteDuplicates = false

    // Strip salts and solvents
    var stripSalts = true
    var stripSolvents = true
    var neutralise = true
    var addParentFields = true

    // Validate and standardise
    var stdStandardise = true
    var stdParent = false
    var stdInChI = true
    var stdFields = true
    var stdRejectPenalty = 6

    static let normalizations = ["No", "ZeroMean", "UnitStd", "ZeroMeanAndUnitStd"]
    static let accuracies = ["1", "2", "5", "10", "15", "20", "30", "36", "45", "60"]
    static let stereoTreatments = ["No", "Unique", "Mirror", "All"]
    static let scores = ["rmsd", "energy", "minrmsd", "minenergy"]

    /// Example MMFF94 probe types from obprobe's help.
    static let probePresets: [(type: String, charge: String, label: String)] = [
        ("7", "-0.57", "Carbonyl oxygen (H-bond acceptor)"),
        ("21", "0.4", "Hydroxyl hydrogen (H-bond donor)"),
        ("37", "0.0", "Phenyl carbon (hydrophobic)"),
    ]

    enum BuildError: LocalizedError, Equatable {
        case missing(String)
        var errorDescription: String? {
            if case .missing(let what) = self { return "Enter \(what)." }
            return nil
        }
    }

    private func require(_ value: String, _ what: String) throws -> String {
        let v = value.trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty else { throw BuildError.missing(what) }
        return v
    }

    private var inputArgs: [String] {
        (inputFormat.isEmpty ? [] : ["-i" + inputFormat]) + [inputPath]
    }

    /// The command for `kind`: which program, its arguments, and whether stdout should be
    /// saved to the output file.
    func command(for kind: ToolKind) throws -> (tool: String, args: [String], stdoutToFile: Bool) {
        _ = try require(inputPath, "an input file")
        switch kind {
        case .gen3D:
            let out = try require(outputPath, "an output file")
            return ("obabel", inputArgs + ["-O", out, "-h", "--gen3d", gen3DSpeed], false)

        case .conformers:
            let out = try require(outputPath, "an output file")
            var a = inputArgs + ["-O", out]
            if addHydrogensFirst { a.append("-h") }
            if gen3DFirst { a += ["--gen3d", "fast"] }
            a += ["--conformer", "--nconf", try require(nconf, "the number of conformers")]
            if let flag = conformerMethod.flag {
                a += [flag, "--ff", forcefield]
            } else {
                a += ["--children", children, "--mutability", mutability,
                      "--convergence", convergence, "--score", score]
            }
            if sampleRings { a.append("--rings") }
            if writeConformers { a.append("--writeconformers") }
            if log { a.append("--log") }
            return ("obabel", a, false)

        case .confab:
            let out = try require(outputPath, "an output file")
            var a = inputArgs + ["-O", out]
            if addHydrogensFirst { a.append("-h") }
            if gen3DFirst { a += ["--gen3d", "fast"] }
            a += ["--confab", "--conf", confabMax, "--rcutoff", rcutoff, "--ecutoff", ecutoff]
            if includeOriginal { a.append("--original") }
            if log { a.append("--verbose") }
            return ("obabel", a, false)

        case .minimise:
            let out = try require(outputPath, "an output file")
            var a = inputArgs + ["-O", out, "--minimize", "--ff", forcefield,
                                 "--steps", steps, "--crit", crit]
            if minAlgorithm == .sd { a.append("--sd") }
            if newton { a.append("--newton") }
            if useCutoff { a += ["--cut", "--rvdw", rvdw, "--rele", rele, "--freq", freq] }
            if log { a.append("--log") }
            a += ["--append", "Energy"]
            return ("obabel", a, false)

        case .energy:
            var a = inputArgs + ["-osmi", "--energy", "--ff", forcefield, "--append", "Energy"]
            if log { a.append("--log") }
            return ("obabel", a, false)

        case .align:
            let out = try require(outputPath, "an output file")
            var a: [String] = []
            let ref = referencePath.trimmingCharacters(in: .whitespaces)
            if !ref.isEmpty { a.append(ref) }
            a += inputArgs + ["-O", out]
            let smarts = alignSmarts.trimmingCharacters(in: .whitespaces)
            if !smarts.isEmpty { a += ["-s", smarts] }
            a.append("--align")
            if appendRMSD { a += ["--append", "rmsd"] }
            return ("obabel", a, false)

        case .properties:
            return ("obprop", [inputPath], !outputPath.isEmpty)

        case .rmsd:
            var a: [String] = []
            if rmsFirstOnly { a.append("-f") }
            if rmsMinimize { a.append("-m") }
            if rmsCross { a.append("-x") }
            if rmsSeparate { a.append("-s") }
            if !outputPath.isEmpty { a += ["-o", outputPath] }
            a.append(inputPath)
            if !rmsCross { a.append(try require(rmsTestPath, "a test file")) }
            return ("obrms", a, false)

        case .rotate:
            let atoms = rotateAtoms.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
            guard atoms.count == 4, atoms.allSatisfy({ Int($0) != nil }) else {
                throw BuildError.missing("four atom numbers from the SMARTS match, e.g. 1 2 3 4")
            }
            let smarts = try require(rotateSmarts, "a SMARTS pattern")
            let angle = try require(rotateAngle, "an angle")
            return ("obrotate", [smarts, inputPath] + atoms + [angle], !outputPath.isEmpty)

        case .spectrophore:
            return ("obspectrophore", spectrophoreArgs(input: inputPath), !outputPath.isEmpty)

        case .symmetry:
            return ("obsym", [inputPath], !outputPath.isEmpty)

        case .tautomers:
            return ("obtautomer", (canonicalTautomerOnly ? ["-c"] : []) + [inputPath], !outputPath.isEmpty)

        case .thermo:
            var a: [String] = []
            if !symmetryNumber.isEmpty { a += ["--symm", symmetryNumber] }
            if !rotors.isEmpty { a += ["--nrot", rotors] }
            if !dbdt.isEmpty { a += ["--dbdt", dbdt] }
            if kJ { a.append("--kj") }
            return ("obthermo", a + [inputPath], !outputPath.isEmpty)

        case .probe:
            var a: [String] = []
            if !probeStep.isEmpty { a += ["-s", probeStep] }
            if !probePadding.isEmpty { a += ["-p", probePadding] }
            a += [try require(probeType, "the probe atom type"), try require(probeCharge, "the probe charge"), inputPath]
            return ("obprobe", a, !outputPath.isEmpty)

        case .fileUtilities, .randomSelection, .duplicates, .stripSalts, .standardise, .annotate:
            throw BuildError.missing("an action")
        }
    }

    func spectrophoreArgs(input: String) -> [String] {
        ["-i", input, "-n", normalization, "-a", accuracy, "-s", stereo, "-r", resolution]
    }
}

/// Parsing of tool output into tables.
enum ToolOutput {

    /// obprop prints "key value" lines with records separated by "$$$$".
    static func parseProperties(_ text: String) -> [[String: String]] {
        text.components(separatedBy: "$$$$").compactMap { block in
            var row: [String: String] = [:]
            for line in block.split(separator: "\n") {
                let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
                guard let key = parts.first else { continue }
                row[String(key)] = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
            }
            return row.isEmpty ? nil : row
        }
    }

    static let propertyColumns = ["name", "formula", "mol_weight", "exact_mass", "canonical_SMILES",
                                  "num_atoms", "num_bonds", "num_rotors", "num_rings", "logP", "PSA", "MR", "InChI"]

    /// "SMILES<TAB>title energy" lines from `--energy --append Energy -osmi`.
    static func parseEnergies(_ text: String) -> [(title: String, smiles: String, energy: Double?)] {
        text.split(separator: "\n").map { line in
            let parts = line.split(separator: "\t", maxSplits: 1)
            let smiles = String(parts.first ?? "")
            var title = parts.count > 1 ? String(parts[1]) : ""
            var energy: Double?
            if let last = title.split(separator: " ").last, let e = Double(last) {
                energy = e
                title = String(title.dropLast(last.count)).trimmingCharacters(in: .whitespaces)
            }
            return (title, smiles, energy)
        }
    }

    /// obspectrophore output: header text, then "title<TAB>v1<TAB>v2…" lines.
    static func parseSpectrophores(_ text: String) -> [(title: String, values: [Double])] {
        let body: Substring
        if let r = text.range(of: "Angstrom\n\n") { body = text[r.upperBound...] } else { body = Substring(text) }
        return body.split(separator: "\n").compactMap { line in
            // The title comes first and may be empty; values follow, possibly with a trailing tab.
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard fields.count > 1 else { return nil }
            let rest = fields.dropFirst().filter { !$0.isEmpty }
            let values = rest.compactMap { Double($0) }
            guard !values.isEmpty, values.count == rest.count else { return nil }
            return (fields[0], values)
        }
    }

    static func euclidean(_ a: [Double], _ b: [Double]) -> Double {
        sqrt(zip(a, b).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) })
    }
}
