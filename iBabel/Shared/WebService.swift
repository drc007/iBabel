//
//  WebService.swift
//  iBabel
//
//  Shared async HTTP helpers for the online services (PubChem, CIR, UniChem, ChEMBL, RCSB).
//

import Foundation

enum WebServiceError: LocalizedError {
    case notFound
    case http(Int, String)
    case badURL
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .notFound: return "Nothing was found."
        case .http(let code, let body):
            let detail = body.trimmingCharacters(in: .whitespacesAndNewlines)
            if detail.isEmpty || detail.hasPrefix("<") {
                return "The server returned HTTP \(code)" + (code >= 500 ? " (the service may be down; try again later)." : ".")
            }
            return "The server returned HTTP \(code): \(detail.prefix(300))"
        case .badURL: return "Could not build the request URL."
        case .decoding(let what): return "Unexpected response from the server (\(what))."
        }
    }
}

enum WebService {
    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.httpAdditionalHeaders = ["User-Agent": "iBabel/6 (macOS)"]
        return URLSession(configuration: config)
    }()

    /// Characters allowed inside one path segment (so "/", "#", "?" and "%" get encoded).
    static let segmentAllowed: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/#?%;")
        return set
    }()

    static func url(_ base: String, path: [String], query: [String: String] = [:]) throws -> URL {
        let encoded = path.map { $0.addingPercentEncoding(withAllowedCharacters: segmentAllowed) ?? $0 }
        guard var comps = URLComponents(string: base + "/" + encoded.joined(separator: "/")) else {
            throw WebServiceError.badURL
        }
        if !query.isEmpty { comps.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        // URLComponents leaves "+" alone, but servers read it as a space.
        comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = comps.url else { throw WebServiceError.badURL }
        return url
    }

    static func data(for request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 404 { throw WebServiceError.notFound }
            if http.statusCode == 204 { return Data() }
            guard (200..<300).contains(http.statusCode) else {
                throw WebServiceError.http(http.statusCode, String(decoding: data.prefix(2000), as: UTF8.self))
            }
        }
        return data
    }

    static func getText(_ url: URL) async throws -> String {
        String(decoding: try await data(for: URLRequest(url: url)), as: UTF8.self)
    }

    static func getData(_ url: URL) async throws -> Data { try await data(for: URLRequest(url: url)) }

    static func getJSON<T: Decodable>(_ url: URL, as type: T.Type = T.self) async throws -> T {
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try decode(try await data(for: request))
    }

    static func postJSON<T: Decodable, B: Encodable>(_ url: URL, body: B, as type: T.Type = T.self) async throws -> T {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(body)
        let data = try await data(for: request)
        if data.isEmpty { throw WebServiceError.notFound }
        return try decode(data)
    }

    static func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw WebServiceError.decoding(String(describing: T.self)) }
    }
}

/// A loosely typed JSON value, for responses whose fields vary.
enum JSONValue: Decodable, Hashable {
    case string(String), number(Double), bool(Bool), object([String: JSONValue]), array([JSONValue]), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    var stringValue: String? {
        switch self {
        case .string(let s): return s
        case .number(let n): return n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { return o[key] }
        return nil
    }
}
