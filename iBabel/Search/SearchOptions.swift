//
//  SearchOptions.swift
//  iBabel
//
//  Builds obabel arguments for substructure, exact and similarity searches,
//  directly on a structure file or through a fastsearch (.fs) index.
//

import Foundation

struct SearchOptions: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case substructure = "Substructure"
        case notMatching = "Not matching"
        case exact = "Exact match"
        case similarityThreshold = "Similarity ≥ Tanimoto"
        case similarityTop = "Most similar N"
        var id: String { rawValue }
        var isSimilarity: Bool { self == .similarityThreshold || self == .similarityTop }
        /// Searches that need a fastsearch index.
        var needsIndex: Bool { isSimilarity || self == .exact }
    }

    var query = ""                  // SMILES/SMARTS, or a path to a query molecule file
    var kind = Kind.substructure
    var tanimoto = "0.7"
    var topN = "20"
    var databasePath = ""           // structure file or .fs index
    var databaseFormat = ""         // "" = from extension
    var fingerprint = "FP2"
    var maxCandidates = ""          // -al#
    var addTanimotoToTitle = false  // -aa in the titles of a saved hits file
    var namesOnly = false           // -otxt

    var databaseIsIndex: Bool {
        URL(fileURLWithPath: databasePath).pathExtension.lowercased() == "fs" || databaseFormat == "fs"
    }

    enum BuildError: LocalizedError, Equatable {
        case noQuery, noDatabase, badThreshold, badTopN, needsIndex
        var errorDescription: String? {
            switch self {
            case .noQuery: return "Enter a query (SMILES/SMARTS) or draw one and press “Use drawn structure”."
            case .noDatabase: return "Choose the file (or .fs index) to search."
            case .badThreshold: return "Enter a Tanimoto threshold between 0 and 1, e.g. 0.7."
            case .badTopN: return "Enter how many of the most similar molecules to return."
            case .needsIndex: return "This search needs a fastsearch index."
            }
        }
    }

    /// Arguments for searching `database` (the .fs index for indexed searches),
    /// writing either to `outputPath` or, if nil, to stdout in `stdoutFormat`.
    /// `tanimotoInTitle` overrides `addTanimotoToTitle` (the results table always asks for the
    /// score so it can show it in its own column).
    func arguments(database: String, outputPath: String?, outputFormat: String = "",
                   stdoutFormat: String = "smi", tanimotoInTitle: Bool? = nil) throws -> [String] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { throw BuildError.noQuery }
        guard !database.isEmpty else { throw BuildError.noDatabase }
        let indexed = URL(fileURLWithPath: database).pathExtension.lowercased() == "fs"
        if kind.needsIndex && !indexed { throw BuildError.needsIndex }

        var a: [String] = []
        if !indexed && !databaseFormat.isEmpty && databaseFormat != "fs" { a.append("-i" + databaseFormat) }
        a.append(database)
        if namesOnly {
            a.append("-otxt")
            if let outputPath, !outputPath.isEmpty { a += ["-O", outputPath] }
        } else if let outputPath, !outputPath.isEmpty {
            if !outputFormat.isEmpty { a.append("-o" + outputFormat) }
            a += ["-O", outputPath]
        } else {
            a.append("-o" + stdoutFormat)
        }

        switch kind {
        case .substructure: a += ["-s", q]
        case .notMatching: a += ["-v", q]
        case .exact: a += ["-s", q, "-ae"]
        case .similarityThreshold:
            guard let t = Double(tanimoto), t > 0, t <= 1 else { throw BuildError.badThreshold }
            a += ["-s", q, "-at" + tanimoto]
        case .similarityTop:
            guard let n = Int(topN), n > 0 else { throw BuildError.badTopN }
            a += ["-s", q, "-at\(n)"]
        }
        if indexed {
            if kind.isSimilarity && (tanimotoInTitle ?? addTanimotoToTitle) { a.append("-aa") }
            if let n = Int(maxCandidates), n > 0 { a.append("-al\(n)") }
        }
        return a
    }

    /// Arguments that build a fastsearch index of the database with the chosen fingerprint.
    func indexArguments(indexPath: String) throws -> [String] {
        guard !databasePath.isEmpty else { throw BuildError.noDatabase }
        var a: [String] = []
        if !databaseFormat.isEmpty { a.append("-i" + databaseFormat) }
        a += [databasePath, "-ofs", "-O", indexPath, "-xf" + fingerprint]
        return a
    }
}

enum FastSearchIndex {
    /// The fingerprint id stored in a .fs index header (16 bytes at offset 12), e.g. "FP2".
    static func fingerprint(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 28), data.count == 28 else { return nil }
        let bytes = data[12..<28].prefix { $0 != 0 }
        let id = String(decoding: bytes, as: UTF8.self)
        return id.isEmpty ? nil : id
    }

    /// The index file iBabel uses for `database` and `fingerprint` when none is given:
    /// "<name>.<FP>.fs" next to the data file (or in the temp folder if that isn't writable).
    static func defaultIndexURL(for database: URL, fingerprint: String) -> URL {
        let name = database.deletingPathExtension().lastPathComponent + "." + fingerprint + ".fs"
        let dir = database.deletingLastPathComponent()
        if FileManager.default.isWritableFile(atPath: dir.path) { return dir.appendingPathComponent(name) }
        return TempFiles.url(name)
    }

    /// True when `index` exists and is newer than `database`.
    static func isCurrent(_ index: URL, for database: URL) -> Bool {
        let fm = FileManager.default
        guard let i = try? fm.attributesOfItem(atPath: index.path)[.modificationDate] as? Date,
              let d = try? fm.attributesOfItem(atPath: database.path)[.modificationDate] as? Date else { return false }
        return i >= d
    }
}
