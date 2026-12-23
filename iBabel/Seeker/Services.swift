//
//  Services.swift
//  iBabel
//
//  Clients for the Seeker tab's online resources: CIR (NCI/CADD), UniChem (v1 API),
//  ChEMBL (REST data API) and the RCSB PDB Search/Data APIs.
//

import Foundation

// MARK: - CIR: https://cactus.nci.nih.gov/chemical/structure/{identifier}/{representation}

enum CIR {
    static let base = "https://cactus.nci.nih.gov/chemical/structure"

    static func url(_ identifier: String, _ representation: String, query: [String: String] = [:]) throws -> URL {
        try WebService.url(base, path: [identifier, representation], query: query)
    }

    static func resolve(_ identifier: String, _ representation: String) async throws -> String {
        let text = try await WebService.getText(try url(identifier, representation))
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.hasPrefix("<") { throw WebServiceError.notFound }
        return trimmed
    }

    static func imageURL(_ identifier: String) -> URL? { try? url(identifier, "image") }

    static func sdf3D(_ identifier: String) async throws -> String {
        try await WebService.getText(try url(identifier, "file", query: ["format": "sdf", "get3d": "true"]))
    }

    struct Summary {
        var smiles = "", stdinchi = "", stdinchikey = "", formula = "", mw = "", names: [String] = []
    }

    static func summary(_ identifier: String) async throws -> Summary {
        async let smiles = try? resolve(identifier, "smiles")
        async let inchi = try? resolve(identifier, "stdinchi")
        async let key = try? resolve(identifier, "stdinchikey")
        async let formula = try? resolve(identifier, "formula")
        async let mw = try? resolve(identifier, "mw")
        async let names = try? resolve(identifier, "names")
        var s = Summary()
        s.smiles = await smiles ?? ""
        s.stdinchi = await inchi ?? ""
        s.stdinchikey = (await key ?? "").replacingOccurrences(of: "InChIKey=", with: "")
        s.formula = await formula ?? ""
        s.mw = await mw ?? ""
        s.names = (await names ?? "").split(separator: "\n").map(String.init)
        if s.smiles.isEmpty && s.stdinchikey.isEmpty { throw WebServiceError.notFound }
        return s
    }
}

// MARK: - UniChem: https://www.ebi.ac.uk/unichem/api/docs

enum UniChem {
    static let base = "https://www.ebi.ac.uk/unichem/api/v1"

    struct Source: Decodable, Identifiable, Hashable {
        let sourceID: Int
        let compoundId: String
        let shortName: String
        let longName: String?
        let url: String?
        var id: String { "\(sourceID)/\(compoundId)" }

        enum CodingKeys: String, CodingKey {
            case sourceID = "id", compoundId, shortName, longName, url
        }
    }
    struct Compound: Decodable { let sources: [Source]; let standardInchiKey: String?; let uci: Int? }
    struct Response: Decodable { let compounds: [Compound]?; let response: String?; let totalCompounds: JSONValue? }
    struct Request: Encodable { let type: String; let compound: String }

    enum QueryType: String, CaseIterable, Identifiable {
        case inchikey, inchi, sourceID = "sourceID"
        var id: String { rawValue }
    }

    /// Sources containing the compound. `type` is "inchikey", "inchi" or "uci".
    static func sources(type: String, compound: String) async throws -> [Source] {
        let response: Response = try await WebService.postJSON(
            try WebService.url(base, path: ["compounds"]), body: Request(type: type, compound: compound))
        var seen = Set<String>()
        let sources = (response.compounds ?? []).flatMap(\.sources).filter { seen.insert($0.id).inserted }
        if sources.isEmpty { throw WebServiceError.notFound }
        return sources.sorted { ($0.longName ?? $0.shortName).localizedCaseInsensitiveCompare($1.longName ?? $1.shortName) == .orderedAscending }
    }
}

// MARK: - ChEMBL: https://www.ebi.ac.uk/chembl/api/data/docs

enum ChEMBL {
    static let base = "https://www.ebi.ac.uk/chembl/api/data"

    struct Molecule: Decodable, Identifiable, Hashable {
        struct Structures: Decodable, Hashable {
            let canonical_smiles: String?
            let standard_inchi_key: String?
        }
        struct Properties: Decodable, Hashable {
            let full_mwt: String?
            let alogp: String?
            let psa: String?
            let hba: Int?
            let hbd: Int?
            let num_ro5_violations: Int?
            let full_molformula: String?
            let qed_weighted: String?
        }
        let molecule_chembl_id: String
        let pref_name: String?
        let max_phase: JSONValue?
        let molecule_structures: Structures?
        let molecule_properties: Properties?
        let similarity: String?

        var id: String { molecule_chembl_id }
        var smiles: String { molecule_structures?.canonical_smiles ?? "" }
        var name: String { pref_name ?? "" }
        var phase: String { max_phase?.stringValue ?? "" }
        var pageURL: URL? { URL(string: "https://www.ebi.ac.uk/chembl/explore/compound/\(molecule_chembl_id)") }
    }
    struct MoleculeList: Decodable { let molecules: [Molecule] }

    struct Activity: Decodable, Identifiable, Hashable {
        let activity_id: Int
        let target_pref_name: String?
        let target_organism: String?
        let standard_type: String?
        let standard_relation: String?
        let standard_value: String?
        let standard_units: String?
        let pchembl_value: String?
        var id: Int { activity_id }
    }
    struct ActivityList: Decodable { let activities: [Activity] }

    enum Mode: String, CaseIterable, Identifiable {
        case name = "Name / synonym", inchikey = "InChIKey", chemblID = "ChEMBL ID"
        case similarity = "Similarity (SMILES)", substructure = "Substructure (SMILES)"
        var id: String { rawValue }
    }

    static func search(_ query: String, mode: Mode, similarity: Int = 70, limit: Int = 50) async throws -> [Molecule] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let url: URL
        switch mode {
        case .name:
            url = try WebService.url(base, path: ["molecule", "search.json"], query: ["q": q, "limit": "\(limit)"])
        case .inchikey:
            url = try WebService.url(base, path: ["molecule.json"],
                                     query: ["molecule_structures__standard_inchi_key": q, "limit": "\(limit)"])
        case .chemblID:
            url = try WebService.url(base, path: ["molecule.json"],
                                     query: ["molecule_chembl_id": q.uppercased(), "limit": "\(limit)"])
        case .similarity:
            url = try WebService.url(base, path: ["similarity", q, "\(similarity).json"], query: ["limit": "\(limit)"])
        case .substructure:
            url = try WebService.url(base, path: ["substructure", "\(q).json"], query: ["limit": "\(limit)"])
        }
        let list: MoleculeList = try await WebService.getJSON(url)
        if list.molecules.isEmpty { throw WebServiceError.notFound }
        return list.molecules
    }

    static func imageURL(_ chemblID: String) -> URL? { try? WebService.url(base, path: ["image", chemblID + ".svg"]) }

    static func activities(_ chemblID: String, limit: Int = 50) async throws -> [Activity] {
        let url = try WebService.url(base, path: ["activity.json"],
                                     query: ["molecule_chembl_id": chemblID, "limit": "\(limit)",
                                             "order_by": "-pchembl_value"])
        let list: ActivityList = try await WebService.getJSON(url)
        return list.activities
    }
}

// MARK: - RCSB PDB: https://www.rcsb.org/docs/programmatic-access/web-apis-overview

enum RCSB {
    static let searchURL = URL(string: "https://search.rcsb.org/rcsbsearch/v2/query")!
    static let dataBase = "https://data.rcsb.org/rest/v1/core"

    enum Mode: String, CaseIterable, Identifiable {
        case keyword = "Keyword", entryID = "PDB ID", chemical = "Chemical (SMILES/InChI)"
        var id: String { rawValue }
    }

    static let matchTypes = ["graph-relaxed", "graph-relaxed-stereo", "graph-strict", "fingerprint-similarity",
                             "sub-struct-graph-relaxed", "sub-struct-graph-relaxed-stereo", "sub-struct-graph-strict"]

    struct SearchResult: Decodable {
        struct Hit: Decodable { let identifier: String; let score: Double? }
        let total_count: Int?
        let result_set: [Hit]?
    }

    /// The search request body for the RCSB Search API v2.
    static func searchBody(query: String, mode: Mode, matchType: String, rows: Int) -> [String: Any] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let terminal: [String: Any]
        switch mode {
        case .keyword, .entryID:
            terminal = ["type": "terminal", "service": "full_text", "parameters": ["value": q]]
        case .chemical:
            terminal = ["type": "terminal", "service": "chemical",
                        "parameters": ["value": q, "type": "descriptor",
                                       "descriptor_type": q.hasPrefix("InChI=") ? "InChI" : "SMILES",
                                       "match_type": matchType]]
        }
        return ["query": terminal, "return_type": "entry",
                "request_options": ["paginate": ["start": 0, "rows": rows],
                                    "results_content_type": ["experimental"],
                                    "sort": [["sort_by": "score", "direction": "desc"]]]]
    }

    /// Entry IDs matching the query (most relevant first) and the total count.
    static func search(_ query: String, mode: Mode, matchType: String = "graph-relaxed", rows: Int = 25) async throws -> (ids: [String], total: Int) {
        if mode == .entryID {
            let id = query.trimmingCharacters(in: .whitespaces).uppercased()
            return ([id], 1)
        }
        var request = URLRequest(url: searchURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: searchBody(query: query, mode: mode, matchType: matchType, rows: rows))
        let data = try await WebService.data(for: request)
        if data.isEmpty { throw WebServiceError.notFound }                 // HTTP 204 = no hits
        let result: SearchResult = try WebService.decode(data)
        let ids = (result.result_set ?? []).map(\.identifier)
        if ids.isEmpty { throw WebServiceError.notFound }
        return (ids, result.total_count ?? ids.count)
    }

    struct Entry: Decodable, Identifiable, Hashable {
        struct Struct: Decodable, Hashable { let title: String? }
        struct Info: Decodable, Hashable {
            let resolution_combined: [Double]?
            let experimental_method: String?
            let deposited_atom_count: Int?
            let molecular_weight: Double?
        }
        struct Accession: Decodable, Hashable { let initial_release_date: String? }
        let rcsb_id: String
        let `struct`: Struct?
        let rcsb_entry_info: Info?
        let rcsb_accession_info: Accession?

        var id: String { rcsb_id }
        var title: String { self.struct?.title ?? "" }
        var method: String { rcsb_entry_info?.experimental_method ?? "" }
        var resolution: String { rcsb_entry_info?.resolution_combined?.first.map { String(format: "%.2f Å", $0) } ?? "" }
        var released: String { String((rcsb_accession_info?.initial_release_date ?? "").prefix(10)) }
        var pageURL: URL? { URL(string: "https://www.rcsb.org/structure/\(rcsb_id)") }
    }

    static func entry(_ id: String) async throws -> Entry {
        try await WebService.getJSON(try WebService.url(dataBase, path: ["entry", id]))
    }

    static func entries(_ ids: [String]) async -> [Entry] {
        await withTaskGroup(of: (Int, Entry?).self) { group in
            for (i, id) in ids.enumerated() { group.addTask { (i, try? await entry(id)) } }
            var out: [(Int, Entry)] = []
            for await (i, e) in group { if let e { out.append((i, e)) } }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    /// Structure images on the RCSB CDN (pattern used by rcsb.org since 2026):
    /// the biological assembly first, then the deposited model.
    static func imageURLs(_ id: String) -> [URL] {
        let lower = id.lowercased()
        guard lower.count == 4 else { return [] }
        return ["assembly-1", "model-1"].compactMap {
            URL(string: "https://cdn.rcsb.org/images/structures/pdb/\(lower)_\($0).jpeg")
        }
    }

    static func fileURL(_ id: String, format: String) -> URL? {
        URL(string: "https://files.rcsb.org/download/\(id.uppercased()).\(format)")
    }

    /// Coordinates of an entry: PDB format, or mmCIF when there is no PDB file (large structures).
    static func coordinates(_ id: String) async throws -> Coordinates {
        guard let pdb = fileURL(id, format: "pdb"), let cif = fileURL(id, format: "cif") else { throw WebServiceError.badURL }
        do { return Coordinates(text: try await WebService.getText(pdb), format: "pdb") }
        catch WebServiceError.notFound { return Coordinates(text: try await WebService.getText(cif), format: "cif") }
    }

    struct Coordinates: Sendable { let text: String; let format: String }

    // MARK: Ligands (GraphQL: https://data.rcsb.org/graphql)

    /// One copy of a ligand in the deposited structure, in the numbering used by its files.
    struct LigandCopy: Identifiable, Hashable, Comparable {
        let chain: String
        let residue: Int
        var id: String { "\(chain)/\(residue)" }
        var label: String { "Chain \(chain), residue \(residue)" }

        /// By chain (A … Z, then AA, AB …), then residue number.
        static func < (a: LigandCopy, b: LigandCopy) -> Bool {
            (a.chain.count, a.chain, a.residue) < (b.chain.count, b.chain, b.residue)
        }
    }

    struct Ligand: Identifiable, Hashable {
        /// Ligands come first, then buffers and other additives, then single-atom ions.
        enum Kind: Int { case ligand, additive, ion }
        let id: String              // chemical component ID, e.g. "STI"
        let name: String
        let formula: String
        let weight: Double?
        let smiles: String
        let inchiKey: String
        let copies: [LigandCopy]
        let kind: Kind

        /// RCSB's 2D drawing.
        var imageURL: URL? { URL(string: "https://cdn.rcsb.org/images/ccd/unlabeled/\(id.uppercased()).svg") }
        var label: String {
            switch kind {
            case .ligand: return id
            case .additive: return id + " (additive)"
            case .ion: return id + " (ion)"
            }
        }
    }

    /// Buffers, cryoprotectants and other crystallisation additives.
    static let additives: Set<String> = [
        "HOH", "DOD", "SO4", "PO4", "GOL", "EDO", "PEG", "PGE", "PG4", "1PE", "P6G", "2PE", "ACT",
        "ACE", "DMS", "MPD", "MRD", "TRS", "EPE", "MES", "BME", "FMT", "IMD", "CIT", "FLC", "TAR",
        "MLI", "NO3", "SCN", "AZI", "IPA", "EOH", "MOH", "BU3", "PEO", "CO3", "NH4", "OXL", "IOD",
        "BR", "CL", "F", "NA", "K", "LI", "CS", "RB", "UNX", "UNL", "DTT", "BOG", "LDA", "HEZ",
        "CAC", "BCT", "PGO", "PGR", "15P", "12P", "PE4", "P33", "SIN", "MLA", "POP", "PPV"]

    static func ligandKind(_ id: String, formula: String) -> Ligand.Kind {
        if formula.range(of: "^[A-Z][a-z]?$", options: .regularExpression) != nil { return .ion }
        return additives.contains(id) ? .additive : .ligand
    }

    private struct LigandQuery: Encodable {
        struct Variables: Encodable { let id: String }
        let query = """
        query($id:String!){entry(entry_id:$id){nonpolymer_entities{
          pdbx_entity_nonpoly{comp_id name}
          nonpolymer_comp{chem_comp{formula formula_weight} rcsb_chem_comp_descriptor{SMILES SMILES_stereo InChIKey}}
          nonpolymer_entity_instances{rcsb_nonpolymer_entity_instance_container_identifiers{auth_asym_id auth_seq_id}}}}}
        """
        let variables: Variables
    }

    struct LigandResponse: Decodable {
        struct Payload: Decodable { let entry: Entry? }
        struct Entry: Decodable { let nonpolymer_entities: [Entity]? }
        struct Entity: Decodable {
            struct Nonpoly: Decodable { let comp_id: String?; let name: String? }
            struct Comp: Decodable {
                struct Chem: Decodable { let formula: String?; let formula_weight: Double? }
                struct Descriptor: Decodable { let SMILES: String?; let SMILES_stereo: String?; let InChIKey: String? }
                let chem_comp: Chem?
                let rcsb_chem_comp_descriptor: Descriptor?
            }
            struct Instance: Decodable {
                struct Identifiers: Decodable { let auth_asym_id: String?; let auth_seq_id: String? }
                let rcsb_nonpolymer_entity_instance_container_identifiers: Identifiers?
            }
            let pdbx_entity_nonpoly: Nonpoly?
            let nonpolymer_comp: Comp?
            let nonpolymer_entity_instances: [Instance]?
        }
        let data: Payload?

        var ligands: [Ligand] {
            let all = (data?.entry?.nonpolymer_entities ?? []).compactMap { e -> Ligand? in
                guard let id = e.pdbx_entity_nonpoly?.comp_id, !id.isEmpty else { return nil }
                let chem = e.nonpolymer_comp?.chem_comp, d = e.nonpolymer_comp?.rcsb_chem_comp_descriptor
                // RCSB marks italics as ~{N}.
                let name = (e.pdbx_entity_nonpoly?.name ?? "")
                    .replacingOccurrences(of: #"~\{([^}]*)\}"#, with: "$1", options: .regularExpression)
                let copies = (e.nonpolymer_entity_instances ?? []).compactMap { i -> LigandCopy? in
                    guard let c = i.rcsb_nonpolymer_entity_instance_container_identifiers,
                          let chain = c.auth_asym_id, let residue = c.auth_seq_id.flatMap({ Int($0) }) else { return nil }
                    return LigandCopy(chain: chain, residue: residue)
                }.sorted()                  // RCSB's order varies between requests
                return Ligand(id: id, name: name, formula: chem?.formula ?? "", weight: chem?.formula_weight,
                              smiles: d?.SMILES_stereo ?? d?.SMILES ?? "", inchiKey: d?.InChIKey ?? "",
                              copies: copies, kind: RCSB.ligandKind(id, formula: chem?.formula ?? ""))
            }
            // Stable within each kind: keeps RCSB's order.
            return [Ligand.Kind.ligand, .additive, .ion].flatMap { k in all.filter { $0.kind == k } }
        }
    }

    /// RCSB's 2D drawing as an SVG element.
    static func ligandDrawing(_ ligand: Ligand) async throws -> String {
        guard let url = ligand.imageURL else { throw WebServiceError.badURL }
        let text = try await WebService.getText(url)
        guard let start = text.range(of: "<svg") else { throw WebServiceError.notFound }
        return String(text[start.lowerBound...])
    }

    static func ligands(_ id: String) async throws -> [Ligand] {
        guard let url = URL(string: "https://data.rcsb.org/graphql") else { throw WebServiceError.badURL }
        let response: LigandResponse = try await WebService.postJSON(url, body: LigandQuery(variables: .init(id: id)))
        return response.ligands
    }
}

/// Local helpers that turn a structure into identifiers with obabel.
enum LocalIdentifiers {
    static func inchiKey(fromSmiles smiles: String) async throws -> String {
        let out = try await OpenBabel.runChecked(["-:" + smiles, "-oinchikey"]).output
        let key = out.split(separator: "\n").first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
        guard key.count == 27 else { throw WebServiceError.notFound }
        return key
    }

    static func looksLikeInChIKey(_ s: String) -> Bool {
        s.range(of: #"^[A-Z]{14}-[A-Z]{10}-[A-Z]$"#, options: .regularExpression) != nil
    }
}
