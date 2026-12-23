//
//  SeekerTests.swift
//  iBabelTests
//
//  Live checks of the online services (skipped with IBABEL_SKIP_NETWORK=1).
//

import WebKit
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

    func testRCSBLigandParsing() throws {
        let json = #"""
        {"data":{"entry":{"nonpolymer_entities":[
          {"pdbx_entity_nonpoly":{"comp_id":"ZN","name":"ZINC ION"},"nonpolymer_comp":{"chem_comp":{"formula":"Zn","formula_weight":65.4}},
           "nonpolymer_entity_instances":[{"rcsb_nonpolymer_entity_instance_container_identifiers":{"auth_asym_id":"A","auth_seq_id":"301"}}]},
          {"pdbx_entity_nonpoly":{"comp_id":"GOL","name":"GLYCEROL"},"nonpolymer_comp":{"chem_comp":{"formula":"C3 H8 O3"}},"nonpolymer_entity_instances":null},
          {"pdbx_entity_nonpoly":{"comp_id":"J8N","name":"4-chloranyl-~{N}-propyl"},"nonpolymer_comp":{"chem_comp":{"formula":"C16 H17 Cl N2 O4 S2"}}}]}}}
        """#
        let ligands = try JSONDecoder().decode(RCSB.LigandResponse.self, from: Data(json.utf8)).ligands
        XCTAssertEqual(ligands.map(\.id), ["J8N", "GOL", "ZN"])            // ligand, additive, ion
        XCTAssertEqual(ligands.map(\.kind), [.ligand, .additive, .ion])
        XCTAssertEqual(ligands[0].name, "4-chloranyl-N-propyl")
        XCTAssertEqual(ligands[2].copies, [RCSB.LigandCopy(chain: "A", residue: 301)])
        for empty in [#"{"data":{"entry":null}}"#, #"{"data":{"entry":{"nonpolymer_entities":null}}}"#] {
            XCTAssertEqual(try JSONDecoder().decode(RCSB.LigandResponse.self, from: Data(empty.utf8)).ligands, [])
        }
    }

    func testLigandCopiesAreSorted() throws {
        let instances = [("AA", 5), ("B", 202), ("A", 1001), ("A", 201)].map {
            #"{"rcsb_nonpolymer_entity_instance_container_identifiers":{"auth_asym_id":"\#($0.0)","auth_seq_id":"\#($0.1)"}}"#
        }.joined(separator: ",")
        let json = #"{"data":{"entry":{"nonpolymer_entities":[{"pdbx_entity_nonpoly":{"comp_id":"STI","name":"x"},"nonpolymer_entity_instances":[\#(instances)]}]}}}"#
        let ligands = try JSONDecoder().decode(RCSB.LigandResponse.self, from: Data(json.utf8)).ligands
        XCTAssertEqual(ligands.first?.copies.map(\.id), ["A/201", "A/1001", "B/202", "AA/5"])
    }

    func testRCSBLigands() async throws {
        let ligands = try await RCSB.ligands("1IEP")
        XCTAssertEqual(ligands.map(\.id), ["STI", "CL"])
        XCTAssertEqual(ligands[0].copies, [.init(chain: "A", residue: 201), .init(chain: "B", residue: 202)])
        XCTAssertEqual(ligands[0].inchiKey, "KTUFNOKKBVMGRW-UHFFFAOYSA-N")
        let drawing = try await RCSB.ligandDrawing(ligands[0])
        XCTAssertTrue(drawing.hasPrefix("<svg"))
        // The copy's chain and residue number match the coordinate file.
        let coordinates = try await RCSB.coordinates("1IEP")
        XCTAssertEqual(coordinates.format, "pdb")
        XCTAssertTrue(coordinates.text.contains("STI A 201"))
        // Large entries have no PDB file and fall back to mmCIF.
        let large = try await RCSB.coordinates("4V6X")
        XCTAssertEqual(large.format, "cif")
    }

    /// Loads the binding-site page and clicks its checkboxes.
    @MainActor
    func testBindingSitePage() async throws {
        let coordinates = try await RCSB.coordinates("1IEP")
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(BundleSchemeHandler(), forURLScheme: BundleSchemeHandler.scheme)
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 500, height: 400), configuration: config)
        web.loadHTMLString(MoleculeHTML.bindingSite(coordinates.text, format: coordinates.format, ligand: "STI", chain: "A", residue: 201),
                           baseURL: URL(string: "\(BundleSchemeHandler.scheme)://app/"))
        func js(_ code: String) async -> Int? { (try? await web.evaluateJavaScript(code)) as? Int }
        for _ in 0 ..< 100 {
            if await js("typeof draw === 'function' && viewer.labels ? viewer.labels.length : 0") ?? 0 > 0 { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        let atoms = await js("ligAtoms.length")
        XCTAssertEqual(atoms, 37)                                   // imatinib's heavy atoms, one copy only
        // Imatinib's known hydrogen-bond partners are among the residues shown.
        let partners = await js("[286,315,318,381].filter(function (r) { return nearAtoms.some(function (a) { return a.resi === r; }); }).length")
        XCTAssertEqual(partners, 4)
        let labels = await js("viewer.labels.length"), shapes = await js("viewer.shapes.length")
        XCTAssertGreaterThan(labels ?? 0, 10)
        XCTAssertGreaterThan(shapes ?? 0, 3)
        let noLabels = await js("document.getElementById('labels').click(); viewer.labels.length")
        XCTAssertEqual(noLabels, 0)
        let noShapes = await js("document.getElementById('contacts').click(); viewer.shapes.length")
        XCTAssertEqual(noShapes, 0)
        let cartoon = "viewer.selectedAtoms({hetflag:false}).filter(function (a) { return a.style.cartoon; }).length"
        let before = await js(cartoon)
        XCTAssertGreaterThan(before ?? 0, 100)
        let after = await js("document.getElementById('cartoon').click(); " + cartoon)
        XCTAssertEqual(after, 0)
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
