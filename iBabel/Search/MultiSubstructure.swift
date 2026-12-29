//
//  MultiSubstructure.swift
//  iBabel
//
//  Multi-substructure search: every pattern in a query file is searched for in one pass over the
//  database, and each molecule that contains any of them is written once with the descriptions of
//  the patterns it matched.
//
//  The patterns are combined into one recursive SMARTS, "[$(a),$(b),…]", which matches a molecule
//  if any pattern does, so the whole database is parsed once instead of once per pattern. Records
//  are read in parallel batches and passed to Open Babel through stdin with their number as the
//  title, so the matches can be traced back to the records. Only the molecules that pass that
//  screen are then tested against each pattern on its own, to say which ones they contain.
//

import Foundation

enum MultiSubstructure {

    // MARK: Field names

    static let matchesField = "Matched_substructures"
    static let smartsField = "Matching_SMARTS"
    static let countField = "Substructures_matched"
    static let fieldNames = [matchesField, smartsField, countField]

    // MARK: Patterns

    struct Pattern: Sendable, Equatable {
        var smarts: String
        var description: String
    }

    struct Hit: Sendable {
        var record: Int
        var title: String
        /// The patterns this molecule contains, in the order of the query file.
        var patterns: [Pattern]
        var descriptions: String { patterns.map(\.description).joined(separator: ",") }
        var smarts: String { patterns.map(\.smarts).joined(separator: ",") }
    }

    struct Outcome: Sendable {
        var hits: [Hit] = []
        var previewHits: [Hit] = []
        var patterns = 0
        var databaseRecords = 0
        var screened = 0
        var written = 0
        var searchSeconds = 0.0
        var writeSeconds = 0.0
        var oneScreen = true            // false when each pattern had to be searched separately
        var previewFile: URL?
    }

    struct Options: Sendable {
        var queryFile: URL
        var database: URL
        var sdf: Bool
        var output: URL?
        var obabel: URL
        var workers = max(1, ProcessInfo.processInfo.activeProcessorCount - 2)
        var batch = 2_000
        var previewLimit = 2000
    }

    enum SubstructureError: LocalizedError {
        case noPatterns(String)
        case noHits
        var errorDescription: String? {
            switch self {
            case .noPatterns(let p):
                return "No SMARTS patterns could be read from \(p). Each line should hold a SMARTS "
                     + "pattern and, after a tab or comma, its description."
            case .noHits: return "No molecule contains any of the patterns."
            }
        }
    }

    static let headerWords: Set<String> = ["smarts", "smiles", "smi", "structure", "pattern", "query"]

    /// The patterns of a query file: a line each of "SMARTS<tab>description" (commas are allowed
    /// instead of tabs, and fields may be quoted), or every molecule of an SD file.
    static func patterns(from url: URL, obabel: URL) async throws -> [Pattern] {
        let ext = url.pathExtension.lowercased()
        var lines: [String]
        if ["sdf", "sd", "mol", "mdl"].contains(ext) {
            // Each molecule of a structure file is a query: its SMILES is the pattern.
            let r = try await ProcessRunner.run(obabel, [url.path, "-osmi"])
            lines = String(utf8OrLatin1: r.stdout).split(separator: "\n").map(String.init)
        } else {
            // Split on any line end: in Swift "\r\n" is one Character, so splitting a Windows
            // file on "\n" alone would give one long line.
            lines = String(utf8OrLatin1: try Data(contentsOf: url))
                .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        }
        var out: [Pattern] = []
        for (i, raw) in lines.enumerated() {
            let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            let fields = (line.contains("\t") ? line.split(separator: "\t", omittingEmptySubsequences: false)
                                              : line.split(separator: ",", omittingEmptySubsequences: false))
                .map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
            guard let smarts = fields.first, !smarts.isEmpty else { continue }
            if i == 0 && headerWords.contains(smarts.lowercased()) { continue }
            let description = fields.count > 1 && !fields[1].isEmpty ? fields[1] : smarts
            out.append(Pattern(smarts: smarts, description: description))
        }
        guard !out.isEmpty else { throw SubstructureError.noPatterns(url.lastPathComponent) }
        return out
    }

    /// One SMARTS that matches a molecule if any of `patterns` does, or nil if they can't be
    /// combined (a pattern in several parts, or one that doesn't start with an atom).
    static func combined(_ patterns: [Pattern]) -> String? {
        for p in patterns {
            let s = p.smarts
            guard !s.isEmpty, !s.contains("."), let first = s.first, !"-=#:~/\\@+".contains(first) else { return nil }
        }
        return "[" + patterns.map { "$(" + $0.smarts + ")" }.joined(separator: ",") + "]"
    }

    /// Whether obabel reads `smarts` (checked on one small molecule before the real search).
    static func isUsable(_ smarts: String, obabel: URL) async -> Bool {
        guard let r = try? await ProcessRunner.run(obabel, ["-:C", "-osmi", "-s", smarts]) else { return false }
        let message = String(utf8OrLatin1: r.stderr).lowercased()
        return r.succeeded && !message.contains("smarts") && !message.contains("cannot")
    }

    // MARK: The search

    static func run(_ o: Options,
                    isCancelled: @escaping @Sendable () -> Bool = { false },
                    progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Outcome {
        var outcome = Outcome()
        let patterns = try await patterns(from: o.queryFile, obabel: o.obabel)
        outcome.patterns = patterns.count

        // One screening pass if the patterns can be combined, otherwise one pass per pattern.
        var screens: [String] = patterns.map(\.smarts)
        if let one = combined(patterns), await isUsable(one, obabel: o.obabel) {
            screens = [one]
        } else {
            outcome.oneScreen = false
        }

        let ends = try await RandomSelection.indexRecords(o.database, sdf: o.sdf) { _ in }
        outcome.databaseRecords = ends.count
        guard !ends.isEmpty else { throw SubstructureError.noHits }
        let reader = try RandomSelection.RecordReader(url: o.database, ends: ends,
                                                      latin1File: (try? FileScanner.isLatin1(o.database)) ?? false)
        let searchStart = Date()

        // 1. Screen every record.
        var matched: [Int: Set<Int>] = [:]          // record -> indices of patterns known to match
        // The screen is nearly all of the work, so it fills most of the progress.
        let screened = try await search(screens, over: Array(0 ..< ends.count), reader: reader, options: o,
                                        isCancelled: isCancelled, progress: { progress($0 * 0.9) })
        for (record, hits) in screened { matched[record] = outcome.oneScreen ? [] : hits }
        outcome.screened = screened.count
        if isCancelled() { throw CancellationError() }

        // 2. Say which patterns the molecules that passed contain.
        if outcome.oneScreen && !matched.isEmpty {
            let candidates = matched.keys.sorted()
            let found = try await search(patterns.map(\.smarts), over: candidates, reader: reader, options: o,
                                         isCancelled: isCancelled, progress: { progress(0.9 + $0 * 0.1) })
            for (record, hits) in found { matched[record] = hits }
        }
        outcome.searchSeconds = Date().timeIntervalSince(searchStart)
        if isCancelled() { throw CancellationError() }

        outcome.hits = matched.keys.sorted().compactMap { record in
            let indices = matched[record]!.sorted()
            guard !indices.isEmpty else { return nil }      // the screen matched but no pattern did
            let text = reader.text(record).text
            let title = o.sdf ? RandomSelection.sdTitle(text) : RandomSelection.smilesTitle(text)
            return Hit(record: record, title: title, patterns: indices.map { patterns[$0] })
        }
        guard !outcome.hits.isEmpty else { throw SubstructureError.noHits }

        // 3. Write the hits, keeping each record's own bytes, line ends and encoding.
        let writeStart = Date()
        if let output = o.output {
            outcome.written = try write(outcome.hits, reader: reader, sdf: o.sdf, to: output, isCancelled: isCancelled)
        }
        outcome.previewHits = Array(outcome.hits.prefix(o.previewLimit))
        let preview = TempFiles.url("multi-substructure-preview." + (o.sdf ? "sdf" : "smi"))
        _ = try write(outcome.previewHits, reader: reader, sdf: o.sdf, to: preview, isCancelled: isCancelled)
        outcome.previewFile = preview
        outcome.writeSeconds = Date().timeIntervalSince(writeStart)
        return outcome
    }

    /// For each record of `records`, which of `smarts` it contains. Each batch of records is
    /// matched against each pattern as a job of its own, so every core has work even when there
    /// are few records left or only one pattern.
    private static func search(_ smarts: [String], over records: [Int],
                               reader: RandomSelection.RecordReader, options o: Options,
                               isCancelled: @escaping @Sendable () -> Bool,
                               progress: @escaping @Sendable (Double) -> Void) async throws -> [Int: Set<Int>] {
        var found: [Int: Set<Int>] = [:]
        guard !records.isEmpty, !smarts.isEmpty else { return [:] }
        // Enough batches to keep every worker busy, without making the obabel runs too short.
        let size = max(100, min(o.batch, records.count * smarts.count / max(1, o.workers)))
        let batches = stride(from: 0, to: records.count, by: size).map {
            Array(records[$0 ..< min(records.count, $0 + size)])
        }
        let jobs = batches.indices.flatMap { b in smarts.indices.map { (batch: b, pattern: $0) } }
        var next = 0, done = 0
        try await withThrowingTaskGroup(of: (Int, Set<Int>).self) { group in
            func launch() {
                guard next < jobs.count else { return }
                let job = jobs[next]
                next += 1
                group.addTask {
                    if isCancelled() { return (job.pattern, []) }
                    let items = batches[job.batch].map { (slot: $0, text: reader.text($0).text) }
                    return (job.pattern, try await matching(smarts[job.pattern], items: items,
                                                           sdf: o.sdf, obabel: o.obabel))
                }
            }
            for _ in 0 ..< o.workers { launch() }
            while let (pattern, slots) = try await group.next() {
                for slot in slots { found[slot, default: []].insert(pattern) }
                done += 1
                progress(Double(done) / Double(jobs.count))
                try Task.checkCancellation()
                launch()
            }
        }
        return found
    }

    /// The slots of `items` whose record contains `smarts`.
    static func matching(_ smarts: String, items: [(slot: Int, text: String)], sdf: Bool,
                         obabel: URL) async throws -> Set<Int> {
        let args = [sdf ? "-isdf" : "-ismi", "-", "-e", "-otxt", "-s", smarts]
        var slots = Set<Int>()
        var pending = items
        while !pending.isEmpty {
            try Task.checkCancellation()
            var input = ""
            for (slot, text) in pending {
                input += sdf ? RandomSelection.withTitle(text, String(slot))
                             : RandomSelection.smilesWithTitle(text, String(slot))
            }
            let result = try await ProcessRunner.run(obabel, args, stdin: Data(input.utf8))
            try Task.checkCancellation()
            let position = Dictionary(uniqueKeysWithValues: pending.enumerated().map { ($1.slot, $0) })
            var lastSeenPosition = -1
            for line in result.output.split(separator: "\n") {
                guard let first = line.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\r" }).first,
                      let slot = Int(first), let pos = position[slot] else { continue }
                slots.insert(slot)
                lastSeenPosition = max(lastSeenPosition, pos)
            }
            // A record obabel chokes on stops the run; skip it and carry on with the rest.
            guard result.crashed || !result.succeeded, lastSeenPosition + 1 < pending.count else { break }
            pending = Array(pending[(lastSeenPosition + 2)...])
        }
        return slots
    }

    /// Writes the hit records with the matched descriptions added.
    static func write(_ hits: [Hit], reader: RandomSelection.RecordReader, sdf: Bool, to output: URL,
                      isCancelled: @escaping @Sendable () -> Bool = { false }) throws -> Int {
        let partial = output.appendingPathExtension("partial")
        FileManager.default.createFile(atPath: partial.path, contents: nil)
        guard let handle = FileHandle(forWritingAtPath: partial.path) else {
            throw FileScanner.ScanError.cannotOpen(partial.path)
        }
        var written = 0
        var buffer = Data()
        for hit in hits {
            if isCancelled() {
                try? handle.close(); try? FileManager.default.removeItem(at: partial); throw CancellationError()
            }
            let source = reader.text(hit.record)
            guard !source.text.isEmpty else { continue }
            buffer += source.data(withFields(of: hit, added: source.text, sdf: sdf))
            written += 1
            if buffer.count > 4_000_000 { handle.write(buffer); buffer.removeAll(keepingCapacity: true) }
        }
        if !buffer.isEmpty { handle.write(buffer) }
        try handle.close()
        _ = try? FileManager.default.removeItem(at: output)
        try FileManager.default.moveItem(at: partial, to: output)
        return written
    }

    /// The record text with the new fields (SD) or the descriptions added to the title (SMILES).
    static func withFields(of hit: Hit, added record: String, sdf: Bool) -> String {
        let fields = [(matchesField, hit.descriptions),
                      (smartsField, hit.smarts),
                      (countField, "\(hit.patterns.count)")]
        if sdf { return RandomSelection.addingFields(fields, to: record) }
        return RandomSelection.addingToSmilesTitle([hit.descriptions], to: record)
    }
}
