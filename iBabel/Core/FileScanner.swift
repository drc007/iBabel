//
//  FileScanner.swift
//  iBabel
//
//  Fast native counting of lines and SD-file records, and SD tag listing,
//  for very large files. Reads with pread in large blocks on several threads.
//

import Foundation

enum FileScanner {

    struct Counts: Equatable, Sendable {
        /// Number of newline characters (same as `wc -l`).
        var lines = 0
        /// Number of lines starting with `$$$$` (SD-file records).
        var records = 0
    }

    enum ScanError: LocalizedError {
        case cannotOpen(String)
        case cancelled
        var errorDescription: String? {
            switch self {
            case .cannotOpen(let p): return "Could not open \(p)"
            case .cancelled: return "Cancelled"
            }
        }
    }

    private static let blockSize = 4 << 20          // 4 MB reads per thread
    private static let marker: [UInt8] = Array("$$$$".utf8)

    /// Counts lines and `$$$$` record terminators in one pass.
    /// - Parameters:
    ///   - threads: number of worker threads (1 = sequential).
    ///   - progress: called with the fraction done (0...1) from worker threads.
    ///   - isCancelled: polled between blocks.
    static func count(_ url: URL, threads: Int = min(8, ProcessInfo.processInfo.activeProcessorCount),
                      progress: (@Sendable (Double) -> Void)? = nil,
                      isCancelled: @escaping @Sendable () -> Bool = { false }) throws -> Counts {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { throw ScanError.cannotOpen(url.path) }
        defer { close(fd) }
        var st = stat()
        fstat(fd, &st)
        let size = Int(st.st_size)
        if size == 0 { return Counts() }
        _ = fcntl(fd, F_RDAHEAD, 1)

        // The file's first line counts as a record start if it begins with $$$$.
        var firstBytes = [UInt8](repeating: 0, count: 4)
        let firstRead = pread(fd, &firstBytes, 4, 0)
        let startsWithMarker = firstRead == 4 && firstBytes == marker

        let workers = max(1, min(threads, size / blockSize + 1))
        let chunk = (size + workers - 1) / workers
        let results = UnsafeMutablePointer<Counts>.allocate(capacity: workers)
        results.initialize(repeating: Counts(), count: workers)
        defer { results.deallocate() }
        let done = ManagedCounter()
        let cancelled = ManagedFlag()

        DispatchQueue.concurrentPerform(iterations: workers) { w in
            let start = w * chunk
            let end = min(size, start + chunk)
            guard start < end else { return }
            // Each block is read with 4 extra bytes so a "\n$$$$" spanning blocks is seen.
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: blockSize + 4)
            defer { buffer.deallocate() }
            var local = Counts()
            var offset = start
            while offset < end {
                if cancelled.value { return }
                if isCancelled() { cancelled.value = true; return }
                let want = min(blockSize, end - offset)
                let got = pread(fd, buffer, want + 4, off_t(offset))
                guard got > 0 else { break }
                let owned = min(want, got)          // newlines at positions < owned belong to us
                var p = UnsafeMutableRawPointer(buffer)
                let ownedEnd = UnsafeMutableRawPointer(buffer) + owned
                let readEnd = UnsafeMutableRawPointer(buffer) + got
                while p < ownedEnd, let nl = memchr(p, 0x0A, ownedEnd - p) {
                    local.lines += 1
                    let next = nl + 1
                    if next + 4 <= readEnd,
                       next.loadUnaligned(as: UInt32.self) == 0x2424_2424 {   // "$$$$"
                        local.records += 1
                    }
                    p = next
                }
                offset += want
                if let progress {
                    let total = done.add(want)
                    progress(Double(total) / Double(size))
                }
            }
            results[w] = local
        }
        if cancelled.value { throw ScanError.cancelled }

        var total = Counts()
        for w in 0..<workers {
            total.lines += results[w].lines
            total.records += results[w].records
        }
        if startsWithMarker { total.records += 1 }
        return total
    }

    /// Lists the distinct SD data tags (`> <NAME>`), sorted.
    /// - Parameter limitBytes: stop after reading about this many bytes (nil = whole file).
    static func sdTags(_ url: URL, limitBytes: Int? = nil,
                       isCancelled: @escaping @Sendable () -> Bool = { false }) throws -> [String] {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { throw ScanError.cannotOpen(url.path) }
        defer { close(fd) }
        var tags = Set<String>()
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: blockSize)
        defer { buffer.deallocate() }
        var carry = 0                     // bytes of an unfinished line kept at the front
        var offset: off_t = 0
        while true {
            if isCancelled() { throw ScanError.cancelled }
            let got = pread(fd, buffer + carry, blockSize - carry, offset)
            if got <= 0 {
                if carry > 0 { scanTagLine(buffer, carry, into: &tags) }
                break
            }
            offset += off_t(got)
            let filled = carry + got
            var lineStart = 0
            var p = UnsafeMutableRawPointer(buffer)
            let end = UnsafeMutableRawPointer(buffer) + filled
            while p < end, let nl = memchr(p, 0x0A, end - p) {
                let nlIndex = UnsafeMutableRawPointer(nl) - UnsafeMutableRawPointer(buffer)
                if buffer[lineStart] == UInt8(ascii: ">") {
                    scanTagLine(buffer + lineStart, nlIndex - lineStart, into: &tags)
                }
                lineStart = nlIndex + 1
                p = UnsafeMutableRawPointer(nl) + 1
            }
            if let limitBytes, offset >= off_t(limitBytes) { break }   // complete lines only
            carry = filled - lineStart
            if carry == blockSize { carry = 0 }          // absurdly long line: drop it
            if carry > 0 && lineStart > 0 { memmove(buffer, buffer + lineStart, carry) }
        }
        return tags.sorted()
    }

    /// The end offset (exclusive) of every record, in file order, so record `k` is the bytes
    /// `ends[k-1] ..< ends[k]` (from 0 for the first).
    /// - SD files: a record ends after its `$$$$` line. Text after the last `$$$$` that is not
    ///   just whitespace becomes a final record ending at the end of the file.
    /// - Other files (SMILES): one record per line; a last line without a newline is included.
    /// Reads in parallel like `count`.
    static func recordEnds(_ url: URL, sdf: Bool,
                           threads: Int = min(8, ProcessInfo.processInfo.activeProcessorCount),
                           progress: (@Sendable (Double) -> Void)? = nil,
                           isCancelled: @escaping @Sendable () -> Bool = { false }) throws -> [Int] {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { throw ScanError.cannotOpen(url.path) }
        defer { close(fd) }
        var st = stat()
        fstat(fd, &st)
        let size = Int(st.st_size)
        if size == 0 { return [] }
        _ = fcntl(fd, F_RDAHEAD, 1)

        let overlap = 4096                       // lets a "$$$$" line that crosses a block be finished
        let workers = max(1, min(threads, size / blockSize + 1))
        let chunk = (size + workers - 1) / workers
        var perWorker = [[Int]](repeating: [], count: workers)
        let done = ManagedCounter()
        let cancelled = ManagedFlag()
        let lock = NSLock()

        DispatchQueue.concurrentPerform(iterations: workers) { w in
            let start = w * chunk
            let end = min(size, start + chunk)
            guard start < end else { return }
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: blockSize + overlap)
            defer { buffer.deallocate() }
            var local: [Int] = []
            local.reserveCapacity(sdf ? (end - start) / 2000 : (end - start) / 40)
            // An SD record can also start at byte 0 with "$$$$" (an empty record): treat the
            // file start as if preceded by a newline.
            if sdf && start == 0 {
                var first = [UInt8](repeating: 0, count: 4)
                if pread(fd, &first, 4, 0) == 4, first == marker {
                    var line = [UInt8](repeating: 0, count: overlap)
                    let got = pread(fd, &line, overlap, 0)
                    if got > 0, let nl = line[0..<got].firstIndex(of: 0x0A) { local.append(nl + 1) }
                }
            }
            var offset = start
            while offset < end {
                if cancelled.value { return }
                if isCancelled() { cancelled.value = true; return }
                let want = min(blockSize, end - offset)
                let got = pread(fd, buffer, want + overlap, off_t(offset))
                guard got > 0 else { break }
                let owned = min(want, got)
                let base = UnsafeMutableRawPointer(buffer)
                var p = base
                let ownedEnd = base + owned
                let readEnd = base + got
                while p < ownedEnd, let nl = memchr(p, 0x0A, ownedEnd - p) {
                    let next = nl + 1
                    if sdf {
                        if next + 4 <= readEnd, next.loadUnaligned(as: UInt32.self) == 0x2424_2424 {
                            if let eol = memchr(next, 0x0A, readEnd - next) {
                                local.append(offset + (UnsafeMutableRawPointer(eol) + 1 - base))
                            } else {
                                local.append(min(size, offset + (next + 4 - base)))
                            }
                        }
                    } else {
                        local.append(offset + (next - base))
                    }
                    p = next
                }
                offset += want
                if let progress { progress(Double(done.add(want)) / Double(size)) }
            }
            lock.lock(); perWorker[w] = local; lock.unlock()
        }
        if cancelled.value { throw ScanError.cancelled }

        var ends = perWorker.flatMap { $0 }
        // A trailing record without a terminator ($$$$ or newline).
        let last = ends.last ?? 0
        if last < size {
            let tailLength = size - last
            if !sdf {
                ends.append(size)
            } else {
                var tail = [UInt8](repeating: 0, count: min(tailLength, 1 << 16))
                let got = pread(fd, &tail, tail.count, off_t(last))
                let hasText = got > 0 && tail[0..<got].contains { !($0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09) }
                if hasText || tailLength > tail.count { ends.append(size) }
            }
        }
        return ends
    }

    private static func scanTagLine(_ line: UnsafeMutablePointer<UInt8>, _ length: Int, into tags: inout Set<String>) {
        guard length > 2, line[0] == UInt8(ascii: ">") else { return }
        var i = 1
        while i < length && line[i] != UInt8(ascii: "<") { i += 1 }
        let open = i + 1
        // The last ">" ends the name, which may contain others: "> <IC50 (>10 uM)>".
        var j = length - 1
        while j > open && line[j] != UInt8(ascii: ">") { j -= 1 }
        guard i < length, j > open else { return }
        let name = String(utf8OrLatin1: UnsafeBufferPointer(start: line + open, count: j - open))
        tags.insert(name)
    }
}

/// Small thread-safe helpers for the scanner's worker threads.
private final class ManagedCounter: @unchecked Sendable {
    private var total = 0
    private let lock = NSLock()
    func add(_ n: Int) -> Int { lock.lock(); defer { lock.unlock() }; total += n; return total }
}

private final class ManagedFlag: @unchecked Sendable {
    private var flag = false
    private let lock = NSLock()
    var value: Bool {
        get { lock.lock(); defer { lock.unlock() }; return flag }
        set { lock.lock(); flag = newValue; lock.unlock() }
    }
}
