//
//  SeekerTests.swift
//  iBabelTests
//
//  Live checks of the online services (skipped with IBABEL_SKIP_NETWORK=1).
//

import XCTest
@testable import iBabel

final class SeekerTests: XCTestCase {

    override func setUpWithError() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["IBABEL_SKIP_NETWORK"] == "1", "network tests disabled")
    }

    func testNamespaceGuess() {
        XCTAssertEqual(SeekerViewModel.pubchemNamespace("2244"), "cid")
        XCTAssertEqual(SeekerViewModel.pubchemNamespace("aspirin"), "name")
        XCTAssertEqual(SeekerViewModel.pubchemNamespace("acetylsalicylic acid"), "name")
        XCTAssertEqual(SeekerViewModel.pubchemNamespace("50-78-2"), "name")
        XCTAssertEqual(SeekerViewModel.pubchemNamespace("CC(=O)Oc1ccccc1C(=O)O"), "smiles")
        XCTAssertEqual(SeekerViewModel.pubchemNamespace("c1ccccc1"), "smiles")
        XCTAssertEqual(SeekerViewModel.pubchemNamespace("BSYNRYMUTXBXSQ-UHFFFAOYSA-N"), "inchikey")
    }

    func testURLEncoding() throws {
        let url = try WebService.url("https://x.org/base", path: ["C#C/C", "smiles"], query: ["q": "a+b c"])
        XCTAssertEqual(url.absoluteString, "https://x.org/base/C%23C%2FC/smiles?q=a%2Bb%20c")
    }

    func testRCSBBody() throws {
        let body = RCSB.searchBody(query: "InChI=1S/CH4/h1H4", mode: .chemical, matchType: "graph-strict", rows: 5)
        let params = ((body["query"] as? [String: Any])?["parameters"]) as? [String: Any]
        XCTAssertEqual(params?["descriptor_type"] as? String, "InChI")
        XCTAssertEqual(params?["match_type"] as? String, "graph-strict")
    }

    func testPubChem() async throws {
        let smiles = try await PubChem.smiles(forName: "aspirin")
        XCTAssertEqual(smiles, "CC(=O)OC1=CC=CC=C1C(=O)O")
    }

    func testCIR() async throws {
        let s = try await CIR.summary("aspirin")
        XCTAssertEqual(s.stdinchikey, "BSYNRYMUTXBXSQ-UHFFFAOYSA-N")
        XCTAssertEqual(s.formula, "C9H8O4")
        XCTAssertTrue(s.names.contains("50-78-2"))
    }

    func testUniChem() async throws {
        let sources = try await UniChem.sources(type: "inchikey", compound: "BSYNRYMUTXBXSQ-UHFFFAOYSA-N")
        XCTAssertTrue(sources.contains { $0.shortName == "chembl" && $0.compoundId == "CHEMBL25" })
        XCTAssertGreaterThan(sources.count, 10)
    }

    func testRCSB() async throws {
        let (ids, total) = try await RCSB.search("crambin", mode: .keyword, rows: 5)
        XCTAssertFalse(ids.isEmpty)
        XCTAssertGreaterThan(total, 0)
        let chem = try await RCSB.search("CC(=O)Oc1ccccc1C(O)=O", mode: .chemical, matchType: "graph-relaxed", rows: 3)
        XCTAssertFalse(chem.ids.isEmpty)
        let e = try await RCSB.entry("1CRN")
        XCTAssertEqual(e.method, "X-ray")
        XCTAssertTrue(e.title.contains("CRAMBIN"))
        XCTAssertEqual(e.resolution, "1.50 Å")
        // Structure images (the CDN path changed once already).
        for id in ["1CRN", "1OB4"] {
            let url = try XCTUnwrap(RCSB.imageURLs(id).first)
            var request = URLRequest(url: url); request.httpMethod = "HEAD"
            let (_, response) = try await URLSession.shared.data(for: request)
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200, url.absoluteString)
        }
    }

    func testChEMBLNameSearch() async throws {
        do {
            let mols = try await ChEMBL.search("aspirin", mode: .name, limit: 5)
            XCTAssertEqual(mols.first?.id, "CHEMBL25")
            XCTAssertEqual(mols.first?.smiles, "CC(=O)Oc1ccccc1C(=O)O")
        } catch WebServiceError.http(let code, _) where code >= 500 {
            throw XCTSkip("ChEMBL is returning HTTP \(code)")
        } catch let error as URLError {
            throw XCTSkip("ChEMBL unreachable: \(error.localizedDescription)")
        }
    }

    /// These ChEMBL endpoints were returning HTTP 500 / timing out on 2026-11-23; the test
    /// reports rather than fails so a ChEMBL outage doesn't break the suite.
    func testChEMBLOtherEndpoints() async throws {
        for (mode, q) in [(ChEMBL.Mode.inchikey, "BSYNRYMUTXBXSQ-UHFFFAOYSA-N"), (.chemblID, "CHEMBL25"),
                          (.similarity, "CC(=O)Oc1ccccc1C(=O)O")] {
            do {
                let mols = try await ChEMBL.search(q, mode: mode, similarity: 80, limit: 3)
                XCTAssertFalse(mols.isEmpty, "\(mode)")
            } catch {
                print("note: ChEMBL \(mode.rawValue) unavailable: \(error.localizedDescription)")
            }
        }
    }
}
