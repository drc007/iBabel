//
//  PubChem.swift
//  iBabel
//
//  Minimal PubChem PUG REST client.
//

import Foundation

enum PubChem {
    static let base = "https://pubchem.ncbi.nlm.nih.gov/rest/pug"

    struct PropertyResponse: Decodable {
        struct Table: Decodable { let Properties: [[String: JSONValue]] }
        let PropertyTable: Table
    }

    /// SMILES for a compound name (or other identifier PubChem resolves by name).
    static func smiles(forName name: String) async throws -> String {
        let props = try await properties(namespace: "name", identifier: name, ["SMILES"])
        guard let s = props.first?["SMILES"]?.stringValue, !s.isEmpty else { throw WebServiceError.notFound }
        return s
    }

    /// Selected properties for an identifier in a namespace (name, smiles, inchikey, cid).
    static func properties(namespace: String, identifier: String, _ names: [String]) async throws -> [[String: JSONValue]] {
        let url = try WebService.url(base, path: ["compound", namespace, identifier, "property", names.joined(separator: ","), "JSON"])
        let response: PropertyResponse = try await WebService.getJSON(url)
        return response.PropertyTable.Properties
    }

    static func imageURL(namespace: String, identifier: String) -> URL? {
        try? WebService.url(base, path: ["compound", namespace, identifier, "PNG"])
    }

    static func sdf3D(namespace: String, identifier: String) async throws -> String {
        let url = try WebService.url(base, path: ["compound", namespace, identifier, "SDF"], query: ["record_type": "3d"])
        return try await WebService.getText(url)
    }

    static func compoundPage(cid: Int) -> URL? { URL(string: "https://pubchem.ncbi.nlm.nih.gov/compound/\(cid)") }
}
