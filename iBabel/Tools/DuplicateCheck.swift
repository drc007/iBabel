//
//  DuplicateCheck.swift
//  iBabel
//
//  Finds duplicate structures in an SD or SMILES file by InChIKey. Keys come from an
//  InChIKey field already in the file, or are calculated by Open Babel in parallel batches
//  (`--append inchikey`, read back as text). Every record is written with a `duplicate`
//  field (no / first / yes, plus `duplicate_of` for repeats); optionally the repeats are
//  left out, keeping the first occurrence of each structure.
//
//  Matching uses a hash table (one pass). Sorting the keys and comparing neighbours gives
//  the same result but is slower; both are kept so the tests can compare them. Either way
//  matching takes milliseconds: calculating the keys is nearly all of the time.
//

import Foundation

enum DuplicateCheck {

    // MARK: Fields and keys

    static let keyAliases: Set<String> = ["inchikey", "stdinchikey", "standardinchikey", "inchikeystandard", "inchikeystd"]

    static func matchingFields(_ tags: [String]) -> [String] {
        tags.filter { keyAliases.contains(RandomSelection.normalise($0)) }
    }

    enum KeySource: Hashable, Sendable {
        case calculate
        case field(String)
    }

    enum Match: String, CaseIterable, Identifiable, Sendable {
        case full = "Full InChIKey"
        case connectivity = "Connectivity (first block)"
        var id: String { rawValue }
    }

    /// An InChIKey packed into 17 bytes (25 letters × 5 bits), ordered like the text.
    /// Letters 0–11 are in `a`, 12–23 in `b`, 24 in `c`.
    struct Key: Hashable, Comparable, Sendable {
        var a: UInt64
        var b: UInt64
        var c: UInt8

        /// Parses `AAAAAAAAAAAAAA-BBBBBBBBBB-C`; nil if it isn't one.
        init?<S: StringProtocol>(_ text: S) {
            let t = text.utf8
            guard t.count == 27 else { return nil }
            var a: UInt64 = 0, b: UInt64 = 0, c: UInt8 = 0
            var n = 0
            for (i, ch) in t.enumerated() {
                if i == 14 || i == 25 { guard ch == UInt8(ascii: "-") else { return nil }; continue }
                guard ch >= 65 && ch <= 90 else { return nil }
                let v = UInt64(ch - 65)
                if n < 12 { a = a << 5 | v } else if n < 24 { b = b << 5 | v } else { c = UInt8(v) }
                n += 1
            }
            self.a = a; self.b = b; self.c = c
        }

        private init(a: UInt64, b: UInt64, c: UInt8) { self.a = a; self.b = b; self.c = c }

        /// Only the first block (the connectivity layer, letters 0–13).
        var connectivity: Key { Key(a: a, b: b & ~((1 << 50) - 1), c: 0) }

        var text: String {
            var letters: [UInt8] = []
            letters.reserveCapacity(27)
            for i in (0 ..< 12).reversed() { letters.append(UInt8((a >> (5 * UInt64(i))) & 31) + 65) }
            for i in (0 ..< 12).reversed() { letters.append(UInt8((b >> (5 * UInt64(i))) & 31) + 65) }
            letters.append(c + 65)
            letters.insert(UInt8(ascii: "-"), at: 14)
            letters.insert(UInt8(ascii: "-"), at: 25)
            return String(decoding: letters, as: UTF8.self)
        }

        static func < (l: Key, r: Key) -> Bool { (l.a, l.b, l.c) < (r.a, r.b, r.c) }
    }

    // MARK: Matching

    /// For each record, the index of the first record with the same key (itself if it is the
    /// first), or -1 when it has no key. Hash table, one pass.
    static func firstOccurrenceByHash(_ keys: [Key?]) -> [Int32] {
        var first = [Int32](repeating: -1, count: keys.count)
        var seen = [Key: Int32](minimumCapacity: keys.count)
        for (i, key) in keys.enumerated() {
            guard let key else { continue }
            if let f = seen[key] { first[i] = f } else { seen[key] = Int32(i); first[i] = Int32(i) }
        }
        return first
    }

    /// The same result by sorting (key, index) and comparing neighbours.
    static func firstOccurrenceBySort(_ keys: [Key?]) -> [Int32] {
        var first = [Int32](repeating: -1, count: keys.count)
        var order: [(Key, Int32)] = []
        order.reserveCapacity(keys.count)
        for (i, key) in keys.enumerated() { if let key { order.append((key, Int32(i))) } }
        order.sort { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
        var runFirst: Int32 = -1
        for (n, (key, i)) in order.enumerated() {
            if n == 0 || order[n - 1].0 != key { runFirst = i }
            first[Int(i)] = runFirst
        }
        return first
    }

    // MARK: Options and results

    struct Options: Sendable {
        var input: URL
        var output: URL
        var sdf: Bool
        var keySource: KeySource = .calculate
        var match: Match = .full
        var deleteDuplicates = false
        var existingFields: [String] = []
        var obabel: URL?
        var workers = max(1, ProcessInfo.processInfo.activeProcessorCount)

        /// Field a calculated key is written to.
        var keyField: String {
            existingFields.contains { $0.lowercased() == "inchikey" } ? "InChIKey_obabel" : "InChIKey"
        }
    }

    struct Duplicate: Identifiable, Sendable {
        let index: Int
        var title: String
        var key: String
        var firstIndex: Int
        var firstTitle: String
        var id: Int { index }
    }

    struct Summary: Sendable {
        var records = 0
        var keysFromField = 0
        var keysCalculated = 0
        var noKey = 0
        var unique = 0          // distinct structures (records with a key)
        var groups = 0          // structures that occur more than once
        var duplicates = 0      // repeats (records marked yes)
        var written = 0
        var indexSeconds = 0.0
        var keySeconds = 0.0
        var matchSeconds = 0.0
        var writeSeconds = 0.0

        /// Records without a key can't be compared, so "no duplicates" would say too much.
        var noKeyWarning: String? {
            guard noKey > 0 else { return nil }
            if noKey == records { return "No records could be checked for duplicates" }
            return "\(noKey.formatted()) of \(records.formatted()) records could not be checked; "
                + (duplicates == 0 ? "no duplicates among the rest" : "\(duplicates.formatted()) duplicate\(duplicates == 1 ? "" : "s") among the rest")
        }
    }

    struct Outcome: Sendable {
        var duplicates: [Duplicate]     // capped at `rowLimit`
        var summary: Summary
    }

    static let rowLimit = 10_000
    /// Records per second per logical core when Open Babel calculates InChIKeys in parallel
    /// (3D SD with H; one process alone manages about 2,700).
    static let calcRatePerCore = 550.0
    static let fieldRate = 200_000.0

    static func estimate(fileSize: Int, records: Int?, options: Options) -> Double {
        let n = Double(records ?? fileSize / 3_000)
        let rate = options.keySource == .calculate ? calcRatePerCore * Double(options.workers) : fieldRate
        return Double(fileSize) / RandomSelection.indexBytesPerSecond + n / rate + Double(fileSize) / 1.0e9
    }

    // MARK: Running

    private struct BatchResult: Sendable {
        var start: Int
        var keys: [Key?]
        var calculated: [Bool]
        var fromField: Int
    }

    static func run(_ o: Options,
                    progress: @escaping @Sendable (RandomSelection.Progress) -> Void) async throws -> Outcome {
        if o.keySource == .calculate && o.obabel == nil { throw RandomSelection.SelectionError.noObabel }
        var summary = Summary()
        let size = RandomSelection.fileSize(o.input)
        let rough = estimate(fileSize: size, records: nil, options: o)

        // 1. Index.
        let indexStart = Date()
        progress(.init(phase: .indexing, fraction: 0, secondsLeft: rough))
        let ends = try await RandomSelection.indexRecords(o.input, sdf: o.sdf) { f in
            let elapsed = Date().timeIntervalSince(indexStart)
            let indexLeft = f > 0.02 ? elapsed * (1 - f) / f : Double(size) / RandomSelection.indexBytesPerSecond * (1 - f)
            progress(.init(phase: .indexing, fraction: f, secondsLeft: indexLeft + rough - Double(size) / RandomSelection.indexBytesPerSecond))
        }
        summary.indexSeconds = Date().timeIntervalSince(indexStart)
        summary.records = ends.count
        guard !ends.isEmpty else { throw RandomSelection.SelectionError.empty }
        let n = ends.count
        let writeEstimate = Double(size) / 1.0e9
        let calcEstimate = Double(n) / (o.keySource == .calculate ? calcRatePerCore * Double(o.workers) : fieldRate)
        progress(.init(phase: .selecting, fraction: 0, secondsLeft: calcEstimate + writeEstimate, total: n))

        // 2. Keys, in file order, in parallel batches.
        let reader = try RandomSelection.RecordReader(url: o.input, ends: ends, latin1File: FileScanner.isLatin1(o.input))
        let keyStart = Date()
        var keys = [Key?](repeating: nil, count: n)
        var calculated = [Bool](repeating: false, count: n)
        let calculating = o.keySource == .calculate
        let maxInFlight = calculating ? o.workers : 4
        var next = 0, launched = 0, completed = 0
        var batchRecords = 0, batchSeconds = 0.0

        try await withThrowingTaskGroup(of: (BatchResult, Double).self) { group in
            func launch() {
                guard next < n else { return }
                let size = calculating ? (launched < o.workers ? 200 : 500) : 5_000
                let start = next, end = min(n, next + size)
                next = end
                launched += 1
                group.addTask {
                    let t = Date()
                    let r = try await keysFor(start ..< end, reader: reader, options: o)
                    return (r, Date().timeIntervalSince(t))
                }
            }
            for _ in 0 ..< maxInFlight { launch() }
            while let (r, seconds) = try await group.next() {
                for (i, key) in r.keys.enumerated() { keys[r.start + i] = key }
                for (i, c) in r.calculated.enumerated() where c { calculated[r.start + i] = true }
                summary.keysFromField += r.fromField
                completed += r.keys.count
                batchRecords += r.keys.count
                batchSeconds += seconds
                let elapsed = Date().timeIntervalSince(keyStart)
                let rate = calculating
                    ? (batchSeconds > 0 ? Double(batchRecords) / batchSeconds * Double(o.workers) : calcRatePerCore * Double(o.workers))
                    : (elapsed > 0.3 ? Double(completed) / elapsed : fieldRate)
                progress(.init(phase: .selecting, fraction: Double(completed) / Double(n),
                               secondsLeft: Double(n - completed) / rate + writeEstimate,
                               examined: completed, accepted: 0, total: n))
                try Task.checkCancellation()
                launch()
            }
        }
        try Task.checkCancellation()
        summary.keySeconds = Date().timeIntervalSince(keyStart)
        summary.keysCalculated = calculated.lazy.filter { $0 }.count
        summary.noKey = keys.lazy.filter { $0 == nil }.count

        // 3. Match.
        let matchStart = Date()
        let matchKeys = o.match == .full ? keys : keys.map { $0?.connectivity }
        let first = firstOccurrenceByHash(matchKeys)
        var hasCopies = [Bool](repeating: false, count: n)
        for (i, f) in first.enumerated() where f >= 0 {
            if Int(f) == i { summary.unique += 1 } else { summary.duplicates += 1; hasCopies[Int(f)] = true }
        }
        summary.groups = hasCopies.lazy.filter { $0 }.count
        summary.matchSeconds = Date().timeIntervalSince(matchStart)
        try Task.checkCancellation()

        // 4. Write.
        let writeStart = Date()
        progress(.init(phase: .writing, fraction: 1, secondsLeft: nil, examined: n, accepted: summary.duplicates, total: n))
        var rows: [Duplicate] = []
        summary.written = try write(reader: reader, keys: keys, calculated: calculated, first: first,
                                    hasCopies: hasCopies, options: o, rows: &rows)
        summary.writeSeconds = Date().timeIntervalSince(writeStart)
        return Outcome(duplicates: rows, summary: summary)
    }

    /// Keys for a run of records: from the chosen field when it holds a valid key, otherwise
    /// calculated by Open Babel (when calculating, or as a fallback for bad field values).
    private static func keysFor(_ range: Range<Int>, reader: RandomSelection.RecordReader,
                                options o: Options) async throws -> BatchResult {
        var r = BatchResult(start: range.lowerBound, keys: [], calculated: [], fromField: 0)
        r.keys.reserveCapacity(range.count)
        r.calculated = [Bool](repeating: false, count: range.count)
        var toCalculate: [(slot: Int, text: String)] = []
        for k in range {
            let text = reader.text(k).text
            let slot = k - range.lowerBound
            if text.allSatisfy({ $0.isWhitespace }) { r.keys.append(nil); continue }
            if case .field(let name) = o.keySource, o.sdf,
               let key = RandomSelection.sdValue(text, field: name).flatMap({ Key($0) }) {
                r.keys.append(key); r.fromField += 1; continue
            }
            r.keys.append(nil)
            toCalculate.append((slot, text))
        }
        if !toCalculate.isEmpty, let obabel = o.obabel {
            let values = try await RandomSelection.calculate(toCalculate, descriptors: ["inchikey"], sdf: o.sdf, obabel: obabel)
            for (slot, _) in toCalculate {
                if let v = values[slot]?.first, let key = Key(v) { r.keys[slot] = key; r.calculated[slot] = true }
            }
        }
        return r
    }

    private static func write(reader: RandomSelection.RecordReader, keys: [Key?], calculated: [Bool],
                              first: [Int32], hasCopies: [Bool], options o: Options,
                              rows: inout [Duplicate]) throws -> Int {
        let temp = o.output.deletingLastPathComponent()
            .appendingPathComponent(".\(o.output.lastPathComponent).\(UUID().uuidString.prefix(8)).partial")
        FileManager.default.createFile(atPath: temp.path, contents: nil)
        let handle = try FileHandle(forWritingTo: temp)
        var firstTitles: [Int: String] = [:]
        var written = 0
        // Re-running on a file that was already checked replaces the old marks.
        let replaced = ["duplicate", "duplicate_of"].filter { o.existingFields.contains($0) }
        do {
            var buffer = Data()
            for k in 0 ..< keys.count {
                if k % 2_000 == 0 { try Task.checkCancellation() }
                let source = reader.text(k)
                var text = source.text
                if text.allSatisfy({ $0.isWhitespace }) { continue }
                var title = o.sdf ? RandomSelection.sdTitle(text) : RandomSelection.smilesTitle(text)
                if title.isEmpty && o.sdf { title = RandomSelection.firstFieldValue(text) ?? "" }
                let f = Int(first[k])
                let mark: String
                var of: String?
                if f < 0 { mark = "no key" }
                else if f != k {
                    mark = "yes"
                    let ft = firstTitles[f] ?? ""
                    of = ft.isEmpty ? "record \(f + 1)" : "\(ft) (record \(f + 1))"
                    if rows.count < rowLimit {
                        rows.append(Duplicate(index: k, title: title, key: keys[k]?.text ?? "", firstIndex: f, firstTitle: ft))
                    }
                } else if hasCopies[k] { mark = "first"; firstTitles[k] = title }
                else { mark = "no" }
                if mark == "yes" && o.deleteDuplicates { continue }

                if o.sdf {
                    if !replaced.isEmpty { text = removingFields(replaced, from: text) }
                    var fields: [(String, String)] = []
                    if calculated[k], let key = keys[k] { fields.append((o.keyField, key.text)) }
                    fields.append(("duplicate", mark))
                    if let of { fields.append(("duplicate_of", of)) }
                    text = RandomSelection.addingFields(fields, to: text)
                } else {
                    var values: [String] = []
                    if calculated[k], let key = keys[k] { values.append(key.text) }
                    values.append("duplicate=" + mark.replacingOccurrences(of: " ", with: "_"))
                    if mark == "yes" { values.append("duplicate_of=record_\(f + 1)") }
                    text = RandomSelection.addingToSmilesTitle(values, to: text)
                }
                buffer.append(source.data(text))
                written += 1
                if buffer.count > 1 << 22 { try handle.write(contentsOf: buffer); buffer.removeAll(keepingCapacity: true) }
            }
            try handle.write(contentsOf: buffer)
            try handle.close()
            if FileManager.default.fileExists(atPath: o.output.path) {
                _ = try FileManager.default.replaceItemAt(o.output, withItemAt: temp)
            } else {
                try FileManager.default.moveItem(at: temp, to: o.output)
            }
        } catch {
            try? handle.close()
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
        return written
    }

    /// The record without the named SD fields (header line, data lines and blank line).
    static func removingFields(_ names: [String], from record: String) -> String {
        var out: [Substring] = []
        var skipping = false
        for line in record.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" }) {
            if let name = RandomSelection.fieldName(line) {
                skipping = names.contains(String(name))
                if skipping { continue }
            } else if line.hasPrefix("$$$$") {
                skipping = false
            }
            if skipping { continue }
            out.append(line)
        }
        return out.joined(separator: "\n")
    }
}
