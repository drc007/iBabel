//
//  RandomSelection.swift
//  iBabel
//
//  Random selection of N molecules from a large SD or SMILES file, optionally only from
//  those inside a molecular-weight and logP range.
//
//  The file is indexed once (record byte offsets), the records are visited in a seeded
//  random order, and the first N that pass the filters are kept. Taking the first N passing
//  records of a uniformly random order is a uniform random sample of the passing records,
//  and it means values only have to be calculated for the records actually visited, not for
//  the whole file (Open Babel manages about 1,000 records a second per core).
//
//  Values come from SD fields already in the file or are calculated by Open Babel
//  (`--append "MW logP"`, read back as text). Selected records are copied byte for byte;
//  calculated values are added as new SD fields (SMILES: appended to the title).
//

import Foundation

enum RandomSelection {

    // MARK: Properties and field names

    enum Property: String, CaseIterable, Sendable {
        case mw = "MW"
        case logP = "logP"
        /// The Open Babel descriptor that calculates it (also the new field's name).
        var descriptor: String { rawValue }
    }

    enum Source: Hashable, Sendable {
        case calculate
        case field(String)
    }

    static let mwAliases: Set<String> = ["mw", "mwt", "molwt", "molweight", "molecularweight"]
    static let logPAliases: Set<String> = ["logp", "xlogp", "clogp", "calclogp", "alogp", "mlogp", "elogp", "slogp"]

    /// Lower case without spaces, dots, underscores or hyphens ("Mol. Wt." → "molwt").
    static func normalise(_ name: String) -> String {
        String(name.lowercased().filter { !" ._-\t".contains($0) })
    }

    /// The fields among `tags` that hold `property`, in the order given.
    static func matchingFields(_ tags: [String], for property: Property) -> [String] {
        let aliases = property == .mw ? mwAliases : logPAliases
        return tags.filter { aliases.contains(normalise($0)) }
    }

    // MARK: Options and results

    struct ValueRange: Equatable, Sendable {
        var min: Double?
        var max: Double?
        func contains(_ v: Double) -> Bool { (min.map { v >= $0 } ?? true) && (max.map { v <= $0 } ?? true) }
    }

    struct Options: Sendable {
        var input: URL
        var output: URL
        var sdf: Bool
        var count: Int
        /// nil = that property is not filtered (and so not needed).
        var mwRange: ValueRange?
        var logPRange: ValueRange?
        var mwSource: Source = .calculate
        var logPSource: Source = .calculate
        var seed: UInt64
        var keepFileOrder = true
        /// Field names already in the file, so a calculated field never overwrites one.
        var existingFields: [String] = []
        var obabel: URL?
        var workers = max(1, ProcessInfo.processInfo.activeProcessorCount)

        func range(_ p: Property) -> ValueRange? { p == .mw ? mwRange : logPRange }
        func source(_ p: Property) -> Source { p == .mw ? mwSource : logPSource }
        var filtered: [Property] { Property.allCases.filter { range($0) != nil } }
        var calculated: [Property] { filtered.filter { source($0) == .calculate } }

        /// The name of the field a calculated value is written to.
        func outputField(_ p: Property) -> String {
            var name = p.descriptor
            let taken = Set(existingFields.map { $0.lowercased() })
            if taken.contains(name.lowercased()) { name += "_obabel" }
            return name
        }
    }

    struct Selected: Identifiable, Sendable {
        let index: Int              // record number in the file (0-based)
        var title: String
        var values: [Property: Double]
        var calculated: [Property: String]  // text written for calculated values
        var id: Int { index }
    }

    struct Summary: Sendable {
        var records = 0
        var examined = 0
        var accepted = 0
        var outsideMW = 0
        var outsideLogP = 0
        var missing = 0
        var unreadable = 0
        var indexSeconds = 0.0
        var selectSeconds = 0.0
    }

    struct Progress: Sendable {
        enum Phase: Sendable { case indexing, selecting, writing }
        var phase: Phase
        var fraction: Double
        /// Estimated seconds left for the whole run, if known.
        var secondsLeft: Double?
        var examined = 0
        var accepted = 0
        /// Records in the file, when the tool works through all of them.
        var total = 0
    }

    struct Outcome: Sendable {
        var selected: [Selected]
        var summary: Summary
    }

    enum SelectionError: LocalizedError {
        case unsupported(String)
        case noObabel
        case empty
        var errorDescription: String? {
            switch self {
            case .unsupported(let ext):
                return "Random selection reads SD (.sdf, .sd, .mol) and SMILES (.smi, .smiles) files directly; “.\(ext)” is not supported. Convert the file to SD or SMILES first."
            case .noObabel: return "Calculating MW or logP needs Open Babel. Set its path in Preferences."
            case .empty: return "The file contains no records."
            }
        }
    }

    static let sdfExtensions: Set<String> = ["sdf", "sd", "mol", "mdl"]
    static let smilesExtensions: Set<String> = ["smi", "smiles", "can", "ism"]

    /// True for SD, false for SMILES; throws for anything else.
    static func isSDF(_ url: URL) throws -> Bool {
        let ext = url.pathExtension.lowercased()
        if sdfExtensions.contains(ext) { return true }
        if smilesExtensions.contains(ext) { return false }
        throw SelectionError.unsupported(ext)
    }

    // MARK: Time estimates

    /// Records per second per core when Open Babel calculates the values (measured on ChEMBL).
    static let calcRatePerCore = 250.0
    /// Records per second when values are read from the file (no Open Babel).
    static let fieldRate = 150_000.0
    /// Reading speed assumed for indexing before the first measurement.
    static let indexBytesPerSecond = 2.0e9
    static let assumedPassFraction = 0.8

    /// Size of the file (following symbolic links).
    static func fileSize(_ url: URL) -> Int {
        (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    /// Up-front estimate (index seconds, select seconds) before anything has been read.
    static func estimate(fileSize: Int, options: Options) -> (index: Double, select: Double) {
        let index = Double(fileSize) / indexBytesPerSecond
        let rate = options.calculated.isEmpty ? fieldRate : calcRatePerCore * Double(options.workers)
        let pass = options.filtered.isEmpty ? 1 : assumedPassFraction
        return (index, Double(options.count) / pass / rate)
    }

    // MARK: Running

    /// Runs the selection and writes the output file (only when it completes).
    /// - Parameters:
    ///   - progress: called often, from any thread.
    ///   - confirmLongRun: called once, with the estimated seconds left, if a run turns out
    ///     to need more than `longRunSeconds`; return false to stop.
    static func run(_ o: Options,
                    longRunSeconds: Double = 600,
                    progress: @escaping @Sendable (Progress) -> Void,
                    confirmLongRun: @escaping @Sendable (Double) async -> Bool = { _ in true }) async throws -> Outcome {
        if !o.calculated.isEmpty && o.obabel == nil { throw SelectionError.noObabel }
        var summary = Summary()

        // 1. Index.
        let est = estimate(fileSize: fileSize(o.input), options: o)
        let indexStart = Date()
        progress(Progress(phase: .indexing, fraction: 0, secondsLeft: est.index + est.select))
        let ends = try await indexRecords(o.input, sdf: o.sdf) { f in
            let elapsed = Date().timeIntervalSince(indexStart)
            let left = f > 0.02 ? elapsed * (1 - f) / f : est.index * (1 - f)
            progress(Progress(phase: .indexing, fraction: f, secondsLeft: left + est.select))
        }
        try Task.checkCancellation()
        summary.indexSeconds = Date().timeIntervalSince(indexStart)
        summary.records = ends.count
        guard !ends.isEmpty else { throw SelectionError.empty }

        // 2. Random order.
        let order = shuffledIndices(ends.count, seed: o.seed)
        progress(Progress(phase: .selecting, fraction: 0, secondsLeft: est.select))

        // 3. Select.
        let reader = try RecordReader(url: o.input, ends: ends)
        let selectStart = Date()
        var selected: [Selected] = []
        selected.reserveCapacity(min(o.count, ends.count))
        var nextPosition = 0            // next position in `order` to hand to a batch
        var nextBatch = 0
        var nextToConsume = 0
        var buffered: [Int: [RecordResult]] = [:]
        var asked = false
        let needsObabel = !o.calculated.isEmpty
        let maxInFlight = needsObabel ? o.workers : 2

        func batchSize() -> Int {
            guard needsObabel else { return 2_000 }
            let examined = max(summary.examined, 1)
            let pass = summary.examined >= 200 ? max(Double(summary.accepted) / Double(examined), 0.01) : assumedPassFraction
            let stillNeeded = Double(o.count - selected.count) / pass
            let perWorker = Int((stillNeeded / Double(o.workers) * 1.1).rounded(.up))
            // Small first batches give a measured rate quickly; later ones stay around a
            // second or two of Open Babel work so progress and Cancel stay responsive.
            let cap = summary.examined == 0 ? 200 : 500
            return min(cap, max(50, perWorker))
        }

        try await withThrowingTaskGroup(of: (Int, [RecordResult], Double).self) { group in
            func launch() {
                guard nextPosition < order.count else { return }
                let n = min(batchSize(), order.count - nextPosition)
                let indices = Array(order[nextPosition ..< nextPosition + n]).map(Int.init)
                nextPosition += n
                let k = nextBatch
                nextBatch += 1
                group.addTask {
                    let t = Date()
                    let r = try await evaluate(indices, reader: reader, options: o)
                    return (k, r, Date().timeIntervalSince(t))
                }
            }
            for _ in 0 ..< maxInFlight { launch() }

            var completedRecords = 0     // in finished batches, consumed or not
            var batchRecords = 0, batchSeconds = 0.0
            while selected.count < o.count, let (k, results, seconds) = try await group.next() {
                buffered[k] = results
                completedRecords += results.count
                batchRecords += results.count
                batchSeconds += seconds
                while let batch = buffered.removeValue(forKey: nextToConsume) {
                    nextToConsume += 1
                    for r in batch {
                        if selected.count >= o.count { break }
                        summary.examined += 1
                        switch r.status {
                        case .pass:
                            selected.append(Selected(index: r.index, title: r.title, values: r.values, calculated: r.calculated))
                        case .outsideMW: summary.outsideMW += 1
                        case .outsideLogP: summary.outsideLogP += 1
                        case .missing: summary.missing += 1
                        case .unreadable: summary.unreadable += 1
                        case .empty: summary.examined -= 1
                        }
                    }
                    summary.accepted = selected.count
                }
                if selected.count >= o.count { break }

                // Progress and the time estimate.
                let elapsed = Date().timeIntervalSince(selectStart)
                // With Open Babel, each batch's own time gives the rate per worker straight
                // away (the first wave of batches all finish together, so records/elapsed
                // would be far too low at first).
                let rate: Double
                if needsObabel {
                    rate = batchSeconds > 0 ? Double(batchRecords) / batchSeconds * Double(o.workers)
                                            : calcRatePerCore * Double(o.workers)
                } else {
                    rate = elapsed > 0.5 && completedRecords > 0 ? Double(completedRecords) / elapsed : fieldRate
                }
                let pass = summary.examined >= 200 || !needsObabel && summary.examined > 0
                    ? Double(summary.accepted) / Double(max(summary.examined, 1))
                    : (o.filtered.isEmpty ? 1 : assumedPassFraction)
                // Records still to evaluate = (examined + records needed to find the rest)
                // minus those already evaluated in finished batches.
                let toFind = Double(o.count - selected.count)
                let needed = pass > 0 ? Double(summary.examined) + toFind / pass : .infinity
                let total = min(needed, Double(ends.count))
                let left = max(0, total - Double(completedRecords)) / rate
                progress(Progress(phase: .selecting, fraction: Double(selected.count) / Double(o.count),
                                  secondsLeft: left, examined: summary.examined, accepted: selected.count))

                if !asked && summary.examined >= 200 && left > longRunSeconds {
                    asked = true
                    if !(await confirmLongRun(left)) { group.cancelAll(); throw CancellationError() }
                }
                try Task.checkCancellation()
                while nextBatch - nextToConsume < maxInFlight && nextPosition < order.count { launch() }
            }
            group.cancelAll()
        }
        try Task.checkCancellation()
        summary.selectSeconds = Date().timeIntervalSince(selectStart)
        summary.accepted = selected.count

        // 4. Write.
        progress(Progress(phase: .writing, fraction: 1, secondsLeft: nil, examined: summary.examined, accepted: selected.count))
        let toWrite = o.keepFileOrder ? selected.sorted { $0.index < $1.index } : selected
        try write(toWrite, reader: reader, options: o)
        return Outcome(selected: toWrite, summary: summary)
    }

    /// Byte offsets of the end of each record (see `FileScanner.recordEnds`), cancellable.
    static func indexRecords(_ url: URL, sdf: Bool,
                             progress: @escaping @Sendable (Double) -> Void) async throws -> [Int] {
        // The scan runs on its own threads, so cancellation reaches it through a flag.
        let stop = CancelFlag()
        do {
            let ends = try await withTaskCancellationHandler {
                try await Task.detached(priority: .userInitiated) {
                    try FileScanner.recordEnds(url, sdf: sdf, progress: progress, isCancelled: { stop.isSet })
                }.value
            } onCancel: { stop.set() }
            try Task.checkCancellation()
            return ends
        } catch FileScanner.ScanError.cancelled {
            throw CancellationError()
        }
    }

    final class CancelFlag: @unchecked Sendable {
        private var flag = false
        private let lock = NSLock()
        var isSet: Bool { lock.lock(); defer { lock.unlock() }; return flag }
        func set() { lock.lock(); flag = true; lock.unlock() }
    }

    // MARK: Random order

    /// SplitMix64: small, fast, and the same sequence on every platform and Swift version.
    struct SplitMix64: RandomNumberGenerator {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// 0..<n in a random order fixed by `seed` (Fisher–Yates with our own generator, so a seed
    /// gives the same selection in every version of the app).
    static func shuffledIndices(_ n: Int, seed: UInt64) -> [Int32] {
        var a = (0 ..< Int32(n)).map { $0 }
        var rng = SplitMix64(seed: seed)
        var i = n - 1
        while i > 0 {
            let j = Int(rng.next() % UInt64(i + 1))
            a.swapAt(i, j)
            i -= 1
        }
        return a
    }

    // MARK: Records

    /// Reads records by number with pread (safe from several threads).
    final class RecordReader: @unchecked Sendable {
        let fd: Int32
        let ends: [Int]
        private let latin1File: Bool
        /// `latin1File`: see `RecordText`; needed when the text added to records may not be ASCII.
        init(url: URL, ends: [Int], latin1File: Bool = false) throws {
            self.latin1File = latin1File
            fd = open(url.path, O_RDONLY)
            guard fd >= 0 else { throw FileScanner.ScanError.cannotOpen(url.path) }
            self.ends = ends
        }
        deinit { close(fd) }

        func record(_ k: Int) -> Data {
            let start = k == 0 ? 0 : ends[k - 1]
            let length = ends[k] - start
            var data = Data(count: length)
            let got = data.withUnsafeMutableBytes { pread(fd, $0.baseAddress, length, off_t(start)) }
            if got < length { data.count = max(0, got) }
            return data
        }

        func text(_ k: Int) -> RecordText { RecordText(record(k), latin1File: latin1File) }
    }

    enum Status: Sendable { case pass, outsideMW, outsideLogP, missing, unreadable, empty }

    struct RecordResult: Sendable {
        var index: Int
        var status: Status
        var title = ""
        var values: [Property: Double] = [:]
        var calculated: [Property: String] = [:]
    }

    /// Reads, measures and filters one batch of records, in the given order.
    static func evaluate(_ indices: [Int], reader: RecordReader, options o: Options) async throws -> [RecordResult] {
        var results: [RecordResult] = []
        results.reserveCapacity(indices.count)
        var toCalculate: [(slot: Int, text: String)] = []

        for k in indices {
            let text = reader.text(k).text
            var r = RecordResult(index: k, status: .pass)
            if text.allSatisfy({ $0.isWhitespace }) { r.status = .empty; results.append(r); continue }
            r.title = o.sdf ? sdTitle(text) : smilesTitle(text)
            if r.title.isEmpty && o.sdf { r.title = firstFieldValue(text) ?? "" }
            for p in o.filtered {
                if case .field(let name) = o.source(p) {
                    if let v = sdValue(text, field: name).flatMap(number) { r.values[p] = v } else { r.status = .missing }
                }
            }
            if r.status == .pass && !o.calculated.isEmpty { toCalculate.append((results.count, text)) }
            results.append(r)
        }

        if !toCalculate.isEmpty, let obabel = o.obabel {
            let values = try await calculate(toCalculate, descriptors: o.calculated.map(\.descriptor),
                                             sdf: o.sdf, obabel: obabel)
            for (slot, _) in toCalculate {
                guard let v = values[slot] else { results[slot].status = .unreadable; continue }
                for (i, p) in o.calculated.enumerated() {
                    if let d = Double(v[i]), d.isFinite { results[slot].values[p] = d; results[slot].calculated[p] = v[i] }
                }
                if results[slot].calculated.count < o.calculated.count { results[slot].status = .missing }
            }
        }

        for i in results.indices where results[i].status == .pass {
            if let r = o.mwRange, let v = results[i].values[.mw], !r.contains(v) { results[i].status = .outsideMW }
            else if let r = o.logPRange, let v = results[i].values[.logP], !r.contains(v) { results[i].status = .outsideLogP }
        }
        return results
    }

    /// Runs Open Babel's text output with `--append <descriptors>` over the given records and
    /// returns each record's values by slot. Each record goes in with its slot number as the
    /// title, so the output ("slot value value…" per line) can be matched back even when Open
    /// Babel skips one. If Open Babel crashes on a record, that record is left out and the rest
    /// are run again. Records missing from the result could not be read.
    static func calculate(_ items: [(slot: Int, text: String)], descriptors: [String], sdf: Bool,
                          obabel: URL) async throws -> [Int: [String]] {
        let args = [sdf ? "-isdf" : "-ismi", "-", "-e", "-otxt", "--append", descriptors.joined(separator: " ")]
        var values: [Int: [String]] = [:]
        var seen = Set<Int>()
        var pending = items
        while !pending.isEmpty {
            try Task.checkCancellation()
            var input = ""
            for (slot, text) in pending {
                input += sdf ? withTitle(text, String(slot)) : smilesWithTitle(text, String(slot))
            }
            let result = try await ProcessRunner.run(obabel, args, stdin: Data(input.utf8))
            try Task.checkCancellation()
            var lastSeenPosition = -1
            let position = Dictionary(uniqueKeysWithValues: pending.enumerated().map { ($1.slot, $0) })
            for line in result.output.split(separator: "\n") {
                let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\r" })
                guard let first = parts.first, let slot = Int(first), let pos = position[slot],
                      !seen.contains(slot) else { continue }
                seen.insert(slot)
                lastSeenPosition = max(lastSeenPosition, pos)
                if parts.count == descriptors.count + 1 { values[slot] = parts.dropFirst().map(String.init) }
            }
            guard result.crashed || !result.succeeded, lastSeenPosition + 1 < pending.count else { break }
            // Skip the record after the last one processed (the one it stopped on) and retry the rest.
            pending = Array(pending[(lastSeenPosition + 2)...])
        }
        return values
    }

    /// Writes the selected records, adding calculated values. Writes to a temporary file
    /// first so a failed or cancelled write never leaves a partial output.
    static func write(_ selected: [Selected], reader: RecordReader, options o: Options) throws {
        let temp = o.output.deletingLastPathComponent()
            .appendingPathComponent(".\(o.output.lastPathComponent).\(UUID().uuidString.prefix(8)).partial")
        FileManager.default.createFile(atPath: temp.path, contents: nil)
        let handle = try FileHandle(forWritingTo: temp)
        do {
            var buffer = Data()
            for (n, s) in selected.enumerated() {
                if n % 500 == 0 { try Task.checkCancellation() }
                let source = reader.text(s.index)
                let added = o.calculated.compactMap { p in s.calculated[p].map { (o.outputField(p), $0) } }
                buffer.append(source.data(o.sdf ? addingFields(added, to: source.text) : addingToSmilesTitle(added.map(\.1), to: source.text)))
                if buffer.count > 1 << 20 { try handle.write(contentsOf: buffer); buffer.removeAll(keepingCapacity: true) }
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
    }

    // MARK: Text helpers (internal for tests), for text with "\n" line ends as `RecordText` gives

    /// The first line of an SD record.
    static func sdTitle(_ record: String) -> String {
        String(record.prefix { $0 != "\n" && $0 != "\r" }).trimmingCharacters(in: .whitespaces)
    }

    /// Everything after the SMILES on the line.
    static func smilesTitle(_ line: String) -> String {
        let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let gap = t.firstIndex(where: { $0 == " " || $0 == "\t" }) else { return "" }
        return t[gap...].trimmingCharacters(in: .whitespaces)
    }

    /// The name in a data header line such as `> <logP>  (12)`; nil if it isn't one. The last
    /// ">" ends the name, which may contain others.
    static func fieldName(_ line: Substring) -> Substring? {
        guard line.hasPrefix(">"), let open = line.firstIndex(of: "<"), let close = line.lastIndex(of: ">"), close > open else { return nil }
        return line[line.index(after: open) ..< close]
    }

    /// The value of SD field `field` (first line of its data), or nil.
    static func sdValue(_ record: String, field: String) -> String? {
        var lines = record.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" }).makeIterator()
        while let line = lines.next() {
            guard let name = fieldName(line), name == field[...] else { continue }
            return lines.next().map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        return nil
    }

    /// The value of the record's first SD field (an ID when the title line is empty).
    static func firstFieldValue(_ record: String) -> String? {
        guard let r = record.range(of: "\n>") else { return nil }
        let rest = record[r.upperBound...]
        guard let nl = rest.firstIndex(of: "\n") else { return nil }
        let value = rest[rest.index(after: nl)...].prefix { $0 != "\n" && $0 != "\r" }
        return value.isEmpty ? nil : String(value)
    }

    /// The leading number of a field value ("355.4 g/mol" → 355.4).
    static func number(_ text: String) -> Double? {
        let token = text.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
        guard let v = Double(token), v.isFinite else { return nil }
        return v
    }

    /// The record with its first line replaced.
    static func withTitle(_ record: String, _ title: String) -> String {
        guard let nl = record.firstIndex(of: "\n") else { return title + "\n" }
        var out = title + String(record[nl...])
        if !out.hasSuffix("\n") { out += "\n" }
        return out
    }

    /// A SMILES line with its title replaced (one line, newline-terminated).
    static func smilesWithTitle(_ line: String, _ title: String) -> String {
        let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let smiles = t.prefix { $0 != " " && $0 != "\t" }
        return smiles + " " + title + "\n"
    }

    /// Inserts SD fields before the record's `$$$$` line (adding one if it has none).
    static func addingFields(_ fields: [(String, String)], to record: String) -> String {
        guard !fields.isEmpty else { return record }
        let block = fields.map { "> <\($0.0)>\n\($0.1)\n\n" }.joined()
        var lines = record
        if lines.hasPrefix("$$$$") { return block + lines }
        if let r = lines.range(of: "\n$$$$", options: .backwards) {
            lines.insert(contentsOf: block, at: lines.index(after: r.lowerBound))
            return lines
        }
        if !lines.hasSuffix("\n") { lines += "\n" }
        return lines + block + "$$$$\n"
    }

    /// Appends values to a SMILES line's title, as `obabel --append` does.
    static func addingToSmilesTitle(_ values: [String], to line: String) -> String {
        var t = line
        while t.hasSuffix("\n") || t.hasSuffix("\r") { t.removeLast() }
        guard !values.isEmpty else { return t + "\n" }
        return t + (smilesTitle(t).isEmpty ? "\t" : " ") + values.joined(separator: " ") + "\n"
    }
}
