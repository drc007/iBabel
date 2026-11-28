//
//  iBabelTests.swift
//  iBabelTests
//

import XCTest
@testable import iBabel

final class FormatCatalogTests: XCTestCase {

    func testFormatsAreAlphabeticalAndUnique() {
        let codes = FormatCatalog.all.map(\.code)
        XCTAssertEqual(codes, codes.sorted { ($0.lowercased(), $0) < ($1.lowercased(), $1) })
        XCTAssertEqual(Set(codes).count, codes.count)
    }

    func testNewFormatsPresent() {
        XCTAssertEqual(FormatCatalog.format(code: "wln")?.read, true)
        XCTAssertEqual(FormatCatalog.format(code: "wln")?.write, false)
        XCTAssertEqual(FormatCatalog.format(code: "mae")?.write, true)
        XCTAssertEqual(FormatCatalog.format(code: "xtc")?.read, true)
        XCTAssertEqual(FormatCatalog.format(code: "ket")?.write, true)       // new in Open Babel 3.2
        XCTAssertEqual(FormatCatalog.format(code: "cjson")?.read, true)
        XCTAssertFalse(FormatCatalog.all.contains { $0.description.hasSuffix("]") })
    }

    func testCodeFromTitle() {
        XCTAssertEqual(FormatCatalog.code(fromTitle: "sdf -- MDL MOL format"), "sdf")
        XCTAssertNil(FormatCatalog.code(fromTitle: FormatCatalog.autodetectTitle))
    }

    func testParseOptions() {
        let help = """
        fs  Fastsearch format
        Some prose.

        Write Options (when making index) e.g. -xfFP3
         f# Fingerprint type
             If not specified, the default fingerprint (currently FP2) is used
         N# Fold fingerprint to # bits
         u  Update an existing index

        Read Options (when searching) e.g. -at0.7
         t# Do similarity search:#mols or # as min Tanimoto
         a  Add Tanimoto coeff to title in similarity search

        """
        let opts = FormatCatalog.parseOptions(helpText: help)
        XCTAssertEqual(opts.map { $0.argument(value: "X") }, ["-xfX", "-xNX", "-xu", "-atX", "-aa"])
        XCTAssertEqual(opts.filter(\.takesValue).count, 3)
    }

    func testParseOptionWithAngleValue() {
        let help = "Write Options e.g. -xu\n u no element-specific atom coloring\n b <color> background color, default white\n"
        let opts = FormatCatalog.parseOptions(helpText: help)
        XCTAssertEqual(opts.count, 2)
        XCTAssertTrue(opts[1].takesValue)
        XCTAssertEqual(opts[1].argument(value: "none"), "-xbnone")
        XCTAssertEqual(opts[1].summary, "background color, default white")
    }
}

final class ConvertOptionsTests: XCTestCase {

    func testBasicArguments() throws {
        var o = ConvertOptions()
        o.inputPath = "/tmp/in file.sdf"
        o.outputPath = "/tmp/out.smi"
        o.outputFormat = "smi"
        o.removeSalts = true
        o.hydrogens = .addForPH
        o.pH = "7.4"
        o.gen3D = true
        o.gen3DSpeed = "fast"
        XCTAssertEqual(try o.arguments(),
                       ["/tmp/in file.sdf", "-osmi", "-O", "/tmp/out.smi", "-p", "7.4", "-r", "--gen3d", "fast"])
    }

    func testOutputExtensionAdded() {
        var o = ConvertOptions()
        o.inputPath = "/tmp/a.sdf"
        o.outputPath = "/tmp/result"
        o.outputFormat = "mol2"
        XCTAssertEqual(o.resolvedOutputPath(), "/tmp/result.mol2")
        o.outputPath = "/tmp/my.folder/result"
        XCTAssertEqual(o.resolvedOutputPath(), "/tmp/my.folder/result.mol2")
        o.gzip = true
        XCTAssertEqual(o.resolvedOutputPath(), "/tmp/my.folder/result.mol2.gz")
    }

    func testOutputFolder() {
        var o = ConvertOptions()
        o.inputPath = "/data/set.sdf"
        o.outputPath = NSTemporaryDirectory()
        o.outputFormat = "smi"
        XCTAssertTrue(o.resolvedOutputPath().hasSuffix("/set_converted.smi"))
    }

    func testTitlesAndStructureGroups() throws {
        var o = ConvertOptions()
        o.inputPath = "a.sdf"; o.outputPath = "b.sdf"
        o.addToTitle = " batch1"; o.addFilename = true; o.addOutIndex = true
        o.propertyName = "Source"; o.propertyValue = "ChEMBL 37"
        o.addDescriptors = "MW logP"; o.deleteProperties = "junk"
        o.separate = true; o.neutralize = true; o.partialCharge = "gasteiger"
        o.fillUnitCell = "strict"; o.writeConformers = true; o.translateKeywords = true
        let a = try o.arguments()
        for expected in [["--addtotitle", " batch1"], ["--addfilename"], ["--addoutindex"],
                         ["--property", "Source", "ChEMBL 37"], ["--add", "MW logP"], ["--delete", "junk"],
                         ["--separate"], ["--neutralize"], ["--partialcharge", "gasteiger"],
                         ["--fillUC", "strict"], ["--writeconformers"], ["-k"]] {
            XCTAssertTrue(a.containsSequence(expected), "missing \(expected) in \(a)")
        }
    }

    func testUntickedOptionsAreNotUsed() throws {
        var o = ConvertOptions()
        o.inputPath = "a.sdf"; o.outputPath = "b.smi"
        o.filter = "MW<300"; o.useFilter = false
        o.appendValues = "MW"; o.appendToTitle = false
        o.rangeFrom = "1"; o.rangeTo = "5"; o.useRange = false
        XCTAssertEqual(try o.arguments(), ["a.sdf", "-O", "b.smi"])
    }

    func testValidation() {
        var o = ConvertOptions()
        XCTAssertThrowsError(try o.arguments())
        o.inputPath = "a.sdf"; o.outputPath = "b.smi"
        o.smartsMode = .matching
        XCTAssertThrowsError(try o.arguments()) { XCTAssertEqual($0 as? ConvertOptions.BuildError, .noSmarts) }
        o.smarts = "c1ccccc1[OH]"
        XCTAssertEqual(try o.arguments(), ["a.sdf", "-O", "b.smi", "-s", "c1ccccc1[OH]"])
    }

    func testCommandLineParser() {
        XCTAssertEqual(CommandLineParser.split(#"obabel 'my file.sdf' -s "c1ccccc1" -O out\ x.smi"#),
                       ["obabel", "my file.sdf", "-s", "c1ccccc1", "-O", "out x.smi"])
        let args = ["-:C(=O)O", "-s", "it's"]
        XCTAssertEqual(CommandLineParser.split(ShellQuoting.commandLine("obabel", args)), ["obabel"] + args)
    }
}

final class FileScannerTests: XCTestCase {

    func testCounts() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("scan-test.sdf")
        let record = "mol\n  test\n\n  0  0  0  0  0  0  0  0  0  0999 V2000\nM  END\n> <MW>\n12\n\n> <Name>\nx\n\n$$$$\n"
        try String(repeating: record, count: 1000).write(to: url, atomically: true, encoding: .utf8)
        let one = try FileScanner.count(url, threads: 1)
        let many = try FileScanner.count(url, threads: 8)
        XCTAssertEqual(one, FileScanner.Counts(lines: 12_000, records: 1000))
        XCTAssertEqual(many, one)
        XCTAssertEqual(try FileScanner.sdTags(url), ["MW", "Name"])
    }
}

final class ObabelIntegrationTests: XCTestCase {

    /// A saved obabel path that no longer exists falls back to auto-detection.
    func testStaleSavedPathFallsBack() throws {
        try XCTSkipUnless(OpenBabel.detectPath() != nil, "no obabel in the usual places")
        let defaults = UserDefaults.standard
        let original = defaults.string(forKey: OpenBabel.pathDefaultsKey)
        defer {
            if let original { defaults.set(original, forKey: OpenBabel.pathDefaultsKey) }
            else { defaults.removeObject(forKey: OpenBabel.pathDefaultsKey) }
        }
        defaults.set("/nonexistent/folder/obabel", forKey: OpenBabel.pathDefaultsKey)
        XCTAssertEqual(OpenBabel.obabelURL?.path, OpenBabel.detectPath())
    }

    func testConvertSmiles() async throws {
        try XCTSkipUnless(OpenBabel.isConfigured, "obabel not installed")
        let r = try await OpenBabel.runChecked(["-:c1ccccc1O phenol", "-ocan"])
        XCTAssertTrue(r.output.hasPrefix("Oc1ccccc1"))
        XCTAssertEqual(OpenBabel.convertedCount(in: r.errorOutput), 1)
    }

    /// Every format the installed obabel reads or writes is in the catalog.
    func testCatalogCoversInstalledObabel() async throws {
        try XCTSkipUnless(OpenBabel.isConfigured, "obabel not installed")
        let read = await OpenBabel.formatCodes(write: false)
        let write = await OpenBabel.formatCodes(write: true)
        XCTAssertTrue(read.subtracting(FormatCatalog.inputFormats.map(\.code)).isEmpty,
                      "missing input formats: \(read.subtracting(FormatCatalog.inputFormats.map(\.code)))")
        XCTAssertTrue(write.subtracting(FormatCatalog.outputFormats.map(\.code)).isEmpty,
                      "missing output formats: \(write.subtracting(FormatCatalog.outputFormats.map(\.code)))")
    }

    func testFormatHelpParses() async throws {
        try XCTSkipUnless(OpenBabel.isConfigured, "obabel not installed")
        let opts = await FormatCatalog.options(for: "smi", kind: .write)
        XCTAssertTrue(opts.contains { $0.letters == "t" })
    }
}

final class ConvertIntegrationTests: XCTestCase {

    func testConversionsWithNewOptions() async throws {
        try XCTSkipUnless(OpenBabel.isConfigured)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ibabel-convert-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let input = dir.appendingPathComponent("in.smi")
        try "[Na+].[O-]C(=O)c1ccccc1O salicylate\nCC(=O)Oc1ccccc1C(=O)O aspirin\n".write(to: input, atomically: true, encoding: .utf8)

        var o = ConvertOptions()
        o.inputPath = input.path
        for (fmt, check) in [("smi", "salicylate"), ("mol2", "@<TRIPOS>MOLECULE"), ("svg", "<svg")] {
            o.outputFormat = fmt
            o.outputPath = dir.appendingPathComponent("out").path
            let r = try await OpenBabel.runChecked(try o.arguments())
            XCTAssertEqual(OpenBabel.convertedCount(in: r.errorOutput), 2, fmt)
            let text = try String(contentsOfFile: o.resolvedOutputPath())
            XCTAssertTrue(text.contains(check), fmt)
        }

        // Structure processing + titles: strip salt, neutralise, add property and descriptors.
        o.outputFormat = "sdf"
        o.outputPath = dir.appendingPathComponent("processed.sdf").path
        o.removeSalts = true
        o.neutralize = true
        o.addToTitle = "_v2"
        o.propertyName = "Source"; o.propertyValue = "iBabel test"
        o.addDescriptors = "MW logP"
        let r = try await OpenBabel.runChecked(try o.arguments())
        XCTAssertEqual(OpenBabel.convertedCount(in: r.errorOutput), 2)
        let sdf = try String(contentsOfFile: o.outputPath)
        XCTAssertTrue(sdf.hasPrefix("salicylate_v2"))
        XCTAssertTrue(sdf.contains("<Source>"))
        XCTAssertTrue(sdf.contains("<MW>"))
        XCTAssertFalse(sdf.contains(" Na "))           // salt removed

        // Partial charges (note: obabel drops some charged salts with gasteiger + SDF output).
        o.inputPath = input.path
        o.removeSalts = false; o.neutralize = false; o.addToTitle = ""; o.propertyName = ""; o.addDescriptors = ""
        o.partialCharge = "gasteiger"
        o.outputFormat = "mol2"
        o.outputPath = dir.appendingPathComponent("charges.mol2").path
        let c = try await OpenBabel.runChecked(try o.arguments())
        XCTAssertGreaterThanOrEqual(OpenBabel.convertedCount(in: c.errorOutput) ?? 0, 1)
        XCTAssertTrue(try String(contentsOfFile: o.outputPath).contains("aspirin"))
    }
}

final class SearchTests: XCTestCase {

    func testArguments() throws {
        var o = SearchOptions()
        o.query = "c1ccccc1O"
        XCTAssertEqual(try o.arguments(database: "/d/set.sdf", outputPath: nil), ["/d/set.sdf", "-osmi", "-s", "c1ccccc1O"])
        o.namesOnly = true
        XCTAssertEqual(try o.arguments(database: "/d/set.sdf", outputPath: nil), ["/d/set.sdf", "-otxt", "-s", "c1ccccc1O"])
        o.kind = .similarityThreshold
        XCTAssertThrowsError(try o.arguments(database: "/d/set.sdf", outputPath: nil))
        XCTAssertEqual(try o.arguments(database: "/d/set.fs", outputPath: "/d/hits.txt"),
                       ["/d/set.fs", "-otxt", "-O", "/d/hits.txt", "-s", "c1ccccc1O", "-at0.7"])
        XCTAssertEqual(try o.arguments(database: "/d/set.fs", outputPath: nil, tanimotoInTitle: true),
                       ["/d/set.fs", "-otxt", "-s", "c1ccccc1O", "-at0.7", "-aa"])
        o.fingerprint = "MACCS"; o.databasePath = "/d/set.sdf"
        XCTAssertEqual(try o.indexArguments(indexPath: "/d/set.MACCS.fs"),
                       ["/d/set.sdf", "-ofs", "-O", "/d/set.MACCS.fs", "-xfMACCS"])
    }

    func testScoreParsing() {
        let hits = SearchViewModel.parseSmiles("c1ccccc1O\tphenol 0.8137\nCCO\t0.5\nCN\tmethyl amine 2\n", similarity: true)
        XCTAssertEqual(hits.map(\.title), ["phenol", "", "methyl amine 2"])
        XCTAssertEqual(hits.map(\.similarity), [0.8137, 0.5, nil])     // 2 is not a Tanimoto value
        XCTAssertEqual(hits[0].similarityText, "0.814")
        let plain = SearchViewModel.parseSmiles("CCO\tethanol 0.5\n", similarity: false)
        XCTAssertEqual(plain[0].title, "ethanol 0.5")
        XCTAssertNil(plain[0].similarity)
        let names = SearchViewModel.parseNames("aspirin 1\nphenol 0.42\n", similarity: true)
        XCTAssertEqual(names.map(\.title), ["aspirin", "phenol"])
        XCTAssertEqual(names.map(\.similarity), [1, 0.42])
    }

    func testIndexedSimilarityWithChosenFingerprint() async throws {
        try XCTSkipUnless(OpenBabel.isConfigured, "obabel not installed")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ibabel-search-test", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let db = dir.appendingPathComponent("set.smi")
        try "c1ccccc1O phenol\nc1ccccc1N aniline\nCCO ethanol\nc1ccccc1Cl chlorobenzene\nCC(=O)Oc1ccccc1C(=O)O aspirin\n"
            .write(to: db, atomically: true, encoding: .utf8)
        var o = SearchOptions()
        o.databasePath = db.path
        o.fingerprint = "MACCS"
        let idx = FastSearchIndex.defaultIndexURL(for: db, fingerprint: "MACCS")
        try await OpenBabel.runChecked(try o.indexArguments(indexPath: idx.path))
        XCTAssertEqual(FastSearchIndex.fingerprint(of: idx), "MACCS")

        o.query = "c1ccccc1O"
        o.kind = .similarityTop
        o.topN = "2"
        o.namesOnly = true
        o.addTanimotoToTitle = false
        let r = try await OpenBabel.runChecked(try o.arguments(database: idx.path, outputPath: nil))
        let names = r.output.split(separator: "\n").map(String.init)
        XCTAssertEqual(names.count, 2)
        XCTAssertEqual(names.first, "phenol")
        // With -aa the score comes back attached to the title and is split off.
        let scored = try await OpenBabel.runChecked(try o.arguments(database: idx.path, outputPath: nil, tanimotoInTitle: true))
        let parsed = SearchViewModel.parseNames(scored.output, similarity: true)
        XCTAssertEqual(parsed.first?.title, "phenol")
        XCTAssertEqual(parsed.first?.similarity, 1.0)

        o.kind = .substructure
        o.namesOnly = false
        let sub = try await OpenBabel.runChecked(try o.arguments(database: db.path, outputPath: nil))
        let hits = SearchViewModel.parseSmiles(sub.output)
        XCTAssertEqual(hits.map(\.title), ["phenol", "aspirin"])
    }
}

final class MolfileEditTests: XCTestCase {
    func testSDRecordKeepsDataFields() {
        let edited = "\n  Ketcher 11232616\n\n  1  0  0  0  0  0  0  0  0  0999 V2000\n    0.0000    0.0000    0.0000 Cl  0  0\nM  END\n"
        let original = "old\n  x\n\n  0  0  0  0  0  0  0  0  0  0999 V2000\nM  END\n> <ID>\n42\n\n> <Source>\nX\n\n$$$$\n"
        let rec = MolfileEdit.sdRecord(edited: edited, original: original, name: "mol7")
        XCTAssertTrue(rec.hasPrefix("mol7\n  Ketcher"))
        XCTAssertTrue(rec.contains(" Cl "))
        XCTAssertTrue(rec.contains("M  END\n> <ID>\n42\n\n> <Source>\nX\n\n$$$$\n"))
        XCTAssertEqual(rec.components(separatedBy: "$$$$").count, 2)
        let bare = MolfileEdit.sdRecord(edited: edited, original: nil, name: "n")
        XCTAssertTrue(bare.hasSuffix("M  END\n$$$$\n"))
    }
}

final class RecordIndexTests: XCTestCase {

    func testSDFIndexAndRawRecords() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("index-test.sdf")
        let rec = { (name: String) in "\(name)\n  x\n\n  0  0  0  0  0  0  0  0  0  0999 V2000\nM  END\n$$$$\n" }
        try (rec("first") + rec("") + rec("third") + "\n").write(to: url, atomically: true, encoding: .utf8)
        let index = RecordIndex(url: url)
        let records = try await index.load(firstID: 10)
        XCTAssertEqual(records.map(\.name), ["first", "mol2", "third"])
        XCTAssertEqual(records.map(\.id), [10, 11, 12])
        XCTAssertEqual(try index.rawRecord(3), rec("third"))
        XCTAssertNil(try index.rawRecord(4))
    }

    func testSmilesIndexAndFilter() async throws {
        try XCTSkipUnless(OpenBabel.isConfigured)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("index-test.smi")
        try "c1ccccc1O phenol\n\nCCO ethanol 2\nc1ccccc1N\n".write(to: url, atomically: true, encoding: .utf8)
        let index = RecordIndex(url: url)
        let records = try await index.load(firstID: 0)
        XCTAssertEqual(records.map(\.name), ["phenol", "ethanol 2", "mol3"])
        XCTAssertEqual(records.map(\.smiles), ["c1ccccc1O", "CCO", "c1ccccc1N"])
        // obabel skips the blank line too, so its indexes line up with ours.
        let aromatic = try await index.matching(smarts: "c1ccccc1", exclude: false, filter: nil)
        XCTAssertEqual(aromatic, [1, 3])
        let notAromatic = try await index.matching(smarts: "c1ccccc1", exclude: true, filter: nil)
        XCTAssertEqual(notAromatic, [2])
        let light = try await index.matching(smarts: nil, exclude: false, filter: "MW<60")
        XCTAssertEqual(light, [2])
        let (args, stdin) = try index.obabelInput(2)
        let out = try await OpenBabel.runChecked(args + ["-ocan"], stdin: stdin).output
        XCTAssertTrue(out.hasPrefix("CCO"))
    }
}

extension Array where Element: Equatable {
    func containsSequence(_ seq: [Element]) -> Bool {
        guard !seq.isEmpty, seq.count <= count else { return seq.isEmpty }
        return (0...(count - seq.count)).contains { Array(self[$0..<($0 + seq.count)]) == seq }
    }
}

final class HydrogenQueryTests: XCTestCase {
    func testExplicitHydrogensAreRemovedFromQuerySmiles() async throws {
        try XCTSkipUnless(OpenBabel.obabelURL != nil, "obabel not installed")
        let stripped = await OpenBabel.smilesWithoutHydrogens("[H]c1c([H])c(Cl)c([H])c([H])c1C(=O)N([H])[H]")
        XCTAssertFalse(stripped.contains("H"), stripped)
        XCTAssertTrue(stripped.contains("Cl"), stripped)
        // Unchanged when there is nothing to strip.
        let plain = await OpenBabel.smilesWithoutHydrogens("c1ccccc1O")
        XCTAssertEqual(plain, "c1ccccc1O")
    }
}

final class RandomSelectionTests: XCTestCase {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ibabel-random-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    /// An SD record with an empty structure and the given fields.
    private func record(_ title: String, _ fields: [(String, String)]) -> String {
        "\(title)\n  test\n\n  0  0  0  0  0  0  0  0  0  0999 V2000\nM  END\n"
            + fields.map { "> <\($0.0)>\n\($0.1)\n\n" }.joined() + "$$$$\n"
    }

    func testOutputNameIncludesSampleSize() {
        let path = ToolsViewModel.randomOutputPath
        XCTAssertEqual(path(URL(fileURLWithPath: "/d/chembl_37.sdf"), "100"), "/d/chembl_37_random_100.sdf")
        XCTAssertEqual(path(URL(fileURLWithPath: "/d/set.smi"), " 50 "), "/d/set_random_50.smi")
        XCTAssertEqual(path(URL(fileURLWithPath: "/d/set.sdf"), ""), "/d/set_random.sdf")
        XCTAssertEqual(path(URL(fileURLWithPath: "/d/set.sdf"), "abc"), "/d/set_random.sdf")
        XCTAssertEqual(path(URL(fileURLWithPath: "/d/set.sdf"), "0"), "/d/set_random.sdf")
        XCTAssertEqual(path(URL(fileURLWithPath: "/d/set"), "10"), "/d/set_random_10.sdf")
    }

    @MainActor
    func testOutputNameFollowsSampleSizeUntilEdited() throws {
        let input = try tempDir().appendingPathComponent("lib.sdf")
        try record("a", [("MW", "200")]).write(to: input, atomically: true, encoding: .utf8)
        let m = ToolsViewModel()
        m.selected = .randomSelection
        m.settings.sampleSize = "100"
        m.settings.inputPath = input.path
        m.inputChosen(input)
        let dir = input.deletingLastPathComponent().path
        XCTAssertEqual(m.settings.outputPath, dir + "/lib_random_100.sdf")
        m.settings.sampleSize = "250"; m.sampleSizeChanged()
        XCTAssertEqual(m.settings.outputPath, dir + "/lib_random_250.sdf")
        m.settings.outputPath = "/elsewhere/mine.sdf"
        m.settings.sampleSize = "5"; m.sampleSizeChanged()
        m.inputChosen(input)
        XCTAssertEqual(m.settings.outputPath, "/elsewhere/mine.sdf")
    }

    func testFieldNameAliases() {
        let mwNames = ["MW", "MW.", "MWt", "Mwt", "MolWt", "mol. wt.", "Mol Weight", "molecular weight", "Molecular_Weight"]
        let logPNames = ["XLogP", "cLogP", "ClogP", "LogP", "logp", "calc LogP", "AlogP", "MlogP", "eLogP", "SlogP"]
        XCTAssertEqual(RandomSelection.matchingFields(mwNames + ["chembl_id", "MWfreebase"], for: .mw), mwNames)
        XCTAssertEqual(RandomSelection.matchingFields(logPNames + ["chembl_id", "logD"], for: .logP), logPNames)
        XCTAssertTrue(RandomSelection.matchingFields(["chembl_id"], for: .mw).isEmpty)
    }

    func testRecordEnds() throws {
        let dir = try tempDir()
        let sdf = dir.appendingPathComponent("a.sdf")
        let text = record("one", []) + record("two", []) + "last\n  x\n\n  0  0  0  0  0  0  0  0  0  0999 V2000\nM  END"
        try text.write(to: sdf, atomically: true, encoding: .utf8)
        let ends = try FileScanner.recordEnds(sdf, sdf: true, threads: 1)
        XCTAssertEqual(ends.count, 3)
        XCTAssertEqual(ends.last, text.utf8.count)
        // Trailing blank line after the last $$$$ is not a record.
        try (record("one", []) + record("two", []) + "\n").write(to: sdf, atomically: true, encoding: .utf8)
        XCTAssertEqual(try FileScanner.recordEnds(sdf, sdf: true).count, 2)

        let smi = dir.appendingPathComponent("a.smi")
        try "CCO ethanol\nc1ccccc1 benzene\nC methane".write(to: smi, atomically: true, encoding: .utf8)
        XCTAssertEqual(try FileScanner.recordEnds(smi, sdf: false), [12, 29, 38])
    }

    func testTextHelpers() {
        let r = record("CHEMBL1", [("MW", "355.4 g/mol"), ("cLogP", "2.1")])
        XCTAssertEqual(RandomSelection.sdTitle(r), "CHEMBL1")
        XCTAssertEqual(RandomSelection.sdValue(r, field: "MW").flatMap(RandomSelection.number), 355.4)
        XCTAssertEqual(RandomSelection.sdValue(r, field: "cLogP"), "2.1")
        XCTAssertNil(RandomSelection.sdValue(r, field: "logP"))
        let added = RandomSelection.addingFields([("MW", "1.5")], to: r)
        XCTAssertTrue(added.hasSuffix("> <cLogP>\n2.1\n\n> <MW>\n1.5\n\n$$$$\n"), added)
        XCTAssertEqual(RandomSelection.addingToSmilesTitle(["46.07", "-0.0014"], to: "CCO ethanol\n"), "CCO ethanol 46.07 -0.0014\n")
        XCTAssertEqual(RandomSelection.smilesWithTitle("CCO ethanol\n", "7"), "CCO 7\n")
        XCTAssertEqual(RandomSelection.shuffledIndices(10, seed: 42), RandomSelection.shuffledIndices(10, seed: 42))
        XCTAssertEqual(Set(RandomSelection.shuffledIndices(1000, seed: 1)), Set(0..<1000))
    }

    /// Values from the file's own fields: every pick is in range, same seed = same file,
    /// and records are copied unchanged.
    func testSelectionFromFileFields() async throws {
        let dir = try tempDir()
        let input = dir.appendingPathComponent("in.sdf")
        let records = (0..<200).map { i in
            record("m\(i)", [("Mol Weight", String(100 + i * 5)), ("cLogP", String(format: "%.2f", -3 + Double(i) * 0.05))])
        }
        try records.joined().write(to: input, atomically: true, encoding: .utf8)
        var o = RandomSelection.Options(input: input, output: dir.appendingPathComponent("out.sdf"), sdf: true, count: 25,
                                        mwRange: .init(min: 300, max: 800), logPRange: .init(min: nil, max: 5),
                                        mwSource: .field("Mol Weight"), logPSource: .field("cLogP"), seed: 7)
        let first = try await RandomSelection.run(o, progress: { _ in })
        XCTAssertEqual(first.selected.count, 25)
        XCTAssertTrue(first.selected.allSatisfy { ($0.values[.mw] ?? 0) >= 300 && ($0.values[.mw] ?? 0) <= 800 })
        XCTAssertEqual(first.selected.map(\.index), first.selected.map(\.index).sorted())
        let out1 = try String(contentsOf: o.output, encoding: .utf8)
        XCTAssertEqual(out1, first.selected.map { records[$0.index] }.joined())

        o.output = dir.appendingPathComponent("out2.sdf")
        _ = try await RandomSelection.run(o, progress: { _ in })
        XCTAssertEqual(try String(contentsOf: o.output, encoding: .utf8), out1)

        // Asking for more than pass: all passing records (MW 300–800 → i 40…140 = 101).
        o.count = 1000
        let all = try await RandomSelection.run(o, progress: { _ in })
        XCTAssertEqual(all.selected.count, 101)
        XCTAssertEqual(all.summary.outsideMW, 99)
    }

    /// Declining the long-run confirmation stops the run and writes no file.
    func testDecliningLongRunWritesNothing() async throws {
        let dir = try tempDir()
        let input = dir.appendingPathComponent("in.sdf")
        try (0..<10_000).map { record("m\($0)", [("MW", String($0))]) }.joined().write(to: input, atomically: true, encoding: .utf8)
        let o = RandomSelection.Options(input: input, output: dir.appendingPathComponent("out.sdf"), sdf: true, count: 10,
                                        mwRange: .init(min: 50_000, max: nil), logPRange: nil, mwSource: .field("MW"), seed: 1)
        do {
            _ = try await RandomSelection.run(o, longRunSeconds: 0, progress: { _ in }, confirmLongRun: { _ in false })
            XCTFail("expected cancellation")
        } catch is CancellationError {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: o.output.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["in.sdf"])
    }

    /// Cancelling a running selection throws and writes no file.
    func testCancelWritesNothing() async throws {
        let dir = try tempDir()
        let input = dir.appendingPathComponent("in.sdf")
        try (0..<50_000).map { record("", [("ID", "X\($0)"), ("MW", String($0 % 700))]) }.joined()
            .write(to: input, atomically: true, encoding: .utf8)
        let o = RandomSelection.Options(input: input, output: dir.appendingPathComponent("out.sdf"), sdf: true, count: 40_000,
                                        mwRange: .init(min: 100, max: 500), logPRange: nil, mwSource: .field("MW"), seed: 2)
        let task = Task { try await RandomSelection.run(o, progress: { _ in }) }
        task.cancel()
        do { _ = try await task.value; XCTFail("expected cancellation") } catch is CancellationError {}
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["in.sdf"])
        // Titles fall back to the first field when the title line is empty.
        XCTAssertEqual(RandomSelection.firstFieldValue(record("", [("ID", "X7")])), "X7")
    }

    /// Values calculated by Open Babel are added to the output as new fields.
    func testSelectionWithCalculatedValues() async throws {
        try XCTSkipUnless(OpenBabel.obabelURL != nil, "obabel not installed")
        let dir = try tempDir()
        let smiles = dir.appendingPathComponent("in.smi")
        try ["CCO ethanol", "c1ccccc1 benzene", "CCCCCCCCCCCCCCCCCCCCCCCCCCCCCC triacontane", "OC(=O)c1ccccc1O salicylic",
             "", "CC(=O)Oc1ccccc1C(=O)O aspirin", "not_a_smiles bad"].joined(separator: "\n")
            .write(to: smiles, atomically: true, encoding: .utf8)
        let sdf = dir.appendingPathComponent("in.sdf")
        try await OpenBabel.runChecked([smiles.path, "-O", sdf.path, "-e", "--gen2D"])

        let o = RandomSelection.Options(input: sdf, output: dir.appendingPathComponent("out.sdf"), sdf: true, count: 10,
                                        mwRange: .init(min: 40, max: 200), logPRange: .init(min: -1, max: 5),
                                        seed: 3, obabel: OpenBabel.obabelURL, workers: 2)
        let result = try await RandomSelection.run(o, progress: { _ in })
        XCTAssertEqual(Set(result.selected.map(\.title)), ["ethanol", "benzene", "salicylic", "aspirin"])
        let out = try String(contentsOf: o.output, encoding: .utf8)
        XCTAssertEqual(out.components(separatedBy: "> <MW>").count - 1, 4)
        XCTAssertEqual(out.components(separatedBy: "> <logP>").count - 1, 4)

        let s = RandomSelection.Options(input: smiles, output: dir.appendingPathComponent("out.smi"), sdf: false, count: 10,
                                        mwRange: .init(min: 40, max: 200), logPRange: nil, seed: 3,
                                        obabel: OpenBabel.obabelURL, workers: 2)
        let smiResult = try await RandomSelection.run(s, progress: { _ in })
        XCTAssertEqual(smiResult.selected.count, 4)
        let lines = try String(contentsOf: s.output, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(lines.first?.hasPrefix("CCO ethanol 46.0"), true, "\(lines)")
    }
}

final class DuplicateCheckTests: XCTestCase {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ibabel-dup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func record(_ title: String, _ fields: [(String, String)]) -> String {
        "\(title)\n  test\n\n  0  0  0  0  0  0  0  0  0  0999 V2000\nM  END\n"
            + fields.map { "> <\($0.0)>\n\($0.1)\n\n" }.joined() + "$$$$\n"
    }

    private func values(_ text: String, _ field: String) -> [String] {
        text.components(separatedBy: "$$$$\n").dropLast().map { RandomSelection.sdValue($0, field: field) ?? "" }
    }

    let aspirin = "BSYNRYMUTXBXSQ-UHFFFAOYSA-N"
    let lAla = "QNAYBMKLOCPYGJ-REOHCLBHSA-N"
    let dAla = "QNAYBMKLOCPYGJ-UWTATZPHSA-N"

    func testAliasesAndKeys() {
        let names = ["InChIKey", "INCHIKEY", "inchi_key", "Standard InChIKey", "StdInChIKey", "InChIKey-Std"]
        XCTAssertEqual(DuplicateCheck.matchingFields(names + ["InChI", "chembl_id", "SMILES"]), names)
        XCTAssertNotNil(DuplicateCheck.Key(aspirin))
        XCTAssertEqual(DuplicateCheck.Key(aspirin)?.text, aspirin)
        XCTAssertEqual(DuplicateCheck.Key("ZZZZZZZZZZZZZZ-ZZZZZZZZZZ-Z")?.text, "ZZZZZZZZZZZZZZ-ZZZZZZZZZZ-Z")
        for bad in ["", "InChI=1S/C2H6O", "BSYNRYMUTXBXSQ-UHFFFAOYSA", "bsynrymutxbxsq-uhfffaoysa-n",
                    "BSYNRYMUTXBXSQ_UHFFFAOYSA-N", "BSYNRYMUTXBXS1-UHFFFAOYSA-N"] {
            XCTAssertNil(DuplicateCheck.Key(bad), bad)
        }
        let l = DuplicateCheck.Key(lAla)!, d = DuplicateCheck.Key(dAla)!
        XCTAssertNotEqual(l, d)
        XCTAssertEqual(l.connectivity, d.connectivity)
        XCTAssertNotEqual(l.connectivity, DuplicateCheck.Key(aspirin)!.connectivity)
        // Ordering follows the text.
        XCTAssertEqual(l < d, lAla < dAla)
        XCTAssertEqual(DuplicateCheck.Key(aspirin)! < l, aspirin < lAla)
    }

    func testHashAndSortAgree() {
        let k = [aspirin, nil, lAla, aspirin, dAla, lAla, nil, aspirin].map { $0.flatMap { DuplicateCheck.Key($0) } }
        let expected: [Int32] = [0, -1, 2, 0, 4, 2, -1, 0]
        XCTAssertEqual(DuplicateCheck.firstOccurrenceByHash(k), expected)
        XCTAssertEqual(DuplicateCheck.firstOccurrenceBySort(k), expected)
        let c = k.map { $0?.connectivity }
        XCTAssertEqual(DuplicateCheck.firstOccurrenceByHash(c), [0, -1, 2, 0, 2, 2, -1, 0])
        XCTAssertEqual(DuplicateCheck.firstOccurrenceBySort(c), [0, -1, 2, 0, 2, 2, -1, 0])
    }

    /// Times hash-table matching against sorting. Run with -O for meaningful numbers;
    /// TEST_RUNNER_IBABEL_BENCH_KEYS=<file of "title key" lines> adds a real key set.
    func testBenchmarkHashVersusSort() throws {
        func time(_ keys: [DuplicateCheck.Key?], _ label: String) {
            var t = Date()
            let h = DuplicateCheck.firstOccurrenceByHash(keys)
            let hash = Date().timeIntervalSince(t)
            t = Date()
            let s = DuplicateCheck.firstOccurrenceBySort(keys)
            let sort = Date().timeIntervalSince(t)
            XCTAssertEqual(h, s)
            print(String(format: "BENCH %@ n=%d hash=%.1f ms sort=%.1f ms", label, keys.count, hash * 1000, sort * 1000))
        }
        var rng = RandomSelection.SplitMix64(seed: 42)
        func randomKey() -> String {
            let letters = (0 ..< 25).map { _ in Character(UnicodeScalar(UInt8(65 + rng.next() % 26))) }
            var s = String(letters)
            s.insert("-", at: s.index(s.startIndex, offsetBy: 14))
            s.insert("-", at: s.index(s.startIndex, offsetBy: 25))
            return s
        }
        let n = 3_000_000
        let pool = (0 ..< n * 7 / 10).map { _ in DuplicateCheck.Key(randomKey())! }   // about 30% repeats
        let synthetic = (0 ..< n).map { i -> DuplicateCheck.Key? in i < pool.count ? pool[i] : pool[Int(rng.next() % UInt64(pool.count))] }
        time(synthetic, "synthetic")
        if let path = ProcessInfo.processInfo.environment["IBABEL_BENCH_KEYS"],
           let text = try? String(contentsOfFile: path, encoding: .utf8) {
            let real = text.split(separator: "\n").map { line in line.split(separator: " ").last.flatMap { DuplicateCheck.Key($0) } }
            time(real, "real")
        }
    }

    func testFieldModeMarksAndDeletes() async throws {
        let dir = try tempDir()
        let input = dir.appendingPathComponent("in.sdf")
        try [record("A", [("InChIKey", aspirin)]), record("B", [("InChIKey", lAla)]),
             record("C", [("InChIKey", aspirin)]), record("D", [("InChIKey", dAla)]),
             record("E", [("InChIKey", aspirin)])].joined()
            .write(to: input, atomically: true, encoding: .utf8)
        var o = DuplicateCheck.Options(input: input, output: dir.appendingPathComponent("marked.sdf"), sdf: true,
                                       keySource: .field("InChIKey"), existingFields: ["InChIKey"], workers: 2)
        let marked = try await DuplicateCheck.run(o, progress: { _ in })
        XCTAssertEqual(marked.summary.records, 5)
        XCTAssertEqual(marked.summary.keysFromField, 5)
        XCTAssertEqual(marked.summary.keysCalculated, 0)
        XCTAssertEqual(marked.summary.unique, 3)
        XCTAssertEqual(marked.summary.groups, 1)
        XCTAssertEqual(marked.summary.duplicates, 2)
        XCTAssertEqual(marked.duplicates.map(\.title), ["C", "E"])
        XCTAssertEqual(marked.duplicates.map(\.firstIndex), [0, 0])
        let text = try String(contentsOf: o.output, encoding: .utf8)
        XCTAssertEqual(values(text, "duplicate"), ["first", "no", "yes", "no", "yes"])
        XCTAssertEqual(values(text, "duplicate_of"), ["", "", "A (record 1)", "", "A (record 1)"])
        XCTAssertFalse(text.contains("InChIKey_obabel"))
        XCTAssertEqual(text.components(separatedBy: "<InChIKey>").count - 1, 5)

        // Connectivity: D-alanine becomes a duplicate of L-alanine. Delete keeps first occurrences.
        o.match = .connectivity
        o.deleteDuplicates = true
        o.output = dir.appendingPathComponent("unique.sdf")
        let unique = try await DuplicateCheck.run(o, progress: { _ in })
        XCTAssertEqual(unique.summary.duplicates, 3)
        XCTAssertEqual(unique.summary.written, 2)
        let u = try String(contentsOf: o.output, encoding: .utf8)
        XCTAssertEqual(u.components(separatedBy: "$$$$\n").dropLast().map(RandomSelection.sdTitle), ["A", "B"])
        XCTAssertEqual(values(u, "duplicate"), ["first", "first"])

        // Re-checking a marked file replaces the old marks instead of adding more.
        let again = DuplicateCheck.Options(input: dir.appendingPathComponent("marked.sdf"), output: dir.appendingPathComponent("again.sdf"),
                                           sdf: true, keySource: .field("InChIKey"),
                                           existingFields: ["InChIKey", "duplicate", "duplicate_of"], workers: 2)
        _ = try await DuplicateCheck.run(again, progress: { _ in })
        let a = try String(contentsOf: again.output, encoding: .utf8)
        XCTAssertEqual(a.components(separatedBy: "<duplicate>").count - 1, 5)
        XCTAssertEqual(values(a, "duplicate"), ["first", "no", "yes", "no", "yes"])
    }

    func testCalculatedKeys() async throws {
        try XCTSkipUnless(OpenBabel.obabelURL != nil, "obabel not installed")
        let dir = try tempDir()
        let smiles = dir.appendingPathComponent("in.smi")
        try ["CC(=O)Oc1ccccc1C(=O)O aspirin", "C[C@H](N)C(=O)O L-ala", "OC(=O)c1ccccc1OC(C)=O aspirin2",
             "C[C@@H](N)C(=O)O D-ala", "not_a_smiles bad", "c1ccccc1 benzene"].joined(separator: "\n")
            .write(to: smiles, atomically: true, encoding: .utf8)
        var o = DuplicateCheck.Options(input: smiles, output: dir.appendingPathComponent("out.smi"), sdf: false,
                                       obabel: OpenBabel.obabelURL, workers: 2)
        let full = try await DuplicateCheck.run(o, progress: { _ in })
        XCTAssertEqual(full.duplicates.map(\.title), ["aspirin2"])
        XCTAssertEqual(full.duplicates.first?.key, aspirin)
        XCTAssertEqual(full.summary.noKey, 1)
        let lines = try String(contentsOf: o.output, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(lines.count, 6)
        XCTAssertEqual(lines[0], "CC(=O)Oc1ccccc1C(=O)O aspirin \(aspirin) duplicate=first")
        XCTAssertEqual(lines[2], "OC(=O)c1ccccc1OC(C)=O aspirin2 \(aspirin) duplicate=yes duplicate_of=record_1")
        XCTAssertTrue(lines[4].hasSuffix("duplicate=no_key"), String(lines[4]))

        o.match = .connectivity
        let conn = try await DuplicateCheck.run(o, progress: { _ in })
        XCTAssertEqual(conn.duplicates.map(\.title), ["aspirin2", "D-ala"])

        // SD input: the calculated key is added as an InChIKey field.
        let sdf = dir.appendingPathComponent("in.sdf")
        _ = try await ProcessRunner.run(OpenBabel.obabelURL!, [smiles.path, "-O", sdf.path, "-e", "--gen2D"])
        let s = DuplicateCheck.Options(input: sdf, output: dir.appendingPathComponent("out.sdf"), sdf: true,
                                       obabel: OpenBabel.obabelURL, workers: 2)
        let r = try await DuplicateCheck.run(s, progress: { _ in })
        XCTAssertEqual(r.summary.duplicates, 1)
        let text = try String(contentsOf: s.output, encoding: .utf8)
        XCTAssertTrue(text.contains("> <InChIKey>\n\(aspirin)\n"))
    }

    func testCancelWritesNothing() async throws {
        let dir = try tempDir()
        let input = dir.appendingPathComponent("in.sdf")
        try (0..<20_000).map { record("M\($0)", [("InChIKey", aspirin)]) }.joined()
            .write(to: input, atomically: true, encoding: .utf8)
        let o = DuplicateCheck.Options(input: input, output: dir.appendingPathComponent("out.sdf"), sdf: true,
                                       keySource: .field("InChIKey"), workers: 2)
        let task = Task { try await DuplicateCheck.run(o, progress: { _ in }) }
        task.cancel()
        do { _ = try await task.value; XCTFail("expected cancellation") } catch is CancellationError {}
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["in.sdf"])
    }

    func testOutputNames() {
        XCTAssertEqual(ToolsViewModel.duplicatesOutputPath(for: URL(fileURLWithPath: "/d/lib.sdf"), delete: false), "/d/lib_duplicates.sdf")
        XCTAssertEqual(ToolsViewModel.duplicatesOutputPath(for: URL(fileURLWithPath: "/d/lib.smi"), delete: true), "/d/lib_unique.smi")
    }
}
