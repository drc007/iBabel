//
//  MultiSimilarity.swift
//  iBabel
//
//  Multi-structure similarity search: every molecule in a query file is compared with every
//  molecule in a database, natively and on all cores, using the fingerprints already in the
//  fastsearch indexes (see FingerprintIndex).
//
//  Hits are written once each, keeping the record's own bytes, line ends and encoding, with the
//  matching query names and Tanimoto coefficients added as SD fields (or to the title for SMILES).
//

import Foundation

enum MultiSimilarity {

    // MARK: Field names

    static let bestQueryField = "Query_name"
    static let bestScoreField = "Tanimoto"
    static let countField = "Queries_matched"
    static let allQueriesField = "All_query_names"
    static let allScoresField = "All_Tanimoto"
    static let fieldNames = [bestQueryField, bestScoreField, countField, allQueriesField, allScoresField]

    // MARK: Results

    struct Match: Sendable {
        var query: String
        var score: Double
        var text: String { String(format: "%.3f", score) }
    }

    struct Hit: Sendable {
        var record: Int
        var title: String
        /// Every query this record matched, best first.
        var matches: [Match]
        var best: Match { matches[0] }
    }

    struct Outcome: Sendable {
        /// Every hit, in database order (as written to the output file).
        var hits: [Hit] = []
        /// The best hits, highest score first, as shown in the results table.
        var previewHits: [Hit] = []
        var queries = 0
        var databaseRecords = 0
        var pairs = 0
        var written = 0
        var compareSeconds = 0.0
        var writeSeconds = 0.0
        /// A file holding the first hits, for the results preview.
        var previewFile: URL?
    }

    struct Options: Sendable {
        var queryFile: URL
        var queryIndex: URL
        var database: URL
        var databaseIndex: URL
        var sdf: Bool
        var threshold: Double
        var maxPerQuery: Int?
        var output: URL?
        var previewLimit = 2000
    }

    enum MultiError: LocalizedError {
        case noHits
        case badQueryFile(String)
        case unsupportedDatabase(String)
        var errorDescription: String? {
            switch self {
            case .noHits: return "No molecule reached the threshold."
            case .badQueryFile(let p): return "No structures could be read from \(p)."
            case .unsupportedDatabase(let p):
                return "A multi-structure search needs an SD or SMILES file to search; \(p) is neither."
            }
        }
    }

    // MARK: Query files

    static let headerWords: Set<String> = ["structure", "smiles", "smi", "canonical_smiles", "molecule", "mol", "compound"]

    /// A query file obabel can read. Comma-separated files (.csv) are rewritten as a tab-separated
    /// SMILES file in the temp folder, because Open Babel has no CSV reader.
    static func readableQueryFile(_ url: URL) throws -> URL {
        guard isCommaSeparated(url) else { return url }
        let text = String(utf8OrLatin1: try Data(contentsOf: url))
        var out = ""
        // Split on any line end: in Swift "\r\n" is one Character, so splitting a Windows file on
        // "\n" alone would give one long line.
        for (i, line) in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
            let row = line.hasSuffix("\r") ? line.dropLast() : line
            if row.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            let fields = row.split(separator: ",", omittingEmptySubsequences: false)
            // Anything after the SMILES itself (a "|r|" extension, say) would be read as the name.
            guard let structure = fields.first?.trimmingCharacters(in: .whitespaces), !structure.isEmpty,
                  case let smiles = String(structure.prefix { !$0.isWhitespace }), !smiles.isEmpty
            else { continue }
            if i == 0 && headerWords.contains(smiles.lowercased()) { continue }
            let name = fields.count > 1 ? fields[1].trimmingCharacters(in: .whitespaces) : ""
            out += name.isEmpty ? smiles + "\n" : smiles + "\t" + name + "\n"
        }
        guard !out.isEmpty else { throw MultiError.badQueryFile(url.lastPathComponent) }
        let temp = TempFiles.url(url.deletingPathExtension().lastPathComponent + "-queries.smi")
        try Data(out.utf8).write(to: temp)
        return temp
    }

    /// True for a file whose first lines are comma separated rather than a structure format.
    static func isCommaSeparated(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        guard ext == "csv" || ext == "txt" || ext == "tsv" || ext.isEmpty else { return false }
        guard let handle = try? FileHandle(forReadingFrom: url),
              let head = try? handle.read(upToCount: 4096) else { return false }
        try? handle.close()
        let text = String(utf8OrLatin1: head)
        guard let first = text.split(separator: "\n").first else { return false }
        return first.contains(",") && !first.contains("\t")
    }

    // MARK: Records

    /// Reads whole records from a structure file by byte offset (as held in a .fs index).
    final class RecordSlicer: @unchecked Sendable {
        private let fd: Int32
        private let size: Int
        let sdf: Bool
        let latin1: Bool

        init(url: URL, sdf: Bool) throws {
            fd = open(url.path, O_RDONLY)
            guard fd >= 0 else { throw FileScanner.ScanError.cannotOpen(url.path) }
            self.sdf = sdf
            size = RandomSelection.fileSize(url)
            latin1 = (try? FileScanner.isLatin1(url)) ?? false
        }
        deinit { close(fd) }

        /// The bytes of the record starting at `offset`: up to and including the "$$$$" line for SD
        /// files, or the end of the line for SMILES files.
        func record(at offset: Int) -> Data {
            guard offset >= 0, offset < size else { return Data() }
            var out = Data()
            var pos = offset
            let step = sdf ? 65_536 : 4_096
            while pos < size {
                let want = min(step, size - pos)
                var buffer = Data(count: want)
                let got = buffer.withUnsafeMutableBytes { pread(fd, $0.baseAddress, want, off_t(pos)) }
                guard got > 0 else { break }
                buffer.count = got
                let searchFrom = max(0, out.count - 8)
                out += buffer
                if let end = recordEnd(in: out, from: searchFrom) { return out.prefix(end) }
                pos += got
            }
            return out
        }

        func text(at offset: Int) -> RecordText { RecordText(record(at: offset), latin1File: latin1) }

        /// The title of the record at `offset` (an SD file's first line, or a SMILES line's name).
        func title(at offset: Int) -> String {
            let line = String(utf8OrLatin1: firstLine(at: offset)).trimmingCharacters(in: .whitespaces)
            if sdf { return line }
            let parts = line.split(whereSeparator: { $0 == "\t" || $0 == " " })
            return parts.count > 1 ? parts.dropFirst().joined(separator: " ") : ""
        }

        private func firstLine(at offset: Int) -> Data {
            guard offset >= 0, offset < size else { return Data() }
            let want = min(4096, size - offset)
            var buffer = Data(count: want)
            let got = buffer.withUnsafeMutableBytes { pread(fd, $0.baseAddress, want, off_t(offset)) }
            guard got > 0 else { return Data() }
            buffer.count = got
            if let nl = buffer.firstIndex(of: 0x0A) { buffer = buffer.prefix(upTo: nl) }
            if buffer.last == 0x0D { buffer = buffer.dropLast() }
            return buffer
        }

        /// The end of the first record in `data`, searching from `from`.
        private func recordEnd(in data: Data, from: Int) -> Int? {
            let bytes = [UInt8](data)
            if !sdf {
                guard let nl = bytes[from...].firstIndex(of: 0x0A) else { return nil }
                return nl + 1
            }
            var i = from
            let terminator: [UInt8] = [0x24, 0x24, 0x24, 0x24]      // $$$$
            while i + 4 <= bytes.count {
                if (i == 0 || bytes[i - 1] == 0x0A), Array(bytes[i ..< i + 4]) == terminator {
                    var end = i + 4
                    while end < bytes.count, bytes[end] == 0x0D { end += 1 }
                    if end < bytes.count, bytes[end] == 0x0A { end += 1 }
                    return end
                }
                i += 1
            }
            return nil
        }
    }

    // MARK: The search

    static func run(_ o: Options,
                    isCancelled: @escaping @Sendable () -> Bool = { false },
                    progress: @escaping @Sendable (Double) -> Void = { _ in }) throws -> Outcome {
        var outcome = Outcome()
        let queries = try FingerprintIndex(url: o.queryIndex)
        let database = try FingerprintIndex(url: o.databaseIndex)
        outcome.queries = queries.entries
        outcome.databaseRecords = database.entries

        let compareStart = Date()
        let pairs = try FingerprintIndex.search(queries: queries, database: database,
                                                threshold: o.threshold, maxPerQuery: o.maxPerQuery,
                                                isCancelled: isCancelled, progress: progress)
        outcome.compareSeconds = Date().timeIntervalSince(compareStart)
        outcome.pairs = pairs.count
        if isCancelled() { throw CancellationError() }

        // Query names, read from the query file itself so records obabel skipped cannot shift them.
        let queryReader = try RecordSlicer(url: o.queryFile, sdf: o.queryFile.pathExtension.lowercased() == "sdf"
                                           || o.queryFile.pathExtension.lowercased() == "sd"
                                           || o.queryFile.pathExtension.lowercased() == "mol")
        let names: [String] = (0 ..< queries.entries).map { i in
            let name = queryReader.title(at: queries.offset(of: i)).trimmingCharacters(in: .whitespaces)
            return name.isEmpty ? "Query \(i + 1)" : name
        }

        // One hit per database record, listing every query it matched, best first.
        var byRecord: [Int: [Match]] = [:]
        for p in pairs {
            byRecord[Int(p.record), default: []].append(Match(query: names[Int(p.query)], score: Double(p.score)))
        }
        let reader = try RecordSlicer(url: o.database, sdf: o.sdf)
        outcome.hits = byRecord.keys.sorted().map { record in
            let matches = byRecord[record]!.sorted { ($0.score, $1.query) > ($1.score, $0.query) }
            return Hit(record: record, title: reader.title(at: database.offset(of: record)), matches: matches)
        }
        guard !outcome.hits.isEmpty else { throw MultiError.noHits }
        if isCancelled() { throw CancellationError() }

        // Write the hits, keeping each record's own bytes, line ends and encoding.
        let writeStart = Date()
        if let output = o.output {
            outcome.written = try write(outcome.hits, reader: reader, index: database, to: output, limit: nil,
                                        isCancelled: isCancelled)
        }
        // The table shows the best matches first, so the preview file is written in that order.
        outcome.previewHits = Array(outcome.hits
            .sorted { ($0.best.score, Double(-$1.record)) > ($1.best.score, Double(-$0.record)) }
            .prefix(o.previewLimit))
        let preview = TempFiles.url("multi-similarity-preview." + (o.sdf ? "sdf" : "smi"))
        _ = try write(outcome.previewHits, reader: reader, index: database, to: preview, limit: nil,
                      isCancelled: isCancelled)
        outcome.previewFile = preview
        outcome.writeSeconds = Date().timeIntervalSince(writeStart)
        return outcome
    }

    /// Writes the hit records with the query names and scores added.
    static func write(_ hits: [Hit], reader: RecordSlicer, index: FingerprintIndex, to output: URL,
                      limit: Int?, isCancelled: @escaping @Sendable () -> Bool = { false }) throws -> Int {
        let partial = output.appendingPathExtension("partial")
        FileManager.default.createFile(atPath: partial.path, contents: nil)
        guard let handle = FileHandle(forWritingAtPath: partial.path) else {
            throw FileScanner.ScanError.cannotOpen(partial.path)
        }
        var written = 0
        var buffer = Data()
        for hit in hits.prefix(limit ?? hits.count) {
            if isCancelled() { try? handle.close(); try? FileManager.default.removeItem(at: partial); throw CancellationError() }
            let source = reader.text(at: index.offset(of: hit.record))
            guard !source.text.isEmpty else { continue }
            buffer += source.data(withFields(of: hit, added: source.text, sdf: reader.sdf))
            written += 1
            if buffer.count > 4_000_000 { handle.write(buffer); buffer.removeAll(keepingCapacity: true) }
        }
        if !buffer.isEmpty { handle.write(buffer) }
        try handle.close()
        _ = try? FileManager.default.removeItem(at: output)
        try FileManager.default.moveItem(at: partial, to: output)
        return written
    }

    /// The record text with the new fields (SD) or title values (SMILES).
    static func withFields(of hit: Hit, added record: String, sdf: Bool) -> String {
        let fields = [
            (bestQueryField, hit.best.query),
            (bestScoreField, hit.best.text),
            (countField, "\(hit.matches.count)"),
            (allQueriesField, hit.matches.map(\.query).joined(separator: ",")),
            (allScoresField, hit.matches.map(\.text).joined(separator: ",")),
        ]
        if sdf { return RandomSelection.addingFields(fields, to: record) }
        return RandomSelection.addingToSmilesTitle([hit.best.query, hit.best.text], to: record)
    }
}
