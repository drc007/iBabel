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

    func testSavedHitsPathGetsTheFormatsExtension() {
        // A path with no extension takes the one for what is written.
        XCTAssertEqual(SearchOptions.adding(extension: "sdf", to: "/d/hits"), "/d/hits.sdf")
        XCTAssertEqual(SearchOptions.adding(extension: "smi", to: "  /d/hits  "), "/d/hits.smi")
        XCTAssertEqual(SearchOptions.adding(extension: "sdf", to: "/d/hits."), "/d/hits.sdf")
        XCTAssertEqual(SearchOptions.adding(extension: "sdf", to: "/my.data/hits"), "/my.data/hits.sdf")
        // One that already has an extension, and an empty path or extension, are left alone.
        XCTAssertEqual(SearchOptions.adding(extension: "sdf", to: "/d/hits.smi"), "/d/hits.smi")
        XCTAssertEqual(SearchOptions.adding(extension: "sdf", to: "/d/hits.v2"), "/d/hits.v2")
        XCTAssertEqual(SearchOptions.adding(extension: "", to: "/d/hits"), "/d/hits")
        XCTAssertEqual(SearchOptions.adding(extension: "sdf", to: "   "), "")
    }

    func testSavedExtensionFollowsTheFormat() {
        // The chosen output format wins; names only is always text.
        XCTAssertEqual(SearchOptions.savedExtension(format: "mol2", namesOnly: false, databaseExtension: "sdf"), "mol2")
        XCTAssertEqual(SearchOptions.savedExtension(format: "mol2", namesOnly: true, databaseExtension: "sdf"), "txt")
        // Autodetect writes the database's own format; an index writes SMILES.
        XCTAssertEqual(SearchOptions.savedExtension(format: "", namesOnly: false, databaseExtension: "SDF"), "sdf")
        XCTAssertEqual(SearchOptions.savedExtension(format: "", namesOnly: false, databaseExtension: "fs"), "smi")
        XCTAssertEqual(SearchOptions.savedExtension(format: "", namesOnly: false, databaseExtension: ""), "smi")
    }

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

final class SDFieldTests: XCTestCase {

    private func index(_ text: String, _ encoding: String.Encoding = .utf8) async throws -> RecordIndex {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fields-\(UUID().uuidString).sdf")
        try text.write(to: url, atomically: true, encoding: encoding)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let index = RecordIndex(url: url)
        _ = try await index.load(firstID: 0)
        return index
    }

    private func record(_ name: String, _ fields: String) -> String {
        "\(name)\n  x\n\n  0  0  0  0  0  0  0  0  0  0999 V2000\nM  END\n\(fields)$$$$\n"
    }

    func testSummariesAndValues() async throws {
        // A title that looks like a header, numbered headers, a multi-line value, a value
        // starting with ">", a blank value, a repeated field and a field with no blank line.
        let i = try await index(
            record("> <title>", ">  <logP>  (1)\n1.5\n\n> <Note>\nline one\nline two\n\n")
            + record("b", "> <Note>\n\n> <IC50>\n> 10000\n\n")
            + record("c", "> <logP>\n-2\n> <IC50>\n7\n\n> <IC50>\n8\n\n"))
        let s = try await i.fieldSummaries()
        XCTAssertEqual(s, [SDFieldSummary(name: "logP", filled: 2, example: "1.5"),
                           SDFieldSummary(name: "Note", filled: 1, example: "line one\nline two"),
                           SDFieldSummary(name: "IC50", filled: 2, example: "> 10000")])
        let v = try await i.fieldValues(["IC50", "logP", "absent"])
        XCTAssertEqual(v, ["IC50": ["", "> 10000", "7"], "logP": ["1.5", "", "-2"], "absent": ["", "", ""]])
    }

    func testWindowsLineEndsAndLatin1() async throws {
        let text = record("a", "> <Unit>\n5 \u{B5}M\nx\n\n").replacingOccurrences(of: "\n", with: "\r\n")
        let v = try await index(text, .isoLatin1).fieldValues(["Unit"])
        XCTAssertEqual(v, ["Unit": ["5 \u{B5}M\nx"]])
    }

    func testManyRecordsStayInOrder() async throws {
        let n = 5003
        let i = try await index((0..<n).map { record("m\($0)", $0 % 3 == 0 ? "" : "> <N>\n\($0)\n\n") }.joined())
        let v = try await i.fieldValues(["N"])
        XCTAssertEqual(v["N"], (0..<n).map { $0 % 3 == 0 ? "" : "\($0)" })
        let s = try await i.fieldSummaries()
        XCTAssertEqual(s, [SDFieldSummary(name: "N", filled: 3335, example: "1")])
    }

    func testRename() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rename-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let input = dir.appendingPathComponent("my.set.sdf")
        // Look-alikes that must not change: the title, a value equal to a name, a name inside another.
        let text = record("> <A>", ">  <A>  (1)\r\nA\r\n\r\n> <AB>\n> 5\n\n")
            + record("2", "> <B>\n1\n\n> <A>\n2\n\n") + "\n\n"
        try text.write(to: input, atomically: true, encoding: .utf8)
        let output = SDFieldRename.outputURL(for: input)
        XCTAssertEqual(output.lastPathComponent, "my.set_updated.sdf")
        try "old".write(to: output, atomically: true, encoding: .utf8)       // is replaced
        let names = try await SDFieldRename.fields(of: input).map(\.name)
        XCTAssertEqual(names, ["A", "AB", "B"])
        // A and B swap names in one pass.
        let r = try await SDFieldRename.run(input, output: output, names: ["A": "B", "B": "A"])
        XCTAssertEqual(r, SDFieldRename.Outcome(records: 2, headers: 3))
        XCTAssertEqual(try String(contentsOf: output, encoding: .utf8),
                       record("> <A>", ">  <B>  (1)\r\nA\r\n\r\n> <AB>\n> 5\n\n")
                       + record("2", "> <A>\n1\n\n> <B>\n2\n\n") + "\n\n")
        XCTAssertEqual(try String(contentsOf: input, encoding: .utf8), text)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 2)
    }

    func testRenameProblems() {
        XCTAssertNil(SDFieldRename.problem([("A", "B"), ("B", "A"), ("x>y", "x>y")]))
        XCTAssertNotNil(SDFieldRename.problem([("A", "B"), ("B", "B")]))
        XCTAssertNotNil(SDFieldRename.problem([("A", "")]))
        XCTAssertNotNil(SDFieldRename.problem([("A", "a<b")]))
    }

    func testSortOrder() {
        let v = ["10", "", "9", "abc", "-1", "9", "Abd"]
        XCTAssertEqual(FieldSort.order(v, ascending: true), [4, 2, 5, 0, 3, 6, 1])
        XCTAssertEqual(FieldSort.order(v, ascending: false), [0, 2, 5, 4, 6, 3, 1])
        // One unit throughout sorts by number; mixed units don't.
        XCTAssertEqual(FieldSort.order(["1.05e+02 g/l", "4.53e-02 g/l", "", "1.2 g/l"], ascending: true), [1, 3, 0, 2])
        XCTAssertEqual(FieldSort.order(["10 nM", "2 uM", "9 nM"], ascending: true), [1, 2, 0])
    }

    func testColumnOrder() {
        let start = RecordColumn.order(RecordColumn.builtIn, showing: ["A", "B"])
        XCTAssertEqual(start.map(\.title), ["✎", "#", "Name", "A", "B", "SMILES", "File"])
        // Moved columns stay put, dropped ones go, new ones follow the last data column.
        let moved: [RecordColumn] = [.field("B"), .edited, .number, .field("A"), .name, .smiles, .file]
        XCTAssertEqual(RecordColumn.order(moved, showing: ["B", "C"]),
                       [.field("B"), .field("C"), .edited, .number, .name, .smiles, .file])
        XCTAssertEqual(RecordColumn.order(moved, showing: []), RecordColumn.builtIn)
        for c in [RecordColumn.name, .field("Name")] { XCTAssertEqual(RecordColumn(key: c.key), c) }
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

/// Messages and results belong to the page they came from.
@MainActor
final class PageStatusTests: XCTestCase {
    private func wait(_ m: TaskViewModel) async throws {
        for _ in 0 ..< 500 where m.isRunning { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertFalse(m.isRunning)
    }

    func testToolsPages() async throws {
        let m = ToolsViewModel()
        m.selected = .fileUtilities
        m.listTags()
        XCTAssertEqual(m.status(for: .fileUtilities), "Choose an input file.")
        m.perform("Renaming") { m.textOutput = "renamed"; m.status = "Saved x_updated.sdf" }
        try await wait(m)
        XCTAssertEqual(m.status(for: .fileUtilities), "Saved x_updated.sdf")
        m.selected = .duplicates
        XCTAssertEqual(m.status(for: .duplicates), "")
        XCTAssertEqual(m.textOutput, "")

        // A job still running when the page is left finishes, and shows only on its own page.
        m.perform("Checking") { try await Task.sleep(nanoseconds: 200_000_000); m.textOutput = "result"; m.status = "3 duplicates marked" }
        m.selected = .randomSelection
        XCTAssertEqual(m.status(for: .randomSelection), "Duplicate check is running…")
        try await wait(m)
        XCTAssertEqual(m.status(for: .randomSelection), "")
        XCTAssertFalse(m.owns(.randomSelection))
        m.selected = .duplicates
        XCTAssertEqual(m.status(for: .duplicates), "3 duplicates marked")
        XCTAssertEqual(m.textOutput, "result")
    }

    func testSeekerPages() async throws {
        let m = SeekerViewModel()
        m.status = "Found CID 5291"
        m.info = [InfoRow(label: "CID", value: "5291")]
        m.service = .pdb
        XCTAssertEqual(m.status, "")
        XCTAssertTrue(m.info.isEmpty)
        // A search left behind reports nothing on the new page, even when it ends later.
        m.perform("Searching") { try await Task.sleep(nanoseconds: 100_000_000) }
        m.service = .chembl
        XCTAssertFalse(m.isRunning)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(m.status, "")
        XCTAssertEqual(m.log, "")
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
        XCTAssertEqual(full.summary.noKeyWarning, "1 of 6 records could not be checked; 1 duplicate among the rest")
        XCTAssertEqual(DuplicateCheck.Summary(records: 2, noKey: 2).noKeyWarning, "No records could be checked for duplicates")
        XCTAssertNil(DuplicateCheck.Summary(records: 2).noKeyWarning)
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

final class SaltStripperTests: XCTestCase {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ibabel-strip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private var obabel: URL { get throws {
        guard let url = OpenBabel.obabelURL else { throw XCTSkip("obabel not installed") }
        return url
    } }

    private func defaultLists() throws -> (URL, URL) {
        let salts = try XCTUnwrap(SaltStripper.defaultListURL(.salts), "salts.smi missing from the app bundle")
        let solvents = try XCTUnwrap(SaltStripper.defaultListURL(.solvents), "solvents.smi missing from the app bundle")
        return (salts, solvents)
    }

    /// Canonical SMILES of each line's structure, for comparing outputs.
    private func canonical(_ smiles: [String]) async throws -> [String] {
        let input = smiles.enumerated().map { "\($1) \($0)\n" }.joined()
        let r = try await ProcessRunner.run(try obabel, ["-ismi", "-", "-ocan"], stdin: Data(input.utf8))
        return r.output.split(separator: "\n").map { String($0.split(whereSeparator: { $0 == "\t" || $0 == " " }).first ?? "") }
    }

    func testParseList() {
        let text = "# comment\n\nAcetate\tCC(=O)O\nTwo words name\t[Na+].[Cl-]\nWater O\n  # indented comment\nCCO\n"
        XCTAssertEqual(SaltStripper.parseList(text), [
            .init(name: "Acetate", smiles: "CC(=O)O"), .init(name: "Two words name", smiles: "[Na+].[Cl-]"),
            .init(name: "Water", smiles: "O"), .init(name: "CCO", smiles: "CCO")])
    }

    func testSignatures() {
        XCTAssertEqual(SaltStripper.signature(ofInChI: "InChI=1S/C2H4O2/c1-2(3)4/h1H3,(H,3,4)"), "C2O2")
        XCTAssertEqual(SaltStripper.signature(ofInChI: "InChI=1S/ClH/h1H"), "Cl")
        XCTAssertEqual(SaltStripper.signature(ofInChI: "InChI=1S"), "")
        XCTAssertEqual(SaltStripper.signature(ofInChI: "InChI=1S/C2H3O2.Na/c1-2(3)4;/h1H3,(H,3,4);"), "C2NaO2")
        XCTAssertEqual(SaltStripper.signature(ofInChI: "InChI=1S/2ClH.Ca/h2*1H;"), "CaCl2")
        XCTAssertEqual(SaltStripper.smilesInfo("CC(=O)[O-]").signature, "C2O2")
        XCTAssertEqual(SaltStripper.smilesInfo("CC(=O)[O-]").net, -1)
        XCTAssertEqual(SaltStripper.smilesInfo("[NH4+]").signature, "N")
        XCTAssertEqual(SaltStripper.smilesInfo("Clc1ccc(Br)cc1").signature, "BrC6Cl")
        XCTAssertEqual(SaltStripper.smilesInfo("[2H]O[2H]").signature, "O")
        XCTAssertEqual(SaltStripper.smilesInfo("[H+]").signature, "")
        let nitro = SaltStripper.smilesInfo("O=[N+]([O-])c1ccccc1")
        XCTAssertEqual(nitro.net, 0)
        XCTAssertEqual(nitro.absolute, 2)
        XCTAssertEqual(SaltStripper.smilesInfo("[S-2]").net, -2)
        XCTAssertEqual(SaltStripper.smilesInfo("[Mg++]").net, 2)
    }

    func testListKeysIgnoreChargeAndStereo() async throws {
        let (salts, solvents) = try defaultLists()
        let lists = try await SaltStripper.loadLists(salts: salts, solvents: solvents, obabel: try obabel)
        XCTAssertGreaterThanOrEqual(lists.saltEntries, 166)
        XCTAssertEqual(lists.solventEntries, 9)
        XCTAssertEqual(lists.unreadable, [])
        let probes = ["[Cl-]", "Cl", "CC(=O)[O-]", "[Na+]", "[NH4+]", "[O-][N+](=O)[O-]", "O[N+](=O)[O-]", "[H+]",
                      "OC(=O)/C=C/C(=O)O", "OC(=O)/C=C\\C(=O)O", "[O-]S(=O)(=O)[O-]", "FB(F)F", "F[B-](F)(F)F", "CCO", "[OH2]",
                      "CCCCO"]
        let items = probes.enumerated().map { (slot: $0, text: "\($1) \($0)\n") }
        let keys = try await SaltStripper.runBySlot(items, args: ["-ismi", "-", "-e"] + SaltStripper.keyArguments,
                                                    obabel: try obabel, parse: SaltStripper.parseKeyLines)
        let salt = probes.indices.map { keys[$0].flatMap { lists.salts[$0] } ?? "-" }
        XCTAssertEqual(salt, ["Chloride", "Chloride", "Acetate", "Sodium", "Ammonium", "Nitrate", "Nitrate", "Proton",
                              "Maleate and Fumarate", "Maleate and Fumarate", "Sulfate", "-", "Tetrafluoroboranuide", "-", "Water",
                              "-"])
        let solvent = probes.indices.map { keys[$0].flatMap { lists.solvents[$0] } ?? "-" }
        XCTAssertEqual(solvent[13], "ETHANOL")
        XCTAssertEqual(solvent[14], "WATER")
        XCTAssertEqual(solvent[15], "-")
    }

    func testUnreadableListEntryIsReported() async throws {
        let dir = try tempDir()
        let list = dir.appendingPathComponent("salts.smi")
        try "Chloride\tCl\nBroken\tC1CC(\nSodium\t[Na+]\n".write(to: list, atomically: true, encoding: .utf8)
        let lists = try await SaltStripper.loadLists(salts: list, solvents: nil, obabel: try obabel)
        XCTAssertEqual(Set(lists.salts.values), ["Chloride", "Sodium"])
        XCTAssertEqual(lists.unreadable, ["Broken  C1CC("])
    }

    func testMolfileFragmentsAndRemoval() throws {
        let record = """
        sodium acetate
          test

          4  3  0  0  0  0  0  0  0  0999 V2000
            0.0000    0.0000    0.0000 Na  0  0  0  0  0  0  0  0  0  0  0  0
            1.0000    0.0000    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
            2.0000    0.0000    0.0000 O   0  0  0  0  0  0  0  0  0  0  0  0
            1.0000    1.0000    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
          2  3  1  0  0  0  0
          2  4  1  0  0  0  0
          3  2  1  0  0  0  0
        M  CHG  2   1   1   3  -1
        M  ISO  1   4  13
        A    4
        methyl
        V    1 sodium
        M  STY  1   1 SUP
        M  END
        > <ID>
        X1

        $$$$

        """
        let mol = try XCTUnwrap(SaltStripper.Molfile(record))
        XCTAssertEqual(mol.fragmentCount, 2)
        XCTAssertEqual(mol.fragment, [0, 1, 1, 1])
        XCTAssertEqual(mol.charges, [1, 0, -1, 0])
        XCTAssertEqual(mol.signature(ofFragment: 0), "Na")
        XCTAssertEqual(mol.signature(ofFragment: 1), "C2O")
        var dropped = false
        let parent = mol.text(keeping: [false, true, true, true], dropped: &dropped)
        XCTAssertTrue(dropped)   // the M  STY line can't be renumbered
        let lines = parent.components(separatedBy: "\n")
        XCTAssertEqual(lines[3], "  3  3  0  0  0  0  0  0  0  0999 V2000")
        XCTAssertTrue(lines[4].hasSuffix("C   0  0  0  0  0  0  0  0  0  0  0  0"))
        XCTAssertEqual(lines[7], "  1  2  1  0  0  0  0")
        XCTAssertEqual(lines[9], "  2  1  1  0  0  0  0")
        XCTAssertEqual(lines[10], "M  CHG  1   2  -1")
        XCTAssertEqual(lines[11], "M  ISO  1   3  13")
        XCTAssertEqual(lines[12], "A    3")
        XCTAssertEqual(lines[13], "methyl")
        XCTAssertEqual(lines[14], "M  END")
        XCTAssertTrue(parent.hasSuffix("> <ID>\nX1\n\n$$$$\n"))
        let reparsed = try XCTUnwrap(SaltStripper.Molfile(parent))
        XCTAssertEqual(reparsed.fragmentCount, 1)
        XCTAssertEqual(reparsed.charges, [0, -1, 0])

        XCTAssertNil(SaltStripper.Molfile("x\n\n\n  0  0  0     0  0            999 V3000\nM  END\n$$$$\n"))
    }

    /// The cases from the ChEMBL rules, as SD (2D) and SMILES.
    let cases: [(smiles: String, expected: String, status: String)] = [
        ("CN1CCC[C@H]1c1cccnc1.Cl", "CN1CCC[C@H]1c1cccnc1", "stripped"),
        ("CC(=O)[O-].[Na+]", "CC(=O)[O-].[Na+]", "all salts, kept"),
        ("O=C(Nc1ccccc1)c1ccccc1.O.CCO", "O=C(Nc1ccccc1)c1ccccc1", "stripped"),
        ("CC(=O)O.O", "CC(=O)O", "stripped"),
        ("O=C(OCc1ccccc1)c1ccccc1", "O=C(OCc1ccccc1)c1ccccc1", "unchanged"),
        ("CC(C)Cc1ccc(cc1)C(C)C(=O)[O-].[Na+]", "CC(C)Cc1ccc(cc1)C(C)C(=O)O", "stripped, neutralised"),
        ("C[N+](C)(C)CC(=O)[O-]", "C[N+](C)(C)CC(=O)[O-]", "unchanged"),
        ("O=[N+]([O-])c1ccccc1", "O=[N+]([O-])c1ccccc1", "unchanged"),
        ("Nc1nc2ccccc2[nH]1.Cl.Cl", "Nc1nc2ccccc2[nH]1", "stripped"),
        ("[O-][N+](=O)[O-].C[NH+]1CCCC1c1cccnc1", "CN1CCCC1c1cccnc1", "stripped, neutralised"),
        ("C[N+](C)(C)c1ccccc1.[I-]", "C[N+](C)(C)c1ccccc1", "stripped"),
        ("CS(C)=O.Oc1ccccc1", "Oc1ccccc1", "stripped"),
        ("[NH3+]CC(=O)[O-]", "NCC(=O)O", "neutralised"),
    ]

    private func check(output: [String], statuses: [String]) async throws {
        XCTAssertEqual(statuses, cases.map(\.status))
        let got = try await canonical(output)
        let want = try await canonical(cases.map(\.expected))
        for (i, c) in cases.enumerated() { XCTAssertEqual(got[i], want[i], c.smiles) }
    }

    func testSDFParents() async throws {
        let dir = try tempDir()
        let smi = dir.appendingPathComponent("in.smi"), sdf = dir.appendingPathComponent("in.sdf")
        try cases.enumerated().map { "\($1.smiles) m\($0)" }.joined(separator: "\n").write(to: smi, atomically: true, encoding: .utf8)
        _ = try await ProcessRunner.run(try obabel, [smi.path, "-O", sdf.path, "--gen2D"])
        let (salts, solvents) = try defaultLists()
        let o = SaltStripper.Options(input: sdf, output: dir.appendingPathComponent("out.sdf"), sdf: true,
                                     saltList: salts, solventList: solvents, obabel: try obabel, workers: 2)
        let outcome = try await SaltStripper.run(o, progress: { _ in })
        XCTAssertEqual(outcome.summary.records, cases.count)
        XCTAssertEqual(outcome.summary.written, cases.count)
        XCTAssertEqual(outcome.summary.neutraliseKept, 1)       // the betaine
        XCTAssertEqual(outcome.summary.removed["Chloride"], 3)
        let text = try String(contentsOf: o.output, encoding: .utf8)
        let records = text.components(separatedBy: "$$$$\n").dropLast()
        XCTAssertEqual(records.map(RandomSelection.sdTitle), cases.indices.map { "m\($0)" })
        XCTAssertEqual(RandomSelection.sdValue(records[2], field: "removed"), "Water; ETHANOL")
        XCTAssertEqual(RandomSelection.sdValue(records[8], field: "removed"), "Chloride ×2")
        let back = try await ProcessRunner.run(try obabel, ["-isdf", o.output.path, "-osmi"])
        let smiles = back.output.split(separator: "\n").map { String($0.split(separator: "\t").first ?? "") }
        try await check(output: smiles, statuses: records.map { RandomSelection.sdValue($0, field: "parent_status") ?? "" })

        // Running again on the output replaces the fields rather than adding more.
        let again = SaltStripper.Options(input: o.output, output: dir.appendingPathComponent("again.sdf"), sdf: true,
                                         saltList: salts, solventList: solvents,
                                         existingFields: ["removed", "parent_status"], obabel: try obabel, workers: 2)
        _ = try await SaltStripper.run(again, progress: { _ in })
        let a = try String(contentsOf: again.output, encoding: .utf8)
        XCTAssertEqual(a.components(separatedBy: "<parent_status>").count - 1, cases.count)
    }

    func testSmilesParentsAndStructureOnly() async throws {
        let dir = try tempDir()
        let smi = dir.appendingPathComponent("in.smi")
        try cases.enumerated().map { "\($1.smiles) m \($0)" }.joined(separator: "\n").write(to: smi, atomically: true, encoding: .utf8)
        let (salts, solvents) = try defaultLists()
        var o = SaltStripper.Options(input: smi, output: dir.appendingPathComponent("out.smi"), sdf: false,
                                     saltList: salts, solventList: solvents, obabel: try obabel, workers: 2)
        _ = try await SaltStripper.run(o, progress: { _ in })
        let lines = try String(contentsOf: o.output, encoding: .utf8).split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, cases.count)
        XCTAssertEqual(lines[0], "CN1CCC[C@H]1c1cccnc1 m 0 removed=Chloride parent_status=stripped")
        let statuses = lines.map { line in
            String(line.components(separatedBy: "parent_status=").last ?? "").replacingOccurrences(of: ",", with: ", ").replacingOccurrences(of: "_", with: " ")
        }
        try await check(output: lines.map { String($0.prefix { $0 != " " }) }, statuses: statuses)

        o.addFields = false
        o.output = dir.appendingPathComponent("plain.smi")
        _ = try await SaltStripper.run(o, progress: { _ in })
        let plain = try String(contentsOf: o.output, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(plain[0], "CN1CCC[C@H]1c1cccnc1 m 0")
        XCTAssertFalse(plain.joined().contains("parent_status"))
    }

    func testOptionsOff() async throws {
        let dir = try tempDir()
        let smi = dir.appendingPathComponent("in.smi")
        try "CCCC[NH3+].[Cl-] a\nCCO.c1ccccc1O b\n".write(to: smi, atomically: true, encoding: .utf8)
        let (salts, solvents) = try defaultLists()
        // Neutralise only: nothing is removed, but the lone chloride is neutralised too.
        let o = SaltStripper.Options(input: smi, output: dir.appendingPathComponent("n.smi"), sdf: false,
                                     stripSalts: false, stripSolvents: false, addFields: false,
                                     saltList: salts, solventList: solvents, obabel: try obabel, workers: 1)
        let r = try await SaltStripper.run(o, progress: { _ in })
        XCTAssertEqual(r.summary.stripped, 0)
        let lines = try String(contentsOf: o.output, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(lines[1], "CCO.c1ccccc1O b")
        // Salts only: ethanol is a solvent, so it stays.
        let s = SaltStripper.Options(input: smi, output: dir.appendingPathComponent("s.smi"), sdf: false,
                                     stripSolvents: false, neutralise: false, addFields: false,
                                     saltList: salts, solventList: solvents, obabel: try obabel, workers: 1)
        _ = try await SaltStripper.run(s, progress: { _ in })
        let sl = try String(contentsOf: s.output, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(sl, ["CCCC[NH3+] a", "CCO.c1ccccc1O b"])
    }

    private func hydrogenCount(_ record: Substring) throws -> Int {
        let mol = try XCTUnwrap(SaltStripper.Molfile(String(record)))
        return mol.symbols.filter { $0 == "H" }.count
    }

    func testExplicitHydrogens() async throws {
        let dir = try tempDir()
        let (salts, solvents) = try defaultLists()
        // 3D with every hydrogen drawn: neutralising keeps them all (butylamine 11 H, ibuprofen 18 H).
        let smi = dir.appendingPathComponent("h.smi"), h3d = dir.appendingPathComponent("h.sdf")
        try "CCCC[NH3+].[Cl-] bu\nCC(C)Cc1ccc(cc1)C(C)C(=O)[O-].[Na+] ibu\n".write(to: smi, atomically: true, encoding: .utf8)
        _ = try await ProcessRunner.run(try obabel, [smi.path, "-O", h3d.path, "--gen3D", "-h"])
        var o = SaltStripper.Options(input: h3d, output: dir.appendingPathComponent("h_out.sdf"), sdf: true,
                                     saltList: salts, solventList: solvents, obabel: try obabel, workers: 1)
        let r = try await SaltStripper.run(o, progress: { _ in })
        XCTAssertEqual(r.summary.neutralised, 2)
        let out = try String(contentsOf: o.output, encoding: .utf8).components(separatedBy: "$$$$\n").dropLast()
        XCTAssertEqual(try out.map { try hydrogenCount(Substring($0)) }, [11, 18])

        // 2D ChEMBL record drawing two stereo H, with a sodium carboxylate and a charged sulfoxide:
        // the carboxylate is neutralised, the sulfoxide stays charged, no hydrogens are added and
        // all five stereocentres survive. A nitro group alone is never sent to be neutralised.
        let chembl = """
        CHEMBL5269217
             RDKit          2D

         26 26  0  0  0  0  0  0  0  0999 V2000
            4.0551   -0.9058    0.0000 Na  0  0  0  0  0 15  0  0  0  0  0  0
           -0.4828    2.5124    0.0000 O   0  0  0  0  0  0  0  0  0  0  0  0
           -0.4828    1.6874    0.0000 S   0  0  0  0  0  0  0  0  0  0  0  0
           -1.1972    1.2749    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
           -1.9117    1.6874    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
           -2.6262    1.2749    0.0000 N   0  0  0  0  0  0  0  0  0  0  0  0
           -3.3407    1.6874    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
           -4.0551    1.2749    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
           -3.3407    2.5124    0.0000 O   0  0  0  0  0  0  0  0  0  0  0  0
            0.2317    1.2749    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
            0.2317    0.4496    0.0000 N   0  0  0  0  0  0  0  0  0  0  0  0
            0.4451   -0.3472    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
           -0.1381   -0.9306    0.0000 O   0  0  0  0  0  0  0  0  0  0  0  0
            1.3818   -0.3472    0.0000 N   0  0  0  0  0  0  0  0  0  0  0  0
            1.7944   -1.0834    0.0000 O   0  0  0  0  0  0  0  0  0  0  0  0
            2.6195   -1.0834    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
            3.0320   -0.3690    0.0000 F   0  0  0  0  0  0  0  0  0  0  0  0
            3.0320   -1.7980    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
            2.6195   -2.5124    0.0000 O   0  0  0  0  0  0  0  0  0  0  0  0
            3.8570   -1.7980    0.0000 O   0  0  0  0  0  0  0  0  0  0  0  0
            1.6610    0.4496    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
            0.9463    0.0369    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
            1.6610    1.2749    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
            0.9463    1.6875    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
            2.3755    0.0370    0.0000 H   0  0  0  0  0  0  0  0  0  0  0  0
            0.2317    2.0999    0.0000 H   0  0  0  0  0  0  0  0  0  0  0  0
          3  2  1  0
          3  4  1  1
          4  5  1  0
          5  6  1  0
          6  7  1  0
          7  8  1  0
          7  9  2  0
         10  3  1  0
         10 11  1  0
         11 12  1  0
         12 13  2  0
         12 14  1  0
         14 15  1  0
         15 16  1  0
         16 17  1  6
         16 18  1  0
         18 19  2  0
         18 20  1  0
         21 14  1  0
         22 21  1  0
         11 22  1  0
         21 23  1  0
         23 24  1  0
         10 24  1  0
         21 25  1  6
         10 26  1  1
        M  CHG  4   1   1   2  -1   3   1  20  -1
        M  END
        > <chembl_id>
        CHEMBL5269217

        $$$$

        """
        let nitroSmi = dir.appendingPathComponent("n.smi"), nitroSdf = dir.appendingPathComponent("n.sdf")
        try "O=[N+]([O-])c1ccccc1.Cl nitro\n".write(to: nitroSmi, atomically: true, encoding: .utf8)
        _ = try await ProcessRunner.run(try obabel, [nitroSmi.path, "-O", nitroSdf.path, "--gen2D"])
        let s2d = dir.appendingPathComponent("s.sdf")
        try (chembl + (try String(contentsOf: nitroSdf, encoding: .utf8))).write(to: s2d, atomically: true, encoding: .utf8)
        o.input = s2d
        o.output = dir.appendingPathComponent("s_out.sdf")
        let r2 = try await SaltStripper.run(o, progress: { _ in })
        XCTAssertEqual(r2.summary.neutralised, 1)
        let out2 = try String(contentsOf: o.output, encoding: .utf8).components(separatedBy: "$$$$\n").dropLast()
        XCTAssertEqual(out2.count, 2)
        XCTAssertEqual(RandomSelection.sdValue(out2[0], field: "removed"), "Sodium")
        XCTAssertEqual(RandomSelection.sdValue(out2[0], field: "parent_status"), "stripped, neutralised")
        XCTAssertLessThanOrEqual(try hydrogenCount(Substring(out2[0])), 2)
        XCTAssertTrue(out2[0].hasPrefix("CHEMBL5269217\n     RDKit          2D\n"))   // header kept
        let back = try await ProcessRunner.run(try obabel, ["-isdf", "-", "-ocan"], stdin: Data(out2[0].appending("$$$$\n").utf8))
        let got = try await canonical([String(back.output.split(separator: "\t").first ?? "")])
        let want = try await canonical(["CC(=O)NCC[S@+]([C@@H]1CC[C@@H]2CN1C(=O)N2O[C@@H](C(=O)O)F)[O-]"])
        XCTAssertEqual(got, want)
        XCTAssertEqual(RandomSelection.sdValue(out2[1], field: "parent_status"), "stripped")
    }

    func testCancelWritesNothing() async throws {
        let dir = try tempDir()
        let smi = dir.appendingPathComponent("in.smi")
        try (0 ..< 50_000).map { "CCO.c1ccccc1 m\($0)" }.joined(separator: "\n").write(to: smi, atomically: true, encoding: .utf8)
        let (salts, solvents) = try defaultLists()
        let o = SaltStripper.Options(input: smi, output: dir.appendingPathComponent("out.smi"), sdf: false,
                                     saltList: salts, solventList: solvents, obabel: try obabel, workers: 2)
        let task = Task { try await SaltStripper.run(o, progress: { _ in }) }
        try await Task.sleep(nanoseconds: 300_000_000)
        task.cancel()
        do { _ = try await task.value; XCTFail("expected cancellation") } catch is CancellationError {}
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["in.smi"])
    }

    func testOutputName() {
        XCTAssertEqual(ToolsViewModel.parentOutputPath(for: URL(fileURLWithPath: "/d/lib.sdf")), "/d/lib_parent.sdf")
        XCTAssertEqual(ToolsViewModel.parentOutputPath(for: URL(fileURLWithPath: "/d/lib.smi")), "/d/lib_parent.smi")
    }
}

final class StandardiserTests: XCTestCase {
    private var obabel: URL { get throws {
        guard let url = OpenBabel.obabelURL else { throw XCTSkip("obabel not installed") }
        return url
    } }

    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ibabel-std-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    /// 2D molfile from SMILES (Open Babel), kekulé.
    private func mol(_ smiles: String) async throws -> Standardiser.Mol {
        let r = try await ProcessRunner.run(try obabel, ["-ismi", "-", "--gen2D", "-osdf"], stdin: Data("\(smiles) t\n".utf8))
        return try XCTUnwrap(Standardiser.Mol(r.output), "no molfile for \(smiles)")
    }

    private func canonical(_ smiles: String) async throws -> String {
        let r = try await ProcessRunner.run(try obabel, ["-ismi", "-", "-ocan"], stdin: Data("\(smiles)\n".utf8))
        return String(r.output.split(whereSeparator: { $0 == "\t" || $0 == " " || $0 == "\n" }).first ?? "")
    }

    private func canonical(_ m: Standardiser.Mol) async throws -> String {
        let r = try await ProcessRunner.run(try obabel, ["-isdf", "-", "-ocan"], stdin: Data(m.text().utf8))
        return String(r.output.split(whereSeparator: { $0 == "\t" || $0 == " " || $0 == "\n" }).first ?? "")
    }

    /// Standardises `input` and compares canonical SMILES with `expected`.
    private func assertStandardises(_ input: String, _ expected: String, rule: String? = nil,
                                    file: StaticString = #filePath, line: UInt = #line) async throws {
        var m = try await mol(input)
        let changes = Standardiser.standardise(&m)
        let got = try await canonical(m)
        let want = try await canonical(expected)
        XCTAssertEqual(got, want, "\(input): changes \(changes)", file: file, line: line)
        if let rule { XCTAssertTrue(changes.contains(rule), "\(input): \(changes) lacks \(rule)", file: file, line: line) }
    }

    func testNormalisationRules() async throws {
        try await assertStandardises("CN(=O)=O", "C[N+](=O)[O-]", rule: "Nitro to N+(O-)=O")
        try await assertStandardises("c1ccccc1N#N", "N#[N+]c1ccccc1", rule: "Diazonium N")
        try await assertStandardises("CN(C)(C)C", "C[N+](C)(C)C", rule: "Quaternary N")
        try await assertStandardises("CO=C", "C[O+]=C", rule: "Trivalent O")
        try await assertStandardises("CS(C)=O", "C[S+](C)[O-]", rule: "Sulfoxide to -S+(O-)")
        try await assertStandardises("CC(O)=N", "CC(N)=O", rule: "Bad amide tautomer1")
        try await assertStandardises("CC(O)=NC", "CNC(C)=O", rule: "Bad amide tautomer2")
        try await assertStandardises("C[N-][N+]#N", "CN=[N+]=[N-]", rule: "Odd azide")
        // Nothing to change.
        try await assertStandardises("CC(=O)Nc1ccc(O)cc1", "CC(=O)Nc1ccc(O)cc1")
        try await assertStandardises("C1CC1C(=O)N", "C1CC1C(=O)N")
        // Ring C=N with OH (a lactim) is not an amide tautomer to fix.
        try await assertStandardises("OC1=NCCC1", "OC1=NCCC1")
    }

    func testUncharge() async throws {
        try await assertStandardises("[NH3+]CCC", "CCCN", rule: "uncharged")
        try await assertStandardises("CC(=O)[O-]", "CC(=O)O", rule: "uncharged")
        try await assertStandardises("CC(=O)[O-].[Na+]", "CC(=O)[O-].[Na+]")
        try await assertStandardises("C[N+](C)(C)CCC[O-]", "C[N+](C)(C)CCC[O-]")
        try await assertStandardises("[O-]C(C[N+](C)(C)C)CC(=O)[O-]", "C[N+](C)(C)CC(O)CC(=O)[O-]")
        try await assertStandardises("C[NH3+].[Cl-]", "CN.Cl")
        try await assertStandardises("[NH3+]CC(=O)[O-]", "NCC(=O)O")
        try await assertStandardises("[O-][N+](=O)[O-]", "O[N+](=O)[O-]")
        try await assertStandardises("c1ccccc1[N+](=O)[O-]", "c1ccccc1[N+](=O)[O-]")
        try await assertStandardises("C[n+]1ccccc1.[I-]", "C[n+]1ccccc1.[I-]")
        try await assertStandardises("CCO[Na]", "CC[O-].[Na+]", rule: "alkali metal bonds broken")
    }

    func testTartrateAndStereoHydrogens() async throws {
        try await assertStandardises("O=C(O)[C@H](O)[C@@H](O)C(=O)O", "O=C(O)C(O)C(O)C(=O)O", rule: "tartrate stereo flattened")
        // Part of a larger molecule: kept.
        try await assertStandardises("O=C(OC)[C@H](O)[C@@H](O)C(=O)O", "O=C(OC)[C@H](O)[C@@H](O)C(=O)O")
        // Explicit hydrogens go, stereochemistry stays.
        var m = try await mol("[H]OC([H])([H])[C@@H](N)C")
        XCTAssertTrue(m.atoms.contains { $0.symbol == "H" })
        _ = Standardiser.standardise(&m)
        let got = try await canonical(m)
        let want = try await canonical("OC[C@@H](N)C")
        XCTAssertEqual(got, want)
    }

    func testStraightenTripleBond() throws {
        // C1–C2≡C3–C4 with C4 bent 60° off the line.
        let mb = """
        bent
          test

          4  3  0  0  0  0  0  0  0  0999 V2000
            0.0000    0.0000    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
            1.5000    0.0000    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
            2.7000    0.0000    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
            3.4500    1.2990    0.0000 C   0  0  0  0  0  0  0  0  0  0  0  0
          1  2  1  0  0  0  0
          2  3  3  0  0  0  0
          3  4  1  0  0  0  0
        M  END
        $$$$

        """
        var m = try XCTUnwrap(Standardiser.Mol(mb))
        XCTAssertTrue(Standardiser.straighten(&m))
        XCTAssertEqual(m.atoms[3].x, 4.2, accuracy: 0.001)
        XCTAssertEqual(m.atoms[3].y, 0, accuracy: 0.001)
        var again = try XCTUnwrap(Standardiser.Mol(m.text()))
        XCTAssertFalse(Standardiser.straighten(&again))
    }

    func testChecks() async throws {
        let clean = try await mol("CC(=O)Nc1ccc(O)cc1")
        XCTAssertEqual(Standardiser.check(clean.text(), mol: clean).filter { $0.penalty > 0 }, [])
        // 3D coordinates.
        let r3 = try await ProcessRunner.run(try obabel, ["-ismi", "-", "--gen3d", "-osdf"], stdin: Data("CCO t\n".utf8))
        let m3 = try XCTUnwrap(Standardiser.Mol(r3.output))
        XCTAssertTrue(Standardiser.check(r3.output, mol: m3).contains { $0.penalty == 6 && $0.message.contains("3D") })
        // Polymer brackets.
        let poly = clean.text().replacingOccurrences(of: "M  END", with: "M  STY  1   1 SRU\nM  END")
        XCTAssertTrue(Standardiser.check(poly, mol: Standardiser.Mol(poly)).contains { $0.message == "polymer information in mol file" })
        // V3000 and unreadable.
        XCTAssertEqual(Standardiser.check("x\n\n\n  0  0  0     0  0            999 V3000\nM  END\n", mol: nil).map(\.penalty), [6])
        XCTAssertEqual(Standardiser.check("junk\n", mol: nil).map(\.penalty), [7])
        // Radicals: methyl is not allowed, nitric oxide is.
        let ethane = try await mol("CC")
        let ethyl = ethane.text().replacingOccurrences(of: "M  END", with: "M  RAD  1   2   2\nM  END")
        XCTAssertTrue(Standardiser.check(ethyl, mol: Standardiser.Mol(ethyl)).contains { $0.message.contains("radical") })
        let no = try await mol("N=O")
        let nitricOxide = no.text().replacingOccurrences(of: "M  END", with: "M  RAD  1   1   2\nM  END")
        XCTAssertEqual(Standardiser.Mol(nitricOxide)?.atoms[0].radical, 2)
        XCTAssertFalse(Standardiser.check(nitricOxide, mol: Standardiser.Mol(nitricOxide)).contains { $0.message.contains("radical") })
        // Overlapping atoms: all at the origin.
        let zero = try await mol("CCO")
        var z = zero
        for i in z.atoms.indices { z.move(i, x: 0, y: 0) }
        XCTAssertTrue(Standardiser.check(z.text(), mol: Standardiser.Mol(z.text())).contains { $0.message == "all atoms have zero coordinates" })
        // MolVS information.
        let salt = try await mol("CC(=O)[O-].[Na+].[2H]C")
        let info = Standardiser.check(salt.text(), mol: salt).filter { $0.penalty == 0 }.map(\.message)
        XCTAssertTrue(info.contains("Molecule contains isotope 2H"), "\(info)")
        // InChI warnings.
        XCTAssertEqual(Standardiser.inchiIssues(inchi: "InChI=1S/C6H15/c1-6(2,3,4)5/h1-5H3", warnings: ["Accepted unusual valence(s): C(5)"], mol: nil),
                       [Standardiser.Issue(penalty: 6, message: "InChI: Accepted unusual valence(s)")])
        XCTAssertEqual(Standardiser.inchiIssues(inchi: nil, warnings: [], mol: nil).first?.penalty, 7)
        let iron = try await mol("[Fe+2].[Cl-].[Cl-]"), zinc = try await mol("[Zn+2].[Cl-].[Cl-]")
        XCTAssertTrue(Standardiser.excluded(iron))
        XCTAssertFalse(Standardiser.excluded(zinc))
    }

    func testRunWritesOutputAndRejects() async throws {
        let dir = try tempDir()
        let smiles = dir.appendingPathComponent("in.smi")
        try "CN(=O)=O nitro\nC[NH3+].[Cl-] salt\nCC(=O)Nc1ccc(O)cc1 clean\nO.CCO.OCC(=O)O hydrate\n".write(to: smiles, atomically: true, encoding: .utf8)
        let sdf = dir.appendingPathComponent("in.sdf")
        _ = try await ProcessRunner.run(try obabel, [smiles.path, "-O", sdf.path, "--gen2D"])
        // Add a 3D record, which must be rejected.
        let r3 = try await ProcessRunner.run(try obabel, ["-ismi", "-", "--gen3d", "-osdf"], stdin: Data("CCO three_d\n".utf8))
        try (String(contentsOf: sdf, encoding: .utf8) + r3.output).write(to: sdf, atomically: true, encoding: .utf8)
        let out = dir.appendingPathComponent("in_std.sdf")
        let rejects = Standardiser.rejectsURL(for: out)
        XCTAssertEqual(rejects.lastPathComponent, "in_rejects.sdf")
        let salts = try XCTUnwrap(SaltStripper.defaultListURL(.salts)), solvents = try XCTUnwrap(SaltStripper.defaultListURL(.solvents))
        let o = Standardiser.Options(input: sdf, output: out, rejects: rejects, sdf: true, standardise: true, parent: true,
                                     saltList: salts, solventList: solvents, obabel: try obabel, workers: 2)
        let outcome = try await Standardiser.run(o) { _ in }
        XCTAssertEqual(outcome.summary.records, 5)
        XCTAssertEqual(outcome.summary.accepted, 4)
        XCTAssertEqual(outcome.summary.rejected, 1)
        let written = try String(contentsOf: out, encoding: .utf8)
        let rejected = try String(contentsOf: rejects, encoding: .utf8)
        XCTAssertTrue(rejected.hasPrefix("three_d"))
        XCTAssertFalse(written.contains("three_d"))
        let r = try await ProcessRunner.run(try obabel, ["-isdf", out.path, "-ocan"])
        let lines = r.output.split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }
        let got = Dictionary(uniqueKeysWithValues: lines.map { ($0[1], $0[0]) })
        let expected = ["nitro": "C[N+](=O)[O-]", "salt": "CN", "clean": "CC(=O)Nc1ccc(O)cc1", "hydrate": "OCC(=O)O"]
        for (k, v) in expected {
            let want = try await canonical(v)
            XCTAssertEqual(got[k], want, k)
        }
        XCTAssertTrue(written.contains("<max_penalty>"))
        XCTAssertTrue(written.contains("Nitro to N+(O-)=O"))
        // Re-running gives the same file.
        let first = try Data(contentsOf: out)
        _ = try await Standardiser.run(o) { _ in }
        XCTAssertEqual(try Data(contentsOf: out), first)
    }

    func testSmilesRun() async throws {
        let dir = try tempDir()
        let smiles = dir.appendingPathComponent("in.smi")
        try "CS(C)=O dmso\nC[NH3+].[Cl-] salt\nnot_a_smiles bad\n".write(to: smiles, atomically: true, encoding: .utf8)
        let out = dir.appendingPathComponent("in_std.smi")
        let o = Standardiser.Options(input: smiles, output: out, rejects: Standardiser.rejectsURL(for: out), sdf: false,
                                     standardise: true, parent: false, addFields: false, obabel: try obabel, workers: 1)
        let outcome = try await Standardiser.run(o) { _ in }
        XCTAssertEqual(outcome.summary.rejected, 1)
        let lines = try String(contentsOf: out, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(lines.count, 2)
        let want = try await canonical("C[S+](C)[O-]")
        XCTAssertEqual(String(lines[0]), want + " dmso")
        XCTAssertTrue(lines[1].hasSuffix(" salt"))
    }
}

extension StandardiserTests {
    func testChEMBLCasesLeftAlone() async throws {
        // Sulfoximine: the sulfoxide rule would need an extra hydrogen on S+, so it is not applied.
        try await assertStandardises("CS(C)(=O)=NC(=O)c1ccccc1", "CS(C)(=O)=NC(=O)c1ccccc1")
        try await assertStandardises("CS(=O)=NC(=O)c1ccccc1", "CS(=O)=NC(=O)c1ccccc1")   // sulfinimide: S has an implicit H
        // More fixed positive charges than anions: the sulfonate stays.
        try await assertStandardises("C[n+]1ccccc1CC[N+](C)(C)CCS(=O)(=O)[O-]", "C[n+]1ccccc1CC[N+](C)(C)CCS(=O)(=O)[O-]")
    }
}

/// Files from other systems: Windows line ends (CRLF) and Latin-1 text must give the same
/// results as the plain file, written with the input's own line ends and encoding.
final class FileVariantTests: XCTestCase {
    private var dir: URL!
    private var obabel: URL!

    override func setUp() async throws {
        guard let url = OpenBabel.obabelURL else { throw XCTSkip("obabel not installed") }
        obabel = url
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ibabel-variants-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { if let dir { try? FileManager.default.removeItem(at: dir) } }

    private struct Variant { let name: String; let crlf: Bool; let latin1: Bool }
    private let variants = [Variant(name: "crlf", crlf: true, latin1: false),
                            Variant(name: "latin1", crlf: false, latin1: true),
                            Variant(name: "crlf-latin1", crlf: true, latin1: true)]

    private func encode(_ text: String, _ v: Variant) throws -> Data {
        let t = v.crlf ? text.replacingOccurrences(of: "\n", with: "\r\n") : text
        return try XCTUnwrap(t.data(using: v.latin1 ? .isoLatin1 : .utf8))
    }

    /// The first record has accents and is repeated later; the repeat itself is plain ASCII.
    private let smiles = [("CC(=O)Oc1ccccc1C(=O)O", "Universit\u{E9} A"), ("CCN.Cl.Cl", "salt"), ("CN(=O)=O", "nitro"),
                          ("OC(=O)c1ccccc1OC(C)=O", "repeat"), ("CC(=O)[O-].[Na+]", "\u{E9}tude"), ("c1ccccc1O", "phenol")]

    private func plainSDF() async throws -> String {
        let input = smiles.map { "\($0.0) \($0.1)\n" }.joined()
        let r = try await ProcessRunner.run(obabel, ["-ismi", "-", "-osdf", "--gen2D"], stdin: Data(input.utf8))
        var parts = String(decoding: r.stdout, as: UTF8.self).components(separatedBy: "$$$$\n").dropLast().map { $0 }
        XCTAssertEqual(parts.count, smiles.count)
        for i in parts.indices {
            parts[i] += "> <MW>\n\(100 + i)\n\n> <IC50 (>10 uM)>\n\(i)\n\n"
            if i != 3 { parts[i] += "> <Note>\nUniversit\u{E9} \u{B5}M\n\n" }
        }
        return parts.map { $0 + "$$$$\n" }.joined()
    }

    /// Runs `tool` on the plain text and on each variant and compares the output files.
    private func compare(_ text: String, ext: String, _ tool: (URL, URL) async throws -> Void,
                         line: UInt = #line) async throws {
        let input = dir.appendingPathComponent("plain.\(ext)"), output = dir.appendingPathComponent("plain-out.\(ext)")
        try Data(text.utf8).write(to: input)
        try await tool(input, output)
        let expected = try String(contentsOf: output, encoding: .utf8)
        XCTAssertFalse(expected.isEmpty, line: line)
        for v in variants {
            let i = dir.appendingPathComponent("\(v.name).\(ext)"), o = dir.appendingPathComponent("\(v.name)-out.\(ext)")
            try encode(text, v).write(to: i)
            try await tool(i, o)
            let got = try Data(contentsOf: o), want = try encode(expected, v)
            XCTAssertTrue(got == want, "\(v.name).\(ext): \(got.count) bytes, expected \(want.count)\n"
                          + (String(data: got, encoding: .isoLatin1) ?? "").suffix(700).debugDescription, line: line)
        }
    }

    private var plainSmiles: String { smiles.map { "\($0.0) \($0.1)\n" }.joined() }

    func testDuplicateCheck() async throws {
        for sdf in [true, false] {
            let text = sdf ? try await plainSDF() : plainSmiles
            try await compare(text, ext: sdf ? "sdf" : "smi") { i, o in
                let r = try await DuplicateCheck.run(.init(input: i, output: o, sdf: sdf, obabel: self.obabel, workers: 2), progress: { _ in })
                XCTAssertEqual(r.summary.duplicates, 1, i.lastPathComponent)
                XCTAssertEqual(r.summary.noKey, 0, i.lastPathComponent)
                XCTAssertEqual(r.duplicates.first?.firstTitle, "Universit\u{E9} A", i.lastPathComponent)
                // Checking the result again, with keys from the field, replaces the old marks.
                guard sdf else { return }
                let again = o.appendingPathExtension("sdf")
                let r2 = try await DuplicateCheck.run(.init(input: o, output: again, sdf: true, keySource: .field("InChIKey"),
                                                            existingFields: ["InChIKey", "duplicate", "duplicate_of"], workers: 2), progress: { _ in })
                XCTAssertEqual(r2.summary.keysFromField, 6, i.lastPathComponent)
                XCTAssertEqual(try Data(contentsOf: again), try Data(contentsOf: o), i.lastPathComponent)
            }
        }
    }

    func testRandomSelection() async throws {
        for sdf in [true, false] {
            let text = sdf ? try await plainSDF() : plainSmiles
            try await compare(text, ext: sdf ? "sdf" : "smi") { i, o in
                let r = try await RandomSelection.run(.init(input: i, output: o, sdf: sdf, count: 4, mwRange: .init(min: 10, max: 900),
                                                            seed: 5, obabel: self.obabel, workers: 2), progress: { _ in })
                XCTAssertEqual(r.selected.count, 4, i.lastPathComponent)
            }
        }
        // Values from a field whose name contains ">".
        try await compare(try await plainSDF(), ext: "sdf") { i, o in
            let r = try await RandomSelection.run(.init(input: i, output: o, sdf: true, count: 9, mwRange: .init(min: 2, max: 4),
                                                        mwSource: .field("IC50 (>10 uM)"), seed: 5, workers: 2), progress: { _ in })
            XCTAssertEqual(r.selected.map(\.index), [2, 3, 4], i.lastPathComponent)
        }
    }

    func testStripSalts() async throws {
        let salts = try XCTUnwrap(SaltStripper.defaultListURL(.salts)), solvents = try XCTUnwrap(SaltStripper.defaultListURL(.solvents))
        for sdf in [true, false] {
            let text = sdf ? try await plainSDF() : plainSmiles
            try await compare(text, ext: sdf ? "sdf" : "smi") { i, o in
                let r = try await SaltStripper.run(.init(input: i, output: o, sdf: sdf, saltList: salts, solventList: solvents,
                                                         obabel: self.obabel, workers: 2), progress: { _ in })
                XCTAssertGreaterThanOrEqual(r.summary.stripped, 1, i.lastPathComponent)
            }
        }
    }

    func testStandardise() async throws {
        let salts = try XCTUnwrap(SaltStripper.defaultListURL(.salts)), solvents = try XCTUnwrap(SaltStripper.defaultListURL(.solvents))
        for sdf in [true, false] {
            let text = sdf ? try await plainSDF() : plainSmiles
            try await compare(text, ext: sdf ? "sdf" : "smi") { i, o in
                let r = try await Standardiser.run(.init(input: i, output: o, rejects: Standardiser.rejectsURL(for: o), sdf: sdf,
                                                         standardise: true, parent: true, saltList: salts, solventList: solvents,
                                                         obabel: self.obabel, workers: 2)) { _ in }
                XCTAssertEqual(r.summary.accepted, 6, i.lastPathComponent)
            }
        }
    }

    func testViewerNamesAndFilter() async throws {
        for sdf in [true, false] {
            let text = sdf ? try await plainSDF() : plainSmiles
            for v in variants {
                let url = dir.appendingPathComponent("view-\(v.name)." + (sdf ? "sdf" : "smi"))
                try encode(text, v).write(to: url)
                let index = RecordIndex(url: url)
                let records = try await index.load(firstID: 0)
                XCTAssertEqual(records.map(\.name), smiles.map(\.1), url.lastPathComponent)
                let hits = try await index.matching(smarts: "c1ccccc1", exclude: false, filter: nil)
                XCTAssertEqual(hits, [1, 4, 6], url.lastPathComponent)
            }
        }
    }

    /// Export copies records byte for byte; an edited one keeps its data fields, line ends and encoding.
    func testViewerExport() async throws {
        for v in variants {
            let url = dir.appendingPathComponent("export-\(v.name).sdf")
            let text = try await plainSDF()
            try encode(text, v).write(to: url)
            let index = RecordIndex(url: url)
            var records = try await index.load(firstID: 0)
            var out = Data()
            for r in records { out.append(try await index.sdData(for: r)) }
            XCTAssertEqual(out, try Data(contentsOf: url), v.name)
            records[0].editedMolfile = "x\n  Ketcher\n\n  0  0  0  0  0  0  0  0  0  0999 V2000\nM  END\n"
            let edited = try await index.sdData(for: records[0])
            XCTAssertEqual(edited, try encode("Universit\u{E9} A\n  Ketcher\n\n  0  0  0  0  0  0  0  0  0  0999 V2000\nM  END\n"
                                              + "> <MW>\n100\n\n> <IC50 (>10 uM)>\n0\n\n> <Note>\nUniversit\u{E9} \u{B5}M\n\n$$$$\n", v), v.name)
        }
    }

    func testRenameKeepsEncoding() async throws {
        try await compare(try await plainSDF(), ext: "sdf") { i, o in
            _ = try await SDFieldRename.run(i, output: o, names: ["MW": "Masse mol\u{E9}culaire", "IC50 (>10 uM)": "IC50 \u{B5}M"])
        }
    }

    func testRecordText() {
        func check(_ bytes: [UInt8], _ text: String, line: UInt = #line) {
            let r = RecordText(Data(bytes))
            XCTAssertEqual(Array(r.text.unicodeScalars), Array(text.unicodeScalars), line: line)
            XCTAssertEqual(Array(r.data(r.text)), bytes, line: line)          // unchanged: same bytes
        }
        check(Array(0...255), String(String.UnicodeScalarView((UInt8(0)...255).map { Unicode.Scalar($0) })))
        check(Array("a\r\nb\nc\r\r\n".utf8), "a\nb\nc\r\n")                 // mixed line ends
        check([], "")
        check([0xEF, 0xBB, 0xBF, 0x41], "\u{FEFF}A")
        // Text Latin-1 can't hold turns the record into UTF-8 rather than losing it.
        XCTAssertEqual(RecordText(Data([0xE9, 0x0D, 0x0A])).data("\u{E9}\n\u{3B1}\n"), Data("\u{E9}\r\n\u{3B1}\r\n".utf8))
        XCTAssertEqual(RecordText(Data("A\n".utf8), latin1File: true).data("A \u{D7}2\n"), Data([0x41, 0x20, 0xD7, 0x32, 0x0A]))
        // UTF-8 text in a file with Latin-1 elsewhere stays UTF-8.
        XCTAssertEqual(RecordText(Data("\u{E9}\n".utf8), latin1File: true).data("\u{E9}\u{D7}\n"), Data("\u{E9}\u{D7}\n".utf8))
    }

    func testListedFieldNames() async throws {
        for v in variants {
            let url = dir.appendingPathComponent("tags-\(v.name).sdf")
            try encode(try await plainSDF().replacingOccurrences(of: "<Note>", with: "<Not\u{E9}>"), v).write(to: url)
            XCTAssertEqual(try FileScanner.sdTags(url), ["IC50 (>10 uM)", "MW", "Not\u{E9}"], v.name)
        }
    }
}

// MARK: - Multi-structure similarity

/// The native fingerprint engine: the .fs layout it reads, the scores it gives (checked against
/// Open Babel's own fastsearch) and the files it writes.
final class MultiSimilarityTests: XCTestCase {
    private var dir: URL!
    private var obabel: URL!

    /// Ten small molecules, some close relatives of the first two.
    private let molecules = [
        ("CC(=O)Oc1ccccc1C(=O)O", "aspirin"), ("CC(=O)Oc1ccccc1C(=O)OC", "aspirin-methyl"),
        ("OC(=O)c1ccccc1O", "salicylic"), ("CN1C=NC2=C1C(=O)N(C)C(=O)N2C", "caffeine"),
        ("CN1C=NC2=C1C(=O)NC(=O)N2C", "theophylline"), ("c1ccccc1", "benzene"),
        ("c1ccccc1C", "toluene"), ("CCO", "ethanol"), ("CCCO", "propanol"),
        ("CC(=O)Oc1ccccc1C(=O)OCC", "aspirin-ethyl"),
    ]
    private var smilesText: String { molecules.map { "\($0.0) \($0.1)\n" }.joined() }

    override func setUp() async throws {
        guard let url = OpenBabel.obabelURL else { throw XCTSkip("obabel not installed") }
        obabel = url
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ibabel-multi-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { if let dir { try? FileManager.default.removeItem(at: dir) } }

    private func file(_ name: String, _ text: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    @discardableResult
    private func index(_ input: URL, fingerprint: String = "ECFP2") async throws -> URL {
        let idx = dir.appendingPathComponent(input.deletingPathExtension().lastPathComponent + ".\(fingerprint).fs")
        try? FileManager.default.removeItem(at: idx)
        let r = try await ProcessRunner.run(obabel, [input.path, "-ofs", "-O", idx.path, "-xf" + fingerprint])
        XCTAssertTrue(FileManager.default.fileExists(atPath: idx.path),
                      "no index: " + String(decoding: r.stderr, as: UTF8.self))
        return idx
    }

    private func sdf(from smiles: String) async throws -> String {
        let r = try await ProcessRunner.run(obabel, ["-ismi", "-", "-osdf", "--gen2D"], stdin: Data(smiles.utf8))
        return String(decoding: r.stdout, as: UTF8.self)
    }

    // MARK: The index

    func testIndexLayout() async throws {
        let input = try file("db.smi", smilesText)
        let idx = try await index(input)
        let fs = try FingerprintIndex(url: idx)
        XCTAssertEqual(fs.entries, molecules.count)
        XCTAssertEqual(fs.words, 128)                       // ECFP2 is 4,096 bits
        XCTAssertEqual(fs.fingerprintID, "ECFP2")
        XCTAssertEqual(fs.dataFileName, "db.smi")
        // The offsets are the start of each line of the SMILES file.
        let lines = smilesText.split(separator: "\n", omittingEmptySubsequences: false)
        var expected: [Int] = []
        var at = 0
        for line in lines.dropLast() { expected.append(at); at += line.utf8.count + 1 }
        XCTAssertEqual(fs.offsets, expected)
        XCTAssertEqual(fs.popcounts().count, fs.entries)
        XCTAssertTrue(fs.popcounts().allSatisfy { $0 > 0 })

        let fp2 = try await index(input, fingerprint: "FP2")
        XCTAssertEqual(try FingerprintIndex(url: fp2).words, 32)
    }

    func testNotAnIndexIsRefused() throws {
        let junk = try file("junk.fs", String(repeating: "not an index\n", count: 60))
        XCTAssertThrowsError(try FingerprintIndex(url: junk))
    }

    /// The words stored in the index are the ones obabel prints with -ofpt, but in the opposite
    /// order — which is why the query fingerprints are taken from an index too, never from this text.
    func testTextFingerprintsMatchTheIndex() async throws {
        let input = try file("db.smi", smilesText)
        let fs = try FingerprintIndex(url: try await index(input))
        let r = try await ProcessRunner.run(obabel, [input.path, "-ofpt", "-xfECFP2", "-xh"])
        var printed: [[UInt32]] = []
        for block in String(decoding: r.stdout, as: UTF8.self).components(separatedBy: ">").dropFirst() {
            // The first line of a block is the name and the number of bits set.
            let words = block.split(separator: "\n").dropFirst().joined(separator: " ")
                .split(whereSeparator: \.isWhitespace)
                .filter { $0.count == 8 && $0.allSatisfy(\.isHexDigit) }
                .compactMap { UInt32($0, radix: 16) }
            if words.count == fs.words { printed.append(words) }
        }
        XCTAssertEqual(printed.count, fs.entries)
        for i in 0 ..< fs.entries {
            XCTAssertEqual(fs.fingerprint(of: i), printed[i].reversed(), "molecule \(i)")
        }
    }

    // MARK: Scores

    /// Every score matches what obabel's own fastsearch gives for the same query.
    func testScoresMatchOpenBabel() async throws {
        let input = try file("db.smi", smilesText)
        let dbIndex = try await index(input)
        let db = try FingerprintIndex(url: dbIndex)
        for (smiles, name) in [molecules[0], molecules[3], molecules[5]] {
            let query = try file("q-\(name).smi", "\(smiles) \(name)\n")
            let queries = try FingerprintIndex(url: try await index(query))
            let hits = try FingerprintIndex.search(queries: queries, database: db, threshold: 0.3)
            let mine = hits.map { "\(self.molecules[Int($0.record)].1) \(String(format: "%.3f", $0.score))" }

            let r = try await ProcessRunner.run(obabel, [dbIndex.path, "-S", query.path, "-at0.3", "-osmi", "-aa"])
            let theirs = String(decoding: r.stdout, as: UTF8.self).split(separator: "\n").map { line -> String in
                let fields = line.split(whereSeparator: \.isWhitespace)
                let score = Double(fields.last.map(String.init) ?? "") ?? 0
                return "\(fields[fields.count - 2]) \(String(format: "%.3f", score))"
            }
            XCTAssertEqual(mine.sorted(), theirs.sorted(), "query \(name)")
            XCTAssertFalse(mine.isEmpty)
        }
    }

    func testThresholdAndCap() async throws {
        let input = try file("db.smi", smilesText)
        let db = try FingerprintIndex(url: try await index(input))
        let queries = try FingerprintIndex(url: try await index(try file("q.smi", smilesText)))

        let all = try FingerprintIndex.search(queries: queries, database: db, threshold: 0.2)
        XCTAssertTrue(all.allSatisfy { $0.score >= 0.2 })
        // Every molecule matches itself exactly.
        for q in 0 ..< molecules.count {
            XCTAssertEqual(all.first { $0.query == Int32(q) && $0.record == Int32(q) }?.score, 1)
        }
        let strict = try FingerprintIndex.search(queries: queries, database: db, threshold: 0.9)
        XCTAssertEqual(strict.count, molecules.count)       // only the exact matches survive

        let capped = try FingerprintIndex.search(queries: queries, database: db, threshold: 0.2, maxPerQuery: 2)
        for q in 0 ..< molecules.count {
            let kept = capped.filter { $0.query == Int32(q) }
            XCTAssertLessThanOrEqual(kept.count, 2)
            let best = all.filter { $0.query == Int32(q) }.map(\.score).sorted(by: >).prefix(2)
            XCTAssertEqual(kept.map(\.score).sorted(by: >), Array(best), "query \(q)")
        }
    }

    /// A score exactly equal to the threshold is a hit.
    func testExactThresholdIsAHit() async throws {
        let input = try file("db.smi", smilesText)
        let db = try FingerprintIndex(url: try await index(input))
        let queries = try FingerprintIndex(url: try await index(try file("q.smi", "\(molecules[0].0) \(molecules[0].1)\n")))
        let all = try FingerprintIndex.search(queries: queries, database: db, threshold: 0.1)
        let middle = try XCTUnwrap(all.map(\.score).filter { $0 < 1 }.max())
        let again = try FingerprintIndex.search(queries: queries, database: db, threshold: Double(middle))
        XCTAssertTrue(again.contains { $0.score == middle }, "the hit scoring exactly \(middle) was dropped")
        XCTAssertEqual(again.count, all.filter { $0.score >= middle }.count)
    }

    func testCancellationStopsTheSearch() async throws {
        let input = try file("db.smi", smilesText)
        let db = try FingerprintIndex(url: try await index(input))
        let queries = try FingerprintIndex(url: try await index(try file("q.smi", smilesText)))
        XCTAssertThrowsError(try FingerprintIndex.search(queries: queries, database: db,
                                                         threshold: 0.2, isCancelled: { true })) { error in
            XCTAssertTrue(error is CancellationError)
        }
    }

    // MARK: Query files

    func testCSVQueriesReadLikeSMILES() async throws {
        // The last row carries a "|r|" extension after the SMILES, as ZINC files often do.
        let csv = try file("queries.csv", "Structure,Name\n" + molecules.prefix(2)
            .map { "\($0.0),\($0.1)\n" }.joined() + "\(molecules[2].0) |r|,\(molecules[2].1)\n")
        XCTAssertTrue(MultiSimilarity.isCommaSeparated(csv))
        let converted = try MultiSimilarity.readableQueryFile(csv)
        XCTAssertEqual(try String(contentsOf: converted, encoding: .utf8),
                       molecules.prefix(3).map { "\($0.0)\t\($0.1)\n" }.joined())
        // A plain SMILES file is used as it is.
        let smi = try file("queries.smi", smilesText)
        XCTAssertEqual(try MultiSimilarity.readableQueryFile(smi), smi)

        // The same file saved on Windows: "\r\n" is one Character in Swift, so splitting on "\n"
        // alone would make the whole file one row.
        let windows = try file("windows.csv", ("Structure,Name\n" + molecules.prefix(2)
            .map { "\($0.0),\($0.1)\n" }.joined()).replacingOccurrences(of: "\n", with: "\r\n"))
        XCTAssertEqual(try String(contentsOf: try MultiSimilarity.readableQueryFile(windows), encoding: .utf8),
                       molecules.prefix(2).map { "\($0.0)\t\($0.1)\n" }.joined())
    }

    // MARK: The whole search

    private func options(queries: URL, database: URL, sdf: Bool, output: URL,
                         threshold: Double = 0.3, cap: Int? = nil) async throws -> MultiSimilarity.Options {
        let readable = try MultiSimilarity.readableQueryFile(queries)
        return MultiSimilarity.Options(queryFile: readable, queryIndex: try await index(readable),
                                       database: database, databaseIndex: try await index(database),
                                       sdf: sdf, threshold: threshold, maxPerQuery: cap, output: output)
    }

    /// A molecule matching several queries is written once, listing them all, best first.
    func testOneRecordPerHitWithEveryMatch() async throws {
        let database = try file("db.sdf", try await sdf(from: smilesText))
        let queries = try file("q.smi", "CC(=O)Oc1ccccc1C(=O)O aspirin\nOC(=O)c1ccccc1O salicylic\n")
        let output = dir.appendingPathComponent("hits.sdf")
        let o = try await options(queries: queries, database: database, sdf: true, output: output)
        let outcome = try MultiSimilarity.run(o)

        XCTAssertEqual(outcome.queries, 2)
        XCTAssertEqual(outcome.databaseRecords, molecules.count)
        XCTAssertEqual(outcome.written, outcome.hits.count)
        let text = try String(contentsOf: output, encoding: .utf8)
        XCTAssertEqual(text.components(separatedBy: "$$$$").count - 1, outcome.hits.count)

        let aspirin = try XCTUnwrap(outcome.hits.first { $0.title == "aspirin" })
        XCTAssertEqual(aspirin.best.query, "aspirin")
        XCTAssertEqual(aspirin.best.score, 1, accuracy: 1e-6)
        XCTAssertEqual(aspirin.matches.count, 2, "aspirin matches both queries")
        XCTAssertEqual(aspirin.matches.map(\.query), ["aspirin", "salicylic"])
        XCTAssertTrue(aspirin.matches[0].score >= aspirin.matches[1].score)
        // One record each, however many queries matched.
        XCTAssertEqual(Set(outcome.hits.map(\.record)).count, outcome.hits.count)

        let records = text.components(separatedBy: "$$$$\n").dropLast()
        let first = try XCTUnwrap(records.first { $0.hasPrefix("aspirin\n") })
        XCTAssertEqual(RandomSelection.sdValue(first, field: MultiSimilarity.bestQueryField), "aspirin")
        XCTAssertEqual(RandomSelection.sdValue(first, field: MultiSimilarity.bestScoreField), "1.000")
        XCTAssertEqual(RandomSelection.sdValue(first, field: MultiSimilarity.countField), "2")
        XCTAssertEqual(RandomSelection.sdValue(first, field: MultiSimilarity.allQueriesField), "aspirin,salicylic")
        XCTAssertEqual(RandomSelection.sdValue(first, field: MultiSimilarity.allScoresField)?
            .split(separator: ",").count, 2)
    }

    /// SMILES databases keep their line format; the query and score go into the title.
    func testSmilesDatabaseWritesTitles() async throws {
        let database = try file("db.smi", smilesText)
        let queries = try file("q.csv", "Structure,Name\nCN1C=NC2=C1C(=O)N(C)C(=O)N2C,caffeine\n")
        let output = dir.appendingPathComponent("hits.smi")
        let outcome = try MultiSimilarity.run(try await options(queries: queries, database: database,
                                                                sdf: false, output: output, threshold: 0.4))
        let lines = try String(contentsOf: output, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(lines.count, outcome.hits.count)
        XCTAssertTrue(lines.allSatisfy { $0.contains("caffeine") }, "\(lines)")
        XCTAssertTrue(lines.contains { $0.hasSuffix("caffeine 1.000") })
    }

    /// Windows line ends and Latin-1 text survive, and the hits are the same.
    func testWindowsAndLatin1Databases() async throws {
        var plain = try await sdf(from: smilesText)
        plain = plain.replacingOccurrences(of: "$$$$\n", with: "> <Note>\nUniversit\u{E9} \u{B5}M\n\n$$$$\n")
        let queries = try file("q.smi", "CC(=O)Oc1ccccc1C(=O)O aspirin\n")

        let plainFile = try file("plain.sdf", plain)
        let plainOut = dir.appendingPathComponent("plain-hits.sdf")
        let expected = try MultiSimilarity.run(try await options(queries: queries, database: plainFile,
                                                                 sdf: true, output: plainOut))
        let expectedText = try String(contentsOf: plainOut, encoding: .utf8)
        XCTAssertTrue(expectedText.contains("Universit\u{E9} \u{B5}M"))

        for (name, crlf, latin1) in [("crlf", true, false), ("latin1", false, true), ("both", true, true)] {
            let text = crlf ? plain.replacingOccurrences(of: "\n", with: "\r\n") : plain
            let data = try XCTUnwrap(text.data(using: latin1 ? .isoLatin1 : .utf8))
            let input = dir.appendingPathComponent("\(name).sdf")
            try data.write(to: input)
            let output = dir.appendingPathComponent("\(name)-hits.sdf")
            let outcome = try MultiSimilarity.run(try await options(queries: queries, database: input,
                                                                     sdf: true, output: output))
            XCTAssertEqual(outcome.hits.map(\.title), expected.hits.map(\.title), name)
            XCTAssertEqual(outcome.hits.map { $0.best.text }, expected.hits.map { $0.best.text }, name)
            let wantedText = crlf ? expectedText.replacingOccurrences(of: "\n", with: "\r\n") : expectedText
            let wanted = try XCTUnwrap(wantedText.data(using: latin1 ? .isoLatin1 : .utf8))
            XCTAssertEqual(try Data(contentsOf: output), wanted, "\(name): line ends or encoding changed")
        }
    }

    func testNoHitsIsReported() async throws {
        let database = try file("db.smi", smilesText)
        let queries = try file("q.smi", "C1CC2CCC1CC2 bicyclooctane\n")
        let output = dir.appendingPathComponent("none.smi")
        let o = try await options(queries: queries, database: database, sdf: false, output: output, threshold: 0.95)
        XCTAssertThrowsError(try MultiSimilarity.run(o))
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }
}

// MARK: - Multi-substructure

/// Searching a database for every pattern of a query file: how the patterns are read, that the
/// combined screen finds exactly what the patterns find one at a time, and what is written.
final class MultiSubstructureTests: XCTestCase {
    private var dir: URL!
    private var obabel: URL!

    private let molecules = [
        ("CCOO", "peroxide"), ("CC(=O)OC(C)=O", "anhydride"), ("CCCBr", "alkyl-bromide"),
        ("c1ccccc1", "benzene"), ("CC(=O)Cl", "acid-chloride"), ("CCO", "ethanol"),
        ("CC(=O)OOC(C)=O", "diacyl-peroxide"), ("CN1C=NC2=C1C(=O)N(C)C(=O)N2C", "caffeine"),
        ("CC(=O)OC(=O)CBr", "anhydride-bromide"),
    ]
    private var smilesText: String { molecules.map { "\($0.0) \($0.1)\n" }.joined() }

    /// A tab-separated SMARTS file with quoted fields and a header, as supplied lists have.
    private var patternText: String {
        """
        SMARTS\tDescription
        "[Br,Cl,I][CX4;CH,CH2]"\tReactive alkyl halides
        OO\tPeroxides
        C(=O)OC(=O)\tAcid anhydrides
        "[S,C](=[O,S])[F,Br,Cl,I]"\t"Acid halides, reactive"

        """
    }

    override func setUp() async throws {
        guard let url = OpenBabel.obabelURL else { throw XCTSkip("obabel not installed") }
        obabel = url
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ibabel-smarts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { if let dir { try? FileManager.default.removeItem(at: dir) } }

    private func file(_ name: String, _ text: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func sdf(from smiles: String) async throws -> String {
        let r = try await ProcessRunner.run(obabel, ["-ismi", "-", "-osdf", "--gen2D"], stdin: Data(smiles.utf8))
        return String(decoding: r.stdout, as: UTF8.self)
    }

    private func options(patterns: URL, database: URL, sdf: Bool, output: URL?) -> MultiSubstructure.Options {
        MultiSubstructure.Options(queryFile: patterns, database: database, sdf: sdf, output: output,
                                  obabel: obabel, workers: 2, batch: 3)
    }

    // MARK: Reading the patterns

    func testReadsPatternsWithQuotesAndHeader() async throws {
        let patterns = try await MultiSubstructure.patterns(from: try file("p.txt", patternText), obabel: obabel)
        XCTAssertEqual(patterns.map(\.smarts),
                       ["[Br,Cl,I][CX4;CH,CH2]", "OO", "C(=O)OC(=O)", "[S,C](=[O,S])[F,Br,Cl,I]"])
        XCTAssertEqual(patterns.map(\.description),
                       ["Reactive alkyl halides", "Peroxides", "Acid anhydrides", "Acid halides, reactive"])
    }

    /// A pattern file saved on Windows: in Swift "\r\n" is one Character, so it must not be split
    /// on "\n" alone.
    func testWindowsPatternFile() async throws {
        let crlf = patternText.replacingOccurrences(of: "\n", with: "\r\n")
        let patterns = try await MultiSubstructure.patterns(from: try file("p.txt", crlf), obabel: obabel)
        XCTAssertEqual(patterns.map(\.smarts),
                       ["[Br,Cl,I][CX4;CH,CH2]", "OO", "C(=O)OC(=O)", "[S,C](=[O,S])[F,Br,Cl,I]"])
        XCTAssertEqual(patterns.map(\.description).last, "Acid halides, reactive")
    }

    func testPatternWithoutDescriptionDescribesItself() async throws {
        let patterns = try await MultiSubstructure.patterns(from: try file("p.txt", "OO\nN=C=N\n"), obabel: obabel)
        XCTAssertEqual(patterns, [MultiSubstructure.Pattern(smarts: "OO", description: "OO"),
                                  MultiSubstructure.Pattern(smarts: "N=C=N", description: "N=C=N")])
    }

    /// A PAINS list is written the other way round, "Description<tab>SMARTS". The header says which
    /// column holds the patterns, so the file is read as it stands.
    func testReversedColumnsFollowTheHeader() async throws {
        let text = "Description\tSMARTS\nene_six_het_A(483)\tOO\nhzone_phenol_A(479)\tN=C=N\n"
        let patterns = try await MultiSubstructure.patterns(from: try file("pains.txt", text), obabel: obabel)
        XCTAssertEqual(patterns, [MultiSubstructure.Pattern(smarts: "OO", description: "ene_six_het_A(483)"),
                                  MultiSubstructure.Pattern(smarts: "N=C=N", description: "hzone_phenol_A(479)")])
    }

    /// Lines beginning with "#" say where a block of filters came from; no SMARTS starts with one.
    func testCommentLinesAreSkipped() async throws {
        let text = """
        Description\tSMARTS
        peroxide\tOO
        # from Brenke et al https://doi.org/10.1177/1087057116639992
        carbodiimide\tN=C=N

        """
        let patterns = try await MultiSubstructure.patterns(from: try file("c.txt", text), obabel: obabel)
        XCTAssertEqual(patterns.map(\.smarts), ["OO", "N=C=N"])
        XCTAssertEqual(patterns.map(\.description), ["peroxide", "carbodiimide"])
    }

    /// A comment before the header must not be mistaken for it.
    func testCommentBeforeHeader() async throws {
        let text = "# PAINS filters\nDescription\tSMARTS\nperoxide\tOO\n"
        let patterns = try await MultiSubstructure.patterns(from: try file("c2.txt", text), obabel: obabel)
        XCTAssertEqual(patterns, [MultiSubstructure.Pattern(smarts: "OO", description: "peroxide")])
    }

    /// A file with no header is still read with the patterns first, as before.
    func testNoHeaderKeepsPatternsFirst() async throws {
        let patterns = try await MultiSubstructure.patterns(
            from: try file("n.txt", "OO\tperoxide\nN=C=N\tcarbodiimide\n"), obabel: obabel)
        XCTAssertEqual(patterns.map(\.smarts), ["OO", "N=C=N"])
        XCTAssertEqual(patterns.map(\.description), ["peroxide", "carbodiimide"])
    }

    /// A structure file can be the query: each molecule's SMILES is the pattern, its name the description.
    func testStructureFileAsQueries() async throws {
        let queries = try file("q.sdf", try await sdf(from: "CCOO peroxide\nCC(=O)Cl acyl-chloride\n"))
        let patterns = try await MultiSubstructure.patterns(from: queries, obabel: obabel)
        XCTAssertEqual(patterns.count, 2)
        XCTAssertEqual(patterns.map(\.description), ["peroxide", "acyl-chloride"])
        XCTAssertFalse(patterns.contains { $0.smarts.isEmpty })
    }

    func testEmptyPatternFileIsReported() async throws {
        let empty = try file("none.txt", "SMARTS\tDescription\n\n")
        do {
            _ = try await MultiSubstructure.patterns(from: empty, obabel: obabel)
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("none.txt"))
        }
    }

    // MARK: Patterns Open Babel will not read

    /// One damaged pattern used to empty the whole run: its combined screen matched nothing, and
    /// nothing said why. It is now left out and named, and the rest of the file still searches.
    func testRejectedPatternIsReportedAndSkipped() async throws {
        let text = "SMARTS\tDescription\nOO\tperoxide\nC#C|HsExplicit]\ttriple bond\nN=C=N\tcarbodiimide\n"
        let patterns = try file("bad.txt", text)
        let database = try file("db.smi", "CCOO peroxide\nN=C=N carbodiimide\nCCO plain\n")
        let o = options(patterns: patterns, database: database, sdf: false, output: nil)
        let outcome = try await MultiSubstructure.run(o)
        XCTAssertEqual(outcome.rejected.map(\.smarts), ["C#C|HsExplicit]"])
        XCTAssertEqual(outcome.patterns, 2)                    // the two that read
        XCTAssertEqual(Set(outcome.hits.map(\.title)), ["peroxide", "carbodiimide"])
        let warning = try XCTUnwrap(outcome.rejectedWarning)
        XCTAssertTrue(warning.contains("1 pattern"), warning)
        XCTAssertTrue(warning.contains("triple bond (C#C|HsExplicit])"), warning)
    }

    /// A file of nothing but unreadable patterns is an error, not an empty result.
    func testAllPatternsRejectedIsAnError() async throws {
        let patterns = try file("allbad.txt", "[[[\tone\nC#C|HsExplicit]\ttwo\n")
        let database = try file("db.smi", "CCOO peroxide\n")
        do {
            _ = try await MultiSubstructure.run(options(patterns: patterns, database: database,
                                                        sdf: false, output: nil))
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("allbad.txt"), error.localizedDescription)
        }
    }

    /// Nothing is checked twice when every screen reads, and nothing is reported.
    func testNothingRejectedWhenEveryPatternReads() async throws {
        let patterns = try await MultiSubstructure.patterns(from: try file("p.txt", patternText), obabel: obabel)
        let screens = MultiSubstructure.screens(of: Array(patterns.indices), patterns)
        let bad = await MultiSubstructure.rejectedPatterns(in: screens, patterns, obabel: obabel, workers: 2)
        XCTAssertTrue(bad.isEmpty)
    }

    // MARK: The combined screen

    func testCombinedSmartsIsTheUnion() async throws {
        let patterns = try await MultiSubstructure.patterns(from: try file("p.txt", patternText), obabel: obabel)
        let combined = try XCTUnwrap(MultiSubstructure.combined(patterns))
        XCTAssertTrue(combined.hasPrefix("[$(") && combined.hasSuffix(")]"))
        let usable = await MultiSubstructure.isUsable(combined, obabel: obabel)
        XCTAssertTrue(usable)

        let database = try file("db.smi", smilesText)
        func names(_ smarts: String) async throws -> Set<String> {
            let r = try await ProcessRunner.run(obabel, [database.path, "-otxt", "-s", smarts])
            return Set(String(decoding: r.stdout, as: UTF8.self).split(separator: "\n").map {
                $0.trimmingCharacters(in: .whitespaces)
            })
        }
        var union = Set<String>()
        for p in patterns { union.formUnion(try await names(p.smarts)) }
        let combinedNames = try await names(combined)
        XCTAssertEqual(combinedNames, union)
        XCTAssertFalse(union.isEmpty)
    }

    /// A pattern in two parts cannot go into a combined screen — and Open Babel's own `-s` will not
    /// take one either, so it is reported as unreadable rather than searched for and never found.
    func testPatternInTwoPartsIsReportedNotSearched() async throws {
        XCTAssertNil(MultiSubstructure.combined([MultiSubstructure.Pattern(smarts: "OO.CC", description: "two parts")]))
        let database = try file("db.smi", smilesText)
        let combined = try await MultiSubstructure.run(options(patterns: try file("p.txt", patternText),
                                                                database: database, sdf: false, output: nil))
        XCTAssertEqual(combined.screens, 1)
        XCTAssertTrue(combined.rejected.isEmpty)

        let separate = try await MultiSubstructure.run(
            options(patterns: try file("p2.txt", patternText + "OO.CC\ttwo parts\n"),
                    database: database, sdf: false, output: nil))
        XCTAssertEqual(separate.rejected.map(\.description), ["two parts"])
        XCTAssertEqual(separate.patterns, 4, "the four that Open Babel reads")
        XCTAssertEqual(separate.screens, 1)
        XCTAssertEqual(separate.hits.map(\.title), combined.hits.map(\.title))
        XCTAssertEqual(separate.hits.map(\.descriptions), combined.hits.map(\.descriptions))
    }

    /// A pattern that starts with a bond still cannot be combined, and still searches on its own.
    func testPatternStartingWithABondSearchesOnItsOwn() async throws {
        let database = try file("db.smi", smilesText)
        let outcome = try await MultiSubstructure.run(
            options(patterns: try file("p3.txt", patternText + "~[OX2H1]\tloose hydroxyl\n"),
                    database: database, sdf: false, output: nil))
        XCTAssertTrue(outcome.rejected.isEmpty, "Open Babel reads a leading ~")
        XCTAssertEqual(outcome.patterns, 5)
        XCTAssertEqual(outcome.screens, 2, "it needs a screen of its own")
    }

    // MARK: The whole search

    func testFindsEveryPatternAndListsThemAll() async throws {
        let database = try file("db.sdf", try await sdf(from: smilesText))
        let output = dir.appendingPathComponent("hits.sdf")
        let outcome = try await MultiSubstructure.run(options(patterns: try file("p.txt", patternText),
                                                              database: database, sdf: true, output: output))
        XCTAssertEqual(outcome.screens, 1)
        XCTAssertEqual(outcome.patterns, 4)
        XCTAssertEqual(outcome.databaseRecords, molecules.count)
        XCTAssertEqual(outcome.written, outcome.hits.count)

        let byTitle = Dictionary(uniqueKeysWithValues: outcome.hits.map { ($0.title, $0) })
        XCTAssertEqual(byTitle["peroxide"]?.descriptions, "Peroxides")
        XCTAssertEqual(byTitle["alkyl-bromide"]?.descriptions, "Reactive alkyl halides")
        XCTAssertEqual(byTitle["anhydride"]?.descriptions, "Acid anhydrides")
        XCTAssertNil(byTitle["benzene"], "benzene contains none of the patterns")
        XCTAssertNil(byTitle["ethanol"])
        XCTAssertEqual(byTitle["diacyl-peroxide"]?.descriptions, "Peroxides")
        // An anhydride that is also an alkyl bromide: every match is listed, in the file's order.
        XCTAssertEqual(byTitle["anhydride-bromide"]?.descriptions, "Reactive alkyl halides,Acid anhydrides")
        XCTAssertEqual(byTitle["anhydride-bromide"]?.patterns.count, 2)
        // An acid chloride matches the halide pattern.
        XCTAssertEqual(byTitle["acid-chloride"]?.descriptions, "Acid halides, reactive")

        let records = try String(contentsOf: output, encoding: .utf8).components(separatedBy: "$$$$\n").dropLast()
        XCTAssertEqual(records.count, outcome.hits.count)
        let both = try XCTUnwrap(records.first { $0.hasPrefix("anhydride-bromide\n") })
        XCTAssertEqual(RandomSelection.sdValue(both, field: MultiSubstructure.matchesField),
                       "Reactive alkyl halides,Acid anhydrides")
        XCTAssertEqual(RandomSelection.sdValue(both, field: MultiSubstructure.countField), "2")
        XCTAssertEqual(RandomSelection.sdValue(both, field: MultiSubstructure.smartsField),
                       "[Br,Cl,I][CX4;CH,CH2],C(=O)OC(=O)")
    }

    func testSmilesDatabaseWritesDescriptionsInTheTitle() async throws {
        let database = try file("db.smi", smilesText)
        let output = dir.appendingPathComponent("hits.smi")
        let outcome = try await MultiSubstructure.run(options(patterns: try file("p.txt", patternText),
                                                              database: database, sdf: false, output: output))
        let lines = try String(contentsOf: output, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(lines.count, outcome.hits.count)
        XCTAssertTrue(lines.contains { $0.hasSuffix("peroxide Peroxides") }, "\(lines)")
    }

    /// Windows line ends and Latin-1 text survive, and the same molecules are found.
    func testWindowsAndLatin1Databases() async throws {
        var plain = try await sdf(from: smilesText)
        plain = plain.replacingOccurrences(of: "$$$$\n", with: "> <Note>\nUniversit\u{E9} \u{B5}M\n\n$$$$\n")
        let patterns = try file("p.txt", patternText)

        let plainFile = try file("plain.sdf", plain)
        let plainOut = dir.appendingPathComponent("plain-hits.sdf")
        let expected = try await MultiSubstructure.run(options(patterns: patterns, database: plainFile,
                                                               sdf: true, output: plainOut))
        let expectedText = try String(contentsOf: plainOut, encoding: .utf8)

        for (name, crlf, latin1) in [("crlf", true, false), ("latin1", false, true), ("both", true, true)] {
            let text = crlf ? plain.replacingOccurrences(of: "\n", with: "\r\n") : plain
            let input = dir.appendingPathComponent("\(name).sdf")
            try XCTUnwrap(text.data(using: latin1 ? .isoLatin1 : .utf8)).write(to: input)
            let output = dir.appendingPathComponent("\(name)-hits.sdf")
            let outcome = try await MultiSubstructure.run(options(patterns: patterns, database: input,
                                                                   sdf: true, output: output))
            XCTAssertEqual(outcome.hits.map(\.title), expected.hits.map(\.title), name)
            XCTAssertEqual(outcome.hits.map(\.descriptions), expected.hits.map(\.descriptions), name)
            let wantedText = crlf ? expectedText.replacingOccurrences(of: "\n", with: "\r\n") : expectedText
            let wanted = try XCTUnwrap(wantedText.data(using: latin1 ? .isoLatin1 : .utf8))
            XCTAssertEqual(try Data(contentsOf: output), wanted, "\(name): line ends or encoding changed")
        }
    }

    // MARK: Many patterns and annotation

    /// With more patterns than one SMARTS can hold, they are split into several screens, and the
    /// patterns each molecule contains are found by halving — which must give the same answer as
    /// searching one pattern at a time.
    func testManyScreensFindTheSameAsOneByOne() async throws {
        let patterns = try await MultiSubstructure.patterns(from: try file("p.txt", patternText), obabel: obabel)
        let tiny = MultiSubstructure.screens(of: Array(patterns.indices), patterns, budget: 40)
        XCTAssertGreaterThanOrEqual(tiny.count, 3, "a small budget gives several screens")
        XCTAssertEqual(tiny.flatMap(\.patterns).sorted(), Array(patterns.indices))
        let split = MultiSubstructure.screens(of: Array(patterns.indices), patterns, budget: 60)
        XCTAssertGreaterThan(split.count, 1)
        XCTAssertEqual(split.flatMap(\.patterns).sorted(), Array(patterns.indices))
        XCTAssertTrue(split.allSatisfy { $0.smarts.count <= 60 || $0.patterns.count == 1 })

        let database = try file("db.sdf", try await sdf(from: smilesText))
        var o = options(patterns: try file("p2.txt", patternText), database: database, sdf: true, output: nil)
        o.budget = 60                       // forces several screens and the halving path
        let outcome = try await MultiSubstructure.run(o)
        XCTAssertGreaterThan(outcome.screens, 1)

        // The same file searched one pattern at a time.
        var expected: [String: Set<String>] = [:]
        for p in patterns {
            let r = try await ProcessRunner.run(obabel, [database.path, "-otxt", "-s", p.smarts])
            for title in String(decoding: r.stdout, as: UTF8.self).split(separator: "\n") {
                expected[title.trimmingCharacters(in: .whitespaces), default: []].insert(p.description)
            }
        }
        let got = Dictionary(uniqueKeysWithValues:
            outcome.hits.map { ($0.title, Set($0.patterns.map(\.description))) })
        XCTAssertEqual(got, expected)
        XCTAssertFalse(expected.isEmpty)
    }

    /// Annotation writes every record, with an empty field where nothing matched.
    func testAnnotateWritesEveryRecord() async throws {
        let database = try file("db.sdf", try await sdf(from: smilesText))
        let output = dir.appendingPathComponent("annotated.sdf")
        var o = options(patterns: try file("p.txt", patternText), database: database, sdf: true, output: output)
        o.annotate = true
        o.field = "Filters"
        let outcome = try await MultiSubstructure.run(o)
        XCTAssertEqual(outcome.written, molecules.count)
        XCTAssertEqual(outcome.databaseRecords, molecules.count)
        XCTAssertEqual(outcome.counts["Peroxides"], 2)

        let records = try String(contentsOf: output, encoding: .utf8).components(separatedBy: "$$$$\n").dropLast()
        XCTAssertEqual(records.count, molecules.count)
        var byTitle: [String: String] = [:]
        for r in records {
            byTitle[r.split(separator: "\n", maxSplits: 1)[0].trimmingCharacters(in: .whitespaces)] =
                RandomSelection.sdValue(r, field: "Filters")
        }
        XCTAssertEqual(byTitle["peroxide"], "Peroxides")
        XCTAssertEqual(byTitle["anhydride-bromide"], "Reactive alkyl halides,Acid anhydrides")
        XCTAssertEqual(byTitle["benzene"], "", "a molecule matching nothing keeps the field, empty")
        XCTAssertEqual(byTitle["ethanol"], "")
        XCTAssertEqual(byTitle["caffeine"], "")
        let text = try String(contentsOf: output, encoding: .utf8)
        XCTAssertFalse(text.contains(MultiSubstructure.matchesField), "annotation writes one field only")
        XCTAssertFalse(text.contains(MultiSubstructure.countField))
    }

    /// Annotating a SMILES file leaves the titles of molecules that matched nothing alone.
    func testAnnotateSmilesFile() async throws {
        let database = try file("db.smi", smilesText)
        let output = dir.appendingPathComponent("annotated.smi")
        var o = options(patterns: try file("p.txt", patternText), database: database, sdf: false, output: output)
        o.annotate = true
        let lines = try await { () -> [String] in
            _ = try await MultiSubstructure.run(o)
            return try String(contentsOf: output, encoding: .utf8).split(separator: "\n").map(String.init)
        }()
        XCTAssertEqual(lines.count, molecules.count)
        XCTAssertTrue(lines.contains { $0.hasSuffix("peroxide Peroxides") })
        XCTAssertTrue(lines.contains { $0.hasSuffix("c1ccccc1 benzene") }, "unmatched titles are untouched")
    }

    /// Annotating a file none of the patterns match still writes every record.
    func testAnnotateWithNoMatches() async throws {
        let database = try file("db.smi", "c1ccccc1 benzene\nCCO ethanol\n")
        let output = dir.appendingPathComponent("none.smi")
        var o = options(patterns: try file("p.txt", patternText), database: database, sdf: false, output: output)
        o.annotate = true
        let outcome = try await MultiSubstructure.run(o)
        XCTAssertEqual(outcome.written, 2)
        XCTAssertTrue(outcome.hits.isEmpty)
        XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), "c1ccccc1 benzene\nCCO ethanol\n")
    }

    func testNoMatchIsReported() async throws {
        let database = try file("db.smi", "c1ccccc1 benzene\nCCO ethanol\n")
        do {
            _ = try await MultiSubstructure.run(options(patterns: try file("p.txt", patternText),
                                                         database: database, sdf: false, output: nil))
            XCTFail("expected an error")
        } catch let error as MultiSubstructure.SubstructureError {
            XCTAssertEqual(error.errorDescription, MultiSubstructure.SubstructureError.noHits.errorDescription)
        }
    }

    func testCancellationStopsTheSearch() async throws {
        let database = try file("db.smi", smilesText)
        do {
            _ = try await MultiSubstructure.run(options(patterns: try file("p.txt", patternText),
                                                         database: database, sdf: false, output: nil),
                                                 isCancelled: { true })
            XCTFail("expected cancellation")
        } catch is CancellationError {
        } catch let error as MultiSubstructure.SubstructureError {
            XCTAssertEqual(error.errorDescription, MultiSubstructure.SubstructureError.noHits.errorDescription)
        }
    }
}
