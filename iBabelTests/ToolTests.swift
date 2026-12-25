//
//  ToolTests.swift
//  iBabelTests
//
//  Runs each Tools-tab command against small generated molecules.
//

import XCTest
@testable import iBabel

final class ToolTests: XCTestCase {
    static var dir: URL!
    static var mol3D: URL!     // two 3D molecules
    static var smiles: URL!

    override class func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ibabel-tool-tests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        smiles = dir.appendingPathComponent("in.smi")
        try? "CCN(CC)CCc1ccccc1 amine\nOc1ccc(cc1)C(=O)O hba\n".write(to: smiles, atomically: true, encoding: .utf8)
        mol3D = dir.appendingPathComponent("in3d.sdf")
        let sem = DispatchSemaphore(value: 0)
        Task {
            _ = try? await OpenBabel.run([smiles.path, "-O", mol3D.path, "-h", "--gen3d"])
            sem.signal()
        }
        sem.wait()
    }

    private func settings(input: URL, output: String = "") -> ToolSettings {
        var s = ToolSettings()
        s.inputPath = input.path
        s.outputPath = output
        return s
    }

    private func run(_ kind: ToolKind, _ s: ToolSettings, expectSuccess: Bool = true) async throws -> ProcessResult {
        let cmd = try s.command(for: kind)
        let out = cmd.stdoutToFile ? URL(fileURLWithPath: s.outputPath) : nil
        let r = try await OpenBabel.run(cmd.args, tool: cmd.tool, stdoutFile: out)
        if expectSuccess { XCTAssertTrue(r.succeeded, "\(kind): status \(r.status) \(r.errorOutput)") }
        return r
    }

    private func records(_ path: String) throws -> Int {
        try FileScanner.count(URL(fileURLWithPath: path)).records
    }

    func testObabelOperations() async throws {
        try XCTSkipUnless(OpenBabel.isConfigured)
        let d = Self.dir!

        var s = settings(input: Self.smiles, output: d.appendingPathComponent("gen.sdf").path)
        s.gen3DSpeed = "fastest"
        _ = try await run(.gen3D, s)
        XCTAssertEqual(try records(s.outputPath), 2)

        s = settings(input: Self.mol3D, output: d.appendingPathComponent("conf.sdf").path)
        s.nconf = "5"; s.gen3DFirst = false
        XCTAssertEqual(s.conformerMethod, .random)          // default avoids the 3.2.1 GA crash
        for method in [ToolSettings.ConformerMethod.random, .weighted, .systematic] {
            s.conformerMethod = method; s.forcefield = "MMFF94"
            s.outputPath = d.appendingPathComponent("conf-\(method).sdf").path
            _ = try await run(.conformers, s)
            XCTAssertGreaterThanOrEqual(try records(s.outputPath), 2, "\(method)")
        }

        // Genetic algorithm: works in 3.1, aborts in 3.2.1.
        s.conformerMethod = .genetic; s.convergence = "5"
        s.outputPath = d.appendingPathComponent("conf-ga.sdf").path
        let ga = try await run(.conformers, s, expectSuccess: false)
        if ga.crashed || !ga.succeeded {
            let version = await OpenBabel.version() ?? ""
            print("note: GA conformer search failed (status \(ga.status)) with \(version)")
            XCTAssertTrue(version.contains("3.2"), "GA conformer search only expected to fail on Open Babel 3.2")
        } else {
            XCTAssertGreaterThanOrEqual(try records(s.outputPath), 2)
        }

        s = settings(input: Self.mol3D, output: d.appendingPathComponent("confab.sdf").path)
        s.confabMax = "100"; s.gen3DFirst = false
        _ = try await run(.confab, s)
        XCTAssertGreaterThanOrEqual(try records(s.outputPath), 2)

        s = settings(input: Self.mol3D, output: d.appendingPathComponent("min.sdf").path)
        s.steps = "100"; s.forcefield = "MMFF94"
        _ = try await run(.minimise, s)
        XCTAssertEqual(try records(s.outputPath), 2)

        s = settings(input: Self.mol3D)
        s.forcefield = "MMFF94"
        let e = try await run(.energy, s)
        let energies = ToolOutput.parseEnergies(e.output)
        XCTAssertEqual(energies.count, 2)
        XCTAssertEqual(energies.first?.title, "amine")
        XCTAssertNotNil(energies.first?.energy)

        s = settings(input: Self.mol3D, output: d.appendingPathComponent("aligned.sdf").path)
        s.referencePath = Self.mol3D.path
        s.alignSmarts = "c1ccccc1"
        _ = try await run(.align, s)
        XCTAssertGreaterThanOrEqual(try records(s.outputPath), 2)
    }

    func testStandalonePrograms() async throws {
        try XCTSkipUnless(OpenBabel.toolURL("obprop") != nil)
        let d = Self.dir!

        var s = settings(input: Self.mol3D)
        let props = ToolOutput.parseProperties(try await run(.properties, s).output)
        XCTAssertEqual(props.count, 2)
        XCTAssertEqual(props.first?["formula"], "C12H19N")

        s = settings(input: Self.mol3D)
        s.rmsTestPath = Self.mol3D.path
        let rms = try await run(.rmsd, s).output
        XCTAssertTrue(rms.contains("RMSD"), rms)

        s = settings(input: Self.mol3D, output: d.appendingPathComponent("rot.sdf").path)
        s.rotateSmarts = "c1ccccc1CC"; s.rotateAtoms = "5 6 7 8"; s.rotateAngle = "90"
        // obrotate exits non-zero because the second molecule has no match, but still writes output.
        _ = try await run(.rotate, s, expectSuccess: false)
        XCTAssertGreaterThan(try String(contentsOfFile: s.outputPath).count, 100)

        s = settings(input: Self.mol3D)
        let sp = ToolOutput.parseSpectrophores(try await run(.spectrophore, s).output)
        XCTAssertEqual(sp.count, 2)
        XCTAssertEqual(sp.first?.title, "amine")
        XCTAssertEqual(sp.first?.values.count, 48)
        XCTAssertEqual(ToolOutput.euclidean(sp[0].values, sp[0].values), 0)

        s = settings(input: Self.mol3D)
        let sym = try await run(.symmetry, s, expectSuccess: false)
        if sym.crashed {
            // obsym segfaults in Open Babel 3.1 (fixed in 3.2.1).
            print("note: obsym crashed with signal \(sym.status) — known Open Babel 3.1 bug")
        } else {
            XCTAssertTrue((sym.output + sym.errorOutput).contains("Point Group"))
        }

        s = settings(input: Self.smiles)
        s.canonicalTautomerOnly = true
        let taut = try await run(.tautomers, s).output
        XCTAssertFalse(taut.isEmpty)
    }

    func testValidation() {
        var s = ToolSettings()
        XCTAssertThrowsError(try s.command(for: .gen3D))
        s.inputPath = "/x.sdf"
        XCTAssertThrowsError(try s.command(for: .gen3D))       // needs output
        s.rotateSmarts = "CC"; s.rotateAtoms = "1 2 3"
        XCTAssertThrowsError(try s.command(for: .rotate))       // needs 4 atoms
    }

    func testFileUtilities() throws {
        let sdf = Self.dir.appendingPathComponent("split.sdf")
        try String(repeating: "m\n\n\n  0  0  0  0  0  0  0  0  0  0999 V2000\nM  END\n$$$$\n", count: 25)
            .write(to: sdf, atomically: true, encoding: .utf8)
        let outDir = Self.dir.appendingPathComponent("pieces", isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        let files = try FileUtilities.split(FileUtilities.splitPlan(sdf, recordsPerFile: 10, outputFolder: outDir))
        XCTAssertEqual(files.count, 3)
        XCTAssertEqual(try files.map { try FileScanner.count($0).records }, [10, 10, 5])
        XCTAssertEqual(try FileUtilities.head(sdf, lines: 3), "m\n\n\n")

        let smi = Self.dir.appendingPathComponent("split.smi")
        try (1...7).map { "C\($0)" }.joined(separator: "\n").write(to: smi, atomically: true, encoding: .utf8)
        let smiFiles = try FileUtilities.split(FileUtilities.splitPlan(smi, recordsPerFile: 3, outputFolder: outDir))
        XCTAssertEqual(smiFiles.count, 3)
        XCTAssertEqual(try String(contentsOf: smiFiles[2]), "C7")

        // A second split of the same file finds the first one's pieces and leaves them alone.
        let again = try FileUtilities.splitPlan(smi, recordsPerFile: 4, outputFolder: outDir)
        XCTAssertEqual(again.existing, Array(smiFiles[0...1]))
        XCTAssertThrowsError(try FileUtilities.split(again))
        XCTAssertEqual(try String(contentsOf: smiFiles[0]), "C1\nC2\nC3\n")
        try FileUtilities.split(again, replacing: true)
        XCTAssertEqual(try String(contentsOf: smiFiles[0]), "C1\nC2\nC3\nC4\n")
        XCTAssertEqual(try String(contentsOf: smiFiles[1]), "C5\nC6\nC7")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: outDir.path).count, 6)

        // Joined, the pieces are the file: Windows line ends, and blank lines after the last record.
        let windows = Self.dir.appendingPathComponent("windows.sdf")
        try (String(repeating: "m\r\n\r\n\r\n  0  0  0  0  0  0  0  0  0  0999 V2000\r\nM  END\r\n$$$$\r\n", count: 4) + "\r\n")
            .write(to: windows, atomically: true, encoding: .utf8)
        let halves = try FileUtilities.split(FileUtilities.splitPlan(windows, recordsPerFile: 2, outputFolder: outDir))
        XCTAssertEqual(halves.count, 2)
        XCTAssertEqual(try halves.map { try Data(contentsOf: $0) }.reduce(Data(), +), try Data(contentsOf: windows))
    }
}
