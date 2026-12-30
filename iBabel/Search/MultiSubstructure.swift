//
//  MultiSubstructure.swift
//  iBabel
//
//  Searching a file with many SMARTS patterns at once, for the Search tab's multi-substructure
//  search and the Tools tab's filter annotation.
//
//  Open Babel matches one pattern per run, so a list of 1,800 filters would mean 1,800 passes over
//  the file. Instead the patterns are combined into recursive SMARTS, "[$(a),$(b),…]", which match
//  a molecule if any of their patterns does. Open Babel's SMARTS parser takes about 8,000
//  characters, so the list becomes a handful of such screens; a pattern that cannot go into one (it
//  is in two parts, or does not start with an atom) becomes a screen of its own.
//
//  Records are read in parallel batches and passed to obabel through stdin with the record number
//  as the title, so matches can be traced back to records; every screen is run on a batch while its
//  text is in memory, so the file is read once however many screens there are. The patterns a
//  molecule contains are then found by halving the screen's pattern list and testing each half,
//  which parses a molecule about 2·log₂(n) times instead of n.
//

import Foundation

enum MultiSubstructure {

    // MARK: Field names

    static let matchesField = "Matched_substructures"
    static let smartsField = "Matching_SMARTS"
    static let countField = "Substructures_matched"
    static let fieldNames = [matchesField, smartsField, countField]
    /// The field the Tools tab's filter annotation writes.
    static let filterField = "Filter_matches"

    /// Open Babel's SMARTS parser takes about 8,192 characters; stay under it.
    static let smartsBudget = 7_900

    // MARK: Patterns and screens

    struct Pattern: Sendable, Equatable {
        var smarts: String
        var description: String
    }

    /// One obabel run: a SMARTS that matches a molecule if any of its patterns does.
    struct Screen: Sendable {
        var smarts: String
        /// Indices into the pattern list.
        var patterns: [Int]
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
        var screens = 0
        var databaseRecords = 0
        var screened = 0
        var written = 0
        var searchSeconds = 0.0
        var screenSeconds = 0.0
        var identifySeconds = 0.0
        var writeSeconds = 0.0
        /// How many molecules each description matched.
        var counts: [String: Int] = [:]
        /// Patterns Open Babel would not read, left out of the search.
        var rejected: [Pattern] = []

        /// What to tell the user about the patterns that were left out, or nil when none were.
        /// Worth saying plainly: a rejected pattern simply never matches, which otherwise looks
        /// like a clean file.
        var rejectedWarning: String? {
            guard !rejected.isEmpty else { return nil }
            let named = rejected.prefix(5).map { $0.description == $0.smarts ? $0.smarts
                                                 : "\($0.description) (\($0.smarts))" }
            let more = rejected.count > named.count ? ", and \(rejected.count - named.count) more" : ""
            return "Open Babel could not read \(rejected.count) "
                 + "pattern\(rejected.count == 1 ? "" : "s"), left out of the search: "
                 + named.joined(separator: ", ") + more
        }
        var previewFile: URL?
    }

    struct Options: Sendable {
        var queryFile: URL
        var database: URL
        var sdf: Bool
        var output: URL?
        var obabel: URL
        /// Write every record, with an empty field where nothing matched, instead of the hits only.
        var annotate = false
        /// The field the matched descriptions go into when annotating.
        var field = filterField
        /// How long a combined SMARTS may be; lower it only in tests.
        var budget = smartsBudget
        var workers = max(1, ProcessInfo.processInfo.activeProcessorCount - 2)
        /// The most records in one obabel run. Long runs amortise the time obabel takes to start
        /// (about 0.17 s), which matters when every batch is run against dozens of screens.
        var batch = 10_000
        var previewLimit = 2000
    }

    enum SubstructureError: LocalizedError {
        case noPatterns(String)
        case allRejected(String)
        case noRecords(String)
        case noHits
        var errorDescription: String? {
            switch self {
            case .noPatterns(let p):
                return "No SMARTS patterns could be read from \(p). Each line should hold a SMARTS "
                     + "pattern and, after a tab or comma, its description. A file whose header "
                     + "names the second column SMARTS is read the other way round, and lines "
                     + "beginning with # are ignored."
            case .allRejected(let p):
                return "Open Babel could not read any of the SMARTS patterns in \(p)."
            case .noRecords(let f): return "\(f) holds no records."
            case .noHits: return "No molecule contains any of the patterns."
            }
        }
    }

    static let headerWords: Set<String> = ["smarts", "smiles", "smi", "structure", "pattern", "query"]

    /// The patterns of a query file: a line each of "SMARTS<tab>description" (commas are allowed
    /// instead of tabs, and fields may be quoted), or every molecule of an SD file.
    ///
    /// A file whose header names the second column as the patterns, such as PAINS lists written as
    /// "Description<tab>SMARTS", is read the other way round. Lines beginning with `#` are comments:
    /// no SMARTS can start with one.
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
        var first = true
        var reversed = false      // the file holds "description<tab>SMARTS"
        for raw in lines {
            let line = raw.hasSuffix("\r") ? String(raw.dropLast()) : raw
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // Blank lines and comments carry no pattern. A SMARTS never starts with "#".
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            let fields = (line.contains("\t") ? line.split(separator: "\t", omittingEmptySubsequences: false)
                                              : line.split(separator: ",", omittingEmptySubsequences: false))
                .map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
            guard let firstField = fields.first, !firstField.isEmpty else { continue }
            if first {
                first = false
                let heads = fields.map { headerWords.contains($0.lowercased()) }
                // A header line names its columns; which one holds the patterns says how to read
                // the rest of the file.
                if heads.first == true { continue }
                if fields.count > 1 && heads[1] { reversed = true; continue }
            }
            let smarts = reversed ? (fields.count > 1 ? fields[1] : "") : firstField
            guard !smarts.isEmpty else { continue }
            let other = reversed ? firstField : (fields.count > 1 ? fields[1] : "")
            out.append(Pattern(smarts: smarts, description: other.isEmpty ? smarts : other))
        }
        guard !out.isEmpty else { throw SubstructureError.noPatterns(url.lastPathComponent) }
        return out
    }

    /// Whether a pattern can go into a combined SMARTS: it must be one part and start with an atom.
    static func canCombine(_ smarts: String) -> Bool {
        guard let first = smarts.first, !smarts.contains("."), !"-=#:~/\\@+".contains(first) else { return false }
        return true
    }

    static func combinedSmarts(_ smarts: [String]) -> String {
        smarts.count == 1 ? smarts[0] : "[" + smarts.map { "$(" + $0 + ")" }.joined(separator: ",") + "]"
    }

    /// One SMARTS that matches a molecule if any of `patterns` does, or nil if one of them cannot
    /// be combined with the others.
    static func combined(_ patterns: [Pattern]) -> String? {
        guard !patterns.isEmpty, patterns.allSatisfy({ canCombine($0.smarts) }) else { return nil }
        return "[" + patterns.map { "$(" + $0.smarts + ")" }.joined(separator: ",") + "]"
    }

    /// The runs needed to test `indices` of `patterns`: as few combined screens as the SMARTS
    /// parser's length allows, plus one screen for each pattern that cannot be combined.
    static func screens(of indices: [Int], _ patterns: [Pattern], budget: Int = smartsBudget) -> [Screen] {
        var out: [Screen] = []
        var group: [Int] = []
        var chars = 2
        func flush() {
            guard !group.isEmpty else { return }
            out.append(Screen(smarts: combinedSmarts(group.map { patterns[$0].smarts }), patterns: group))
            group = []; chars = 2
        }
        for i in indices {
            let smarts = patterns[i].smarts
            guard canCombine(smarts) else { out.append(Screen(smarts: smarts, patterns: [i])); continue }
            if chars + smarts.count + 4 > budget { flush() }
            group.append(i)
            chars += smarts.count + 4
        }
        flush()
        return out
    }

    /// Whether obabel reads `smarts` (checked on one small molecule before the real search).
    static func isUsable(_ smarts: String, obabel: URL) async -> Bool {
        guard let r = try? await ProcessRunner.run(obabel, ["-:C", "-osmi", "-s", smarts]) else { return false }
        let message = String(utf8OrLatin1: r.stderr).lowercased()
        return r.succeeded && !message.contains("smarts") && !message.contains("cannot")
    }

    /// The patterns Open Babel will not read, checked only where a screen it is in fails: one bad
    /// pattern makes its whole combined screen match nothing, which otherwise looks like a file
    /// with no hits in it.
    static func rejectedPatterns(in screens: [Screen], _ patterns: [Pattern], obabel: URL,
                                 workers: Int) async -> Set<Int> {
        // Each check starts an obabel, so no more of them run at once than the search itself uses.
        func failures(_ items: [(Int, String)]) async -> [Int] {
            var out: [Int] = []
            var next = 0
            await withTaskGroup(of: (Int, Bool).self) { group in
                func add() {
                    guard next < items.count else { return }
                    let (i, smarts) = items[next]; next += 1
                    group.addTask { (i, await isUsable(smarts, obabel: obabel)) }
                }
                for _ in 0 ..< max(1, min(workers, items.count)) { add() }
                while let (i, ok) = await group.next() {
                    if !ok { out.append(i) }
                    add()
                }
            }
            return out
        }
        // A screen that reads is enough for every pattern in it, so only its parts are checked.
        let badScreens = await failures(screens.enumerated().map { ($0.offset, $0.element.smarts) })
        let suspect = badScreens.flatMap { screens[$0].patterns }
        guard !suspect.isEmpty else { return [] }
        return Set(await failures(suspect.map { ($0, patterns[$0].smarts) }))
    }

    // MARK: The search

    static func run(_ o: Options,
                    isCancelled: @escaping @Sendable () -> Bool = { false },
                    progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Outcome {
        var outcome = Outcome()
        let read = try await patterns(from: o.queryFile, obabel: o.obabel)
        // Drop what Open Babel cannot read, so one damaged pattern cannot silently empty the run.
        let bad = await rejectedPatterns(in: screens(of: Array(read.indices), read, budget: o.budget),
                                         read, obabel: o.obabel, workers: o.workers)
        outcome.rejected = bad.sorted().map { read[$0] }
        let patterns = read.indices.filter { !bad.contains($0) }.map { read[$0] }
        guard !patterns.isEmpty else { throw SubstructureError.allRejected(o.queryFile.lastPathComponent) }
        outcome.patterns = patterns.count
        let all = screens(of: Array(patterns.indices), patterns, budget: o.budget)
        outcome.screens = all.count

        let ends = try await RandomSelection.indexRecords(o.database, sdf: o.sdf) { _ in }
        outcome.databaseRecords = ends.count
        guard !ends.isEmpty else { throw SubstructureError.noRecords(o.database.lastPathComponent) }
        let reader = try RandomSelection.RecordReader(url: o.database, ends: ends,
                                                      latin1File: (try? FileScanner.isLatin1(o.database)) ?? false)
        let searchStart = Date()

        // 1. Which screens each record matches. This reads the whole file, so it is most of the work.
        let screened = try await match(all.map(\.smarts), over: Array(0 ..< ends.count), reader: reader,
                                       options: o, isCancelled: isCancelled, progress: { progress($0 * 0.8) })
        outcome.screened = screened.count
        outcome.screenSeconds = Date().timeIntervalSince(searchStart)
        if isCancelled() { throw CancellationError() }

        // 2. Which patterns of a matched screen the molecules contain.
        var byScreen: [Int: [Int]] = [:]              // screen -> records it matched
        for (record, hits) in screened {
            for screen in hits { byScreen[screen, default: []].append(record) }
        }
        let nodes = byScreen.sorted { $0.key < $1.key }
            .map { Node(indices: all[$0.key].patterns, records: $0.value.sorted()) }
        let matched = try await identify(nodes, patterns, reader: reader, options: o,
                                         isCancelled: isCancelled, progress: { progress(0.8 + $0 * 0.2) })
        outcome.searchSeconds = Date().timeIntervalSince(searchStart)
        outcome.identifySeconds = outcome.searchSeconds - outcome.screenSeconds

        outcome.hits = matched.keys.sorted().compactMap { record in
            let indices = matched[record]!.sorted()
            guard !indices.isEmpty else { return nil }      // a screen matched but no single pattern did
            let text = reader.text(record).text
            let title = o.sdf ? RandomSelection.sdTitle(text) : RandomSelection.smilesTitle(text)
            return Hit(record: record, title: title, patterns: indices.map { patterns[$0] })
        }
        for hit in outcome.hits {
            for p in hit.patterns { outcome.counts[p.description, default: 0] += 1 }
        }
        if outcome.hits.isEmpty && !o.annotate { throw SubstructureError.noHits }

        // 3. Write the records, keeping their own bytes, line ends and encoding.
        let writeStart = Date()
        if let output = o.output {
            outcome.written = try write(outcome.hits, reader: reader, sdf: o.sdf, to: output, options: o,
                                        allRecords: o.annotate ? ends.count : nil, isCancelled: isCancelled)
        }
        if !o.annotate {
            outcome.previewHits = Array(outcome.hits.prefix(o.previewLimit))
            let preview = TempFiles.url("multi-substructure-preview." + (o.sdf ? "sdf" : "smi"))
            _ = try write(outcome.previewHits, reader: reader, sdf: o.sdf, to: preview, options: o,
                          allRecords: nil, isCancelled: isCancelled)
            outcome.previewFile = preview
        }
        outcome.writeSeconds = Date().timeIntervalSince(writeStart)
        return outcome
    }

    /// Annotates every record of a file with the descriptions of the patterns it contains.
    static func annotate(_ o: Options,
                         isCancelled: @escaping @Sendable () -> Bool = { false },
                         progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Outcome {
        var options = o
        options.annotate = true
        return try await run(options, isCancelled: isCancelled, progress: progress)
    }

    // MARK: Matching

    /// Which of `smarts` each record matches, as indices into `smarts`. Records are read in
    /// batches; every screen is run on a batch while its text is in memory, so the file is read
    /// once however many screens there are.
    private static func match(_ smarts: [String], over records: [Int],
                              reader: RandomSelection.RecordReader, options o: Options,
                              isCancelled: @escaping @Sendable () -> Bool,
                              progress: @escaping @Sendable (Double) -> Void) async throws -> [Int: Set<Int>] {
        var found: [Int: Set<Int>] = [:]
        guard !records.isEmpty, !smarts.isEmpty else { return [:] }
        // Long batches, so starting obabel (about a tenth of a second) costs little, but enough
        // of them that every worker has one.
        let batches = batched(records, workers: o.workers, limit: o.batch)
        let jobs = batches.indices.flatMap { b in smarts.indices.map { (batch: b, screen: $0) } }
        var next = 0, done = 0
        try await withThrowingTaskGroup(of: (Int, Set<Int>).self) { group in
            func launch() {
                guard next < jobs.count else { return }
                let job = jobs[next]
                next += 1
                group.addTask {
                    if isCancelled() { return (job.screen, []) }
                    let items = batches[job.batch].map { (slot: $0, text: reader.text($0).text) }
                    return (job.screen, try await matching(smarts[job.screen], items: items,
                                                           sdf: o.sdf, obabel: o.obabel))
                }
            }
            for _ in 0 ..< o.workers { launch() }
            while let (screen, slots) = try await group.next() {
                for slot in slots { found[slot, default: []].insert(screen) }
                done += 1
                progress(Double(done) / Double(jobs.count))
                try Task.checkCancellation()
                launch()
            }
        }
        return found
    }

    /// Records split into batches long enough to be worth starting obabel for, but numerous
    /// enough to keep every worker busy.
    private static func batched(_ records: [Int], workers: Int, limit: Int) -> [[Int]] {
        // Never less than a thousand records a run: starting obabel costs more than matching them.
        let size = min(max(1_000, records.count / max(1, workers * 2) + 1), max(1_000, limit))
        return stride(from: 0, to: records.count, by: size).map {
            Array(records[$0 ..< min(records.count, $0 + size)])
        }
    }

    /// A set of patterns still to be told apart, and the records that matched them together.
    private struct Node: Sendable {
        var indices: [Int]
        var records: [Int]
    }

    /// Which of a node's patterns each of its records contains, by halving the pattern list and
    /// testing each half: a molecule is parsed about 2·log₂(n) times instead of n. Every half of
    /// every node at one level is run as one pool of obabel jobs, so the cores stay busy however
    /// small the pieces become.
    private static func identify(_ nodes: [Node], _ patterns: [Pattern],
                                 reader: RandomSelection.RecordReader, options o: Options,
                                 isCancelled: @escaping @Sendable () -> Bool,
                                 progress: @escaping @Sendable (Double) -> Void) async throws -> [Int: Set<Int>] {
        var found: [Int: Set<Int>] = [:]
        var level = nodes
        var depth = 0.0
        let levels = max(1.0, log2(Double(max(2, nodes.map(\.indices.count).max() ?? 2))) / 3)
        while !level.isEmpty {
            if isCancelled() { throw CancellationError() }
            var jobs: [(node: Int, half: Int, smarts: String, records: [Int])] = []
            var halvesOf: [[[Int]]] = []
            for (n, node) in level.enumerated() {
                guard node.indices.count > 1 else {
                    if let only = node.indices.first {
                        for record in node.records { found[record, default: []].insert(only) }
                    }
                    halvesOf.append([])
                    continue
                }
                // Eight ways at a time rather than two: a molecule is parsed a few more times,
                // but in far fewer, longer obabel runs.
                let halves = split(node.indices, ways: 8)
                halvesOf.append(halves)
                let batches = batched(node.records, workers: o.workers, limit: o.batch)
                for (h, half) in halves.enumerated() {
                    for screen in screens(of: half, patterns, budget: o.budget) {
                        for batch in batches { jobs.append((n, h, screen.smarts, batch)) }
                    }
                }
            }
            guard !jobs.isEmpty else { break }

            var hit: [[Set<Int>]] = halvesOf.map { Array(repeating: Set<Int>(), count: $0.count) }
            var next = 0
            try await withThrowingTaskGroup(of: (Int, Int, Set<Int>).self) { group in
                func launch() {
                    guard next < jobs.count else { return }
                    let job = jobs[next]
                    next += 1
                    group.addTask {
                        if isCancelled() { return (job.node, job.half, []) }
                        let items = job.records.map { (slot: $0, text: reader.text($0).text) }
                        return (job.node, job.half,
                                try await matching(job.smarts, items: items, sdf: o.sdf, obabel: o.obabel))
                    }
                }
                for _ in 0 ..< o.workers { launch() }
                while let (node, half, records) = try await group.next() {
                    hit[node][half].formUnion(records)
                    try Task.checkCancellation()
                    launch()
                }
            }

            var following: [Node] = []
            for (n, halves) in halvesOf.enumerated() {
                for (h, half) in halves.enumerated() where !hit[n][h].isEmpty {
                    following.append(Node(indices: half, records: hit[n][h].sorted()))
                }
            }
            level = following
            depth += 1
            progress(min(1, depth / levels))
        }
        return found
    }

    /// `indices` in up to `ways` groups of nearly equal size.
    private static func split(_ indices: [Int], ways: Int) -> [[Int]] {
        let ways = min(max(2, ways), indices.count)
        let size = (indices.count + ways - 1) / ways
        return stride(from: 0, to: indices.count, by: size).map {
            Array(indices[$0 ..< min(indices.count, $0 + size)])
        }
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

    // MARK: Writing

    /// Writes the hit records with the matched descriptions added. With `allRecords` set, every
    /// record of the file is written, those that matched nothing with an empty field.
    static func write(_ hits: [Hit], reader: RandomSelection.RecordReader, sdf: Bool, to output: URL,
                      options o: Options, allRecords: Int? = nil,
                      isCancelled: @escaping @Sendable () -> Bool = { false }) throws -> Int {
        let partial = output.appendingPathExtension("partial")
        FileManager.default.createFile(atPath: partial.path, contents: nil)
        guard let handle = FileHandle(forWritingAtPath: partial.path) else {
            throw FileScanner.ScanError.cannotOpen(partial.path)
        }
        let byRecord = Dictionary(uniqueKeysWithValues: hits.map { ($0.record, $0) })
        let records: [Int] = allRecords.map { Array(0 ..< $0) } ?? hits.map(\.record)
        var written = 0
        var buffer = Data()
        for record in records {
            if isCancelled() {
                try? handle.close(); try? FileManager.default.removeItem(at: partial); throw CancellationError()
            }
            let source = reader.text(record)
            guard !source.text.isEmpty else { continue }
            buffer += source.data(text(of: byRecord[record], record: source.text, sdf: sdf, options: o))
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
    private static func text(of hit: Hit?, record: String, sdf: Bool, options o: Options) -> String {
        if o.annotate {
            let descriptions = hit?.descriptions ?? ""
            if sdf { return RandomSelection.addingFields([(o.field, descriptions)], to: record) }
            return descriptions.isEmpty ? record : RandomSelection.addingToSmilesTitle([descriptions], to: record)
        }
        guard let hit else { return record }
        return withFields(of: hit, added: record, sdf: sdf)
    }

    /// The record text with the search's three fields added.
    static func withFields(of hit: Hit, added record: String, sdf: Bool) -> String {
        let fields = [(matchesField, hit.descriptions),
                      (smartsField, hit.smarts),
                      (countField, "\(hit.patterns.count)")]
        if sdf { return RandomSelection.addingFields(fields, to: record) }
        return RandomSelection.addingToSmilesTitle([hit.descriptions], to: record)
    }
}
