//
//  SDFields.swift
//  iBabel
//
//  Reads the data fields (`> <NAME>` blocks) of an indexed SD file: which fields there are,
//  and the values of chosen fields for every record. Works through the file in parallel.
//

import Foundation

/// One data field of an SD file, as listed in the Viewer's field picker.
struct SDFieldSummary: Identifiable, Equatable, Sendable {
    let name: String
    var filled: Int              // records with a non-blank value
    var example: String          // the first non-blank value
    var id: String { name }

    /// Adds another file's fields to a list, keeping first-seen order.
    static func merge(_ lists: [[SDFieldSummary]]) -> [SDFieldSummary] {
        var out: [SDFieldSummary] = []
        var position: [String: Int] = [:]
        for f in lists.joined() {
            if let i = position[f.name] {
                out[i].filled += f.filled
                if out[i].example.isEmpty { out[i].example = f.example }
            } else {
                position[f.name] = out.count
                out.append(f)
            }
        }
        return out
    }
}

enum SDFields {
    typealias Bytes = UnsafeBufferPointer<UInt8>

    /// Calls `visit(name, value)` for each data field of one SD record. A value runs to the
    /// next blank line, next field header or `$$$$`; lines of a longer value are joined by "\n".
    /// `wanted` is asked first, so values of unwanted fields are not decoded. `header` gets
    /// every field's name and the position of the name's bytes in the record.
    static func forEach(in record: Bytes, wanted: (String) -> Bool = { _ in true },
                        header: (String, Range<Int>) -> Void = { _, _ in },
                        visit: (String, String) -> Void) {
        guard let base = record.baseAddress else { return }
        let n = record.count
        var pos = 0
        var lineNumber = 0
        var name: String?
        var keep = false
        var valueStart = 0, valueEnd = 0          // the value's bytes, without the last line end
        func finish() {
            if let name, keep {
                visit(name, valueEnd > valueStart
                      ? text(Bytes(start: base + valueStart, count: valueEnd - valueStart)) : "")
            }
            name = nil
        }
        while pos < n {
            var end = n
            if let p = memchr(base + pos, 0x0A, n - pos) { end = UnsafeRawPointer(p) - UnsafeRawPointer(base) }
            let next = end + 1
            if end > pos && base[end - 1] == 0x0D { end -= 1 }
            // The first four lines (title, program, comment, counts) can't be data headers.
            if lineNumber >= 4 {
                let first: UInt8 = end > pos ? base[pos] : 0
                if first == UInt8(ascii: ">"), let range = nameRange(Bytes(start: base + pos, count: end - pos)) {
                    finish()
                    let field = text(Bytes(rebasing: record[(pos + range.lowerBound)..<(pos + range.upperBound)]))
                    header(field, (pos + range.lowerBound)..<(pos + range.upperBound))
                    name = field
                    keep = wanted(field)
                    valueStart = min(next, n); valueEnd = valueStart
                } else if first == UInt8(ascii: "$"), end - pos >= 4,
                          base[pos + 1] == first, base[pos + 2] == first, base[pos + 3] == first {
                    break
                } else if name != nil {
                    if isBlank(Bytes(start: base + pos, count: end - pos)) { finish() } else { valueEnd = end }
                }
            }
            lineNumber += 1
            pos = next
        }
        finish()
    }

    /// Where the name is in a data header line such as `>  <logP>  (12)`; nil if it isn't one.
    private static func nameRange(_ line: Bytes) -> Range<Int>? {
        guard let open = line.firstIndex(of: UInt8(ascii: "<")),
              let close = line.lastIndex(of: UInt8(ascii: ">")), close > open + 1 else { return nil }
        return (open + 1)..<close
    }

    private static func isBlank(_ line: Bytes) -> Bool { line.allSatisfy { $0 == 0x20 || $0 == 0x09 } }

    /// UTF-8 text, or Latin-1 for older files that aren't valid UTF-8.
    private static func text(_ bytes: Bytes) -> String {
        var s: String
        if bytes.contains(where: { $0 >= 0x80 }) {
            s = String(bytes: bytes, encoding: .utf8) ?? String(bytes: bytes, encoding: .isoLatin1) ?? ""
        } else {
            s = String(decoding: bytes, as: UTF8.self)
        }
        if bytes.contains(0x0D) { s = s.replacingOccurrences(of: "\r\n", with: "\n") }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The data fields present in an SD file, in the order they first appear. Record k is
    /// the bytes offsets[k] ..< offsets[k + 1].
    static func summaries(_ url: URL, offsets: [Int]) async throws -> [SDFieldSummary] {
        guard offsets.count > 1 else { return [] }
        let parts = try await mapRecords(url, offsets: offsets) { bytes, ranges, stopped -> [SDFieldSummary] in
            var out: [SDFieldSummary] = []
            var position: [String: Int] = [:]
            for r in ranges {
                if stopped() { break }
                var seen = Set<Int>()
                SDFields.forEach(in: SDFields.Bytes(rebasing: bytes[r])) { name, value in
                    let i: Int
                    if let p = position[name] { i = p } else {
                        i = out.count
                        position[name] = i
                        out.append(SDFieldSummary(name: name, filled: 0, example: ""))
                    }
                    // A field repeated within a record counts once.
                    guard !value.isEmpty, seen.insert(i).inserted else { return }
                    out[i].filled += 1
                    if out[i].example.isEmpty { out[i].example = value }
                }
            }
            return out
        }
        return SDFieldSummary.merge(parts)
    }

    /// Splits the records into runs, one per thread, and returns each run's result in file order.
    static func mapRecords<T>(_ url: URL, offsets: [Int],
                              _ work: @escaping (Bytes, [Range<Int>], () -> Bool) -> T) async throws -> [T] {
        let stop = StopFlag()
        return try await withTaskCancellationHandler {
            try await Task.detached {
                let data = try Data(contentsOf: url, options: .alwaysMapped)
                let total = offsets.count - 1
                // The file may have been shortened since it was indexed.
                guard total > 0, offsets[total] <= data.count else { throw CocoaError(.fileReadCorruptFile) }
                let workers = max(1, min(ProcessInfo.processInfo.activeProcessorCount, 8, total / 200 + 1))
                let step = (total + workers - 1) / workers
                var results = [T?](repeating: nil, count: workers)
                let lock = NSLock()
                data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                    nonisolated(unsafe) let bytes = raw.bindMemory(to: UInt8.self)   // read-only
                    DispatchQueue.concurrentPerform(iterations: workers) { w in
                        let a = min(total, w * step), b = min(total, a + step)
                        let part = work(bytes, (a..<b).map { offsets[$0]..<offsets[$0 + 1] }, { stop.isSet })
                        lock.lock(); results[w] = part; lock.unlock()
                    }
                }
                if stop.isSet { throw CancellationError() }
                return results.compactMap { $0 }
            }.value
        } onCancel: { stop.set() }
    }
}

extension RecordIndex {

    /// The data fields present in the file, in the order they first appear.
    func fieldSummaries() async throws -> [SDFieldSummary] {
        guard kind == .sdf, count > 0 else { return [] }
        return try await SDFields.summaries(url, offsets: offsets.map(Int.init))
    }

    /// The values of `names`: one array per field, with an entry ("" = none) for every record
    /// in file order. If a record repeats a field, its first non-blank value is used.
    func fieldValues(_ names: [String]) async throws -> [String: [String]] {
        guard kind == .sdf, count > 0, !names.isEmpty else { return [:] }
        let position = Dictionary(names.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let parts = try await SDFields.mapRecords(url, offsets: offsets.map(Int.init)) { bytes, ranges, stopped -> [[String]] in
            var out = [[String]](repeating: [String](repeating: "", count: ranges.count), count: names.count)
            for (row, r) in ranges.enumerated() {
                if stopped() { break }
                SDFields.forEach(in: SDFields.Bytes(rebasing: bytes[r]), wanted: { position[$0] != nil }) { name, value in
                    if let i = position[name], out[i][row].isEmpty { out[i][row] = value }
                }
            }
            return out
        }
        var result: [String: [String]] = [:]
        for (name, i) in position { result[name] = parts.flatMap { $0[i] } }
        return result
    }
}

private final class StopFlag: @unchecked Sendable {
    private var flag = false
    private let lock = NSLock()
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return flag }
    func set() { lock.lock(); flag = true; lock.unlock() }
}

/// Ordering of data-field values: numbers by value, then text, then blanks (last either way).
/// Numbers with a unit ("4.53e-02 g/l") count as numbers when the whole field uses one unit.
enum FieldSort {
    /// Row numbers (0..<values.count) in sorted order; equal values keep their original order.
    static func order(_ values: [String], ascending: Bool) -> [Int] {
        let unit = commonUnit(values)
        var numbers: [(Double, Int)] = [], texts: [(String, Int)] = [], blanks: [Int] = []
        for (i, v) in values.enumerated() {
            if v.isEmpty { blanks.append(i) }
            else if let d = number(v, unit: unit) { numbers.append((d, i)) }
            else { texts.append((v, i)) }
        }
        numbers.sort { $0.0 != $1.0 ? ($0.0 < $1.0) == ascending : $0.1 < $1.1 }
        texts.sort {
            let c = $0.0.localizedStandardCompare($1.0)
            return c == .orderedSame ? $0.1 < $1.1 : (c == .orderedAscending) == ascending
        }
        return numbers.map(\.1) + texts.map(\.1) + blanks
    }

    private static func number(_ v: String, unit: Substring?) -> Double? {
        if let d = Double(v) { return d.isFinite ? d : nil }
        guard let unit, let (d, u) = split(v), u == unit else { return nil }
        return d
    }

    /// "4.5 g/l" → (4.5, "g/l")
    private static func split(_ v: String) -> (Double, Substring)? {
        guard let space = v.firstIndex(of: " "), let d = Double(v[..<space]), d.isFinite else { return nil }
        return (d, v[v.index(after: space)...])
    }

    /// The unit shared by every value that has one; nil if there are none or they differ
    /// (10 nM and 1 uM can't be compared by their numbers).
    private static func commonUnit(_ values: [String]) -> Substring? {
        var unit: Substring?
        for v in values where !v.isEmpty && Double(v) == nil {
            guard let (_, u) = split(v) else { continue }
            if let unit, unit != u { return nil }
            unit = u
        }
        return unit
    }
}
