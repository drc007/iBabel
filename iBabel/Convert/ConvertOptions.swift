//
//  ConvertOptions.swift
//  iBabel
//
//  Everything the Convert tab can set, and the obabel argument list built from it.
//  Kept free of UI code so it can be unit tested.
//

import Foundation

struct ConvertOptions: Equatable {
    // Files and formats
    var inputPath = ""
    var inputFormat = ""            // "" = autodetect
    var inputOption = ""            // e.g. "-aT" (built from FormatOption)
    var outputPath = ""
    var outputFormat = ""
    var outputOption = ""

    // General
    enum Hydrogens: String, CaseIterable, Identifiable {
        case unchanged = "Unchanged"
        case delete = "-d  Delete hydrogens"
        case add = "-h  Add hydrogens"
        case addForPH = "-p  Add hydrogens for pH"
        case addPolar = "--AddPolarH  Add to polar atoms only"
        case addNonPolar = "--AddNonPolarH  Add to non-polar atoms only"
        case deletePolar = "--DelPolarH  Delete polar hydrogens"
        case deleteNonPolar = "--DelNonPolarH  Delete non-polar hydrogens"
        var id: String { rawValue }
    }
    var hydrogens = Hydrogens.unchanged
    var pH = "7.4"
    var centre = false              // -c
    var dativeBonds = false         // -b
    var unique = false              // --unique
    var join = false                // -j
    var split = false               // -m
    var canonical = false           // --canonical
    var gzip = false                // -z
    var gen2D = false               // --gen2d
    var gen3D = false               // --gen3d [speed]
    var gen3DSpeed = "med"
    var removeSalts = false         // -r
    var continueOnError = false     // -e (kept from obabel's general options)
    var setTitle = false
    var title = ""
    var appendToTitle = false       // --append "<descriptors>"
    var appendValues = ""
    var useFilter = false
    var filter = ""
    enum SmartsMode: String, CaseIterable, Identifiable {
        case none = "No SMARTS filter", matching = "Matching (-s)", notMatching = "Not matching (-v)"
        var id: String { rawValue }
    }
    var smartsMode = SmartsMode.none
    var smarts = ""
    var useRange = false
    var rangeFrom = ""
    var rangeTo = ""

    // Titles & properties
    var addToTitle = ""             // --addtotitle
    var addFilename = false         // --addfilename
    var addInIndex = false          // --addinindex
    var addOutIndex = false         // --addoutindex
    var propertyName = ""           // --property name value
    var propertyValue = ""
    var addDescriptors = ""         // --add "<list>"
    var deleteProperties = ""       // --delete "<list>"

    // Structure processing
    var separate = false            // --separate
    var neutralize = false          // --neutralize
    var partialCharge = ""          // --partialcharge <method>
    var translateKeywords = false   // -k
    var fillUnitCell = ""           // --fillUC strict|keepconnect
    var readConformers = false      // --readconformer
    var writeConformers = false     // --writeconformers

    static let gen3DSpeeds = ["fastest", "fast", "med", "slow", "slowest", "dist"]

    enum BuildError: LocalizedError, Equatable {
        case noInput, noOutput, badPH, badRange, noSmarts
        var errorDescription: String? {
            switch self {
            case .noInput: return "Choose an input file."
            case .noOutput: return "Choose an output file."
            case .badPH: return "Enter a pH value, e.g. 7.4."
            case .badRange: return "Enter the first and last record numbers for the selection."
            case .noSmarts: return "Enter a SMARTS pattern or choose \"No SMARTS filter\"."
            }
        }
    }

    /// The output file actually written: adds the format's extension when the path has none,
    /// and builds a file name inside the folder when the output is a folder.
    func resolvedOutputPath() -> String {
        var path = outputPath.trimmingCharacters(in: .whitespaces)
        guard !path.isEmpty else { return path }
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
        if path.hasSuffix("/") || (exists && isDir.boolValue) {
            let base = URL(fileURLWithPath: inputPath).deletingPathExtension().lastPathComponent
            let ext = outputFormat.isEmpty ? "sdf" : outputFormat
            path = URL(fileURLWithPath: path, isDirectory: true)
                .appendingPathComponent(base + "_converted").appendingPathExtension(ext).path
        } else if URL(fileURLWithPath: path).pathExtension.isEmpty, !outputFormat.isEmpty {
            path += "." + outputFormat
        }
        if gzip && !path.hasSuffix(".gz") { path += ".gz" }
        return path
    }

    /// Builds the obabel arguments. `toStdout` replaces -O with output to standard output.
    func arguments(toStdout: Bool = false) throws -> [String] {
        let input = inputPath.trimmingCharacters(in: .whitespaces)
        guard !input.isEmpty else { throw BuildError.noInput }
        var a: [String] = []
        if !inputFormat.isEmpty { a.append("-i" + inputFormat) }
        a.append(input)
        if !inputOption.isEmpty { a.append(inputOption) }

        if toStdout {
            a.append("-o" + (outputFormat.isEmpty ? "smi" : outputFormat))
        } else {
            let out = resolvedOutputPath()
            guard !out.isEmpty else { throw BuildError.noOutput }
            if !outputFormat.isEmpty { a.append("-o" + outputFormat) }
            a += ["-O", out]
        }
        if !outputOption.isEmpty { a.append(outputOption) }

        // Selection
        if useRange {
            guard Int(rangeFrom) != nil, Int(rangeTo) != nil else { throw BuildError.badRange }
            a += ["-f", rangeFrom, "-l", rangeTo]
        }
        switch smartsMode {
        case .none: break
        case .matching, .notMatching:
            let s = smarts.trimmingCharacters(in: .whitespaces)
            guard !s.isEmpty else { throw BuildError.noSmarts }
            a += [smartsMode == .matching ? "-s" : "-v", s]
        }
        if useFilter, !filter.trimmingCharacters(in: .whitespaces).isEmpty {
            a += ["--filter", filter.trimmingCharacters(in: .whitespaces)]
        }

        // Hydrogens
        switch hydrogens {
        case .unchanged: break
        case .delete: a.append("-d")
        case .add: a.append("-h")
        case .addForPH:
            guard Double(pH) != nil else { throw BuildError.badPH }
            a += ["-p", pH]
        case .addPolar: a.append("--AddPolarH")
        case .addNonPolar: a.append("--AddNonPolarH")
        case .deletePolar: a.append("--DelPolarH")
        case .deleteNonPolar: a.append("--DelNonPolarH")
        }

        // General flags
        if removeSalts { a.append("-r") }
        if dativeBonds { a.append("-b") }
        if centre { a.append("-c") }
        if continueOnError { a.append("-e") }
        if join { a.append("-j") }
        if split { a.append("-m") }
        if unique { a.append("--unique") }
        if canonical { a.append("--canonical") }
        if gen2D { a.append("--gen2d") }
        if gen3D { a += ["--gen3d", gen3DSpeed] }
        if gzip { a.append("-z") }

        // Structure processing
        if separate { a.append("--separate") }
        if neutralize { a.append("--neutralize") }
        if !partialCharge.isEmpty { a += ["--partialcharge", partialCharge] }
        if translateKeywords { a.append("-k") }
        if !fillUnitCell.isEmpty { a += ["--fillUC", fillUnitCell] }
        if readConformers { a.append("--readconformer") }
        if writeConformers { a.append("--writeconformers") }

        // Titles & properties
        if setTitle { a += ["--title", title] }
        if !addToTitle.isEmpty { a += ["--addtotitle", addToTitle] }
        if addFilename { a.append("--addfilename") }
        if addInIndex { a.append("--addinindex") }
        if addOutIndex { a.append("--addoutindex") }
        if appendToTitle, !appendValues.trimmingCharacters(in: .whitespaces).isEmpty {
            a += ["--append", appendValues.trimmingCharacters(in: .whitespaces)]
        }
        let pname = propertyName.trimmingCharacters(in: .whitespaces)
        if !pname.isEmpty { a += ["--property", pname, propertyValue] }
        let add = addDescriptors.trimmingCharacters(in: .whitespaces)
        if !add.isEmpty { a += ["--add", add] }
        let del = deleteProperties.trimmingCharacters(in: .whitespaces)
        if !del.isEmpty { a += ["--delete", del] }
        return a
    }
}
