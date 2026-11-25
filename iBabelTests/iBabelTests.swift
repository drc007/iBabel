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
