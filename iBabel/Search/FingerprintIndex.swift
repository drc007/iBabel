//
//  FingerprintIndex.swift
//  iBabel
//
//  Reads an Open Babel fastsearch (.fs) index directly, so iBabel can compare many query
//  molecules with a whole database in one pass instead of running obabel once per query.
//
//  Layout of a .fs file (little-endian, confirmed against indexes built by Open Babel 3.2.1):
//
//      0   UInt32  header length (283)
//      4   UInt32  number of entries
//      8   UInt32  32-bit words per fingerprint (FP2 = 32, ECFP2 = 128)
//      12  char[16]   fingerprint id, NUL padded ("FP2", "ECFP2", …)
//      28  char[255]  name of the file it was built from, NUL padded
//      284 UInt32[entries * words]   the fingerprints
//      …   UInt64[entries]           the byte offset of each record in that file
//
//  The struct is padded to a 4-byte boundary, so the data starts at 284 rather than 283; the
//  reader works the start out from the file size and refuses anything that doesn't add up.
//

import Foundation

enum FingerprintIndexError: LocalizedError {
    case cannotOpen(String)
    case notAnIndex(String)
    case empty(String)
    case noQueries
    case mismatch(index: String, data: String)

    var errorDescription: String? {
        switch self {
        case .cannotOpen(let p): return "Could not read the index \(p)."
        case .notAnIndex(let p): return "\(p) is not an Open Babel fastsearch index, or was built by a different version."
        case .empty(let p): return "The index \(p) holds no fingerprints."
        case .noQueries: return "No molecules could be read from the query file."
        case .mismatch(let i, let d): return "The index \(i) does not match \(d); rebuild it."
        }
    }
}

/// One query matching one database record.
struct FingerprintHit: Sendable {
    var query: Int32
    var record: Int32
    var score: Float
}

/// A fastsearch index, memory-mapped so a multi-gigabyte index is paged rather than loaded.
struct FingerprintIndex: @unchecked Sendable {
    let url: URL
    let entries: Int
    let words: Int
    let fingerprintID: String
    let dataFileName: String
    private let data: Data
    private let bitsStart: Int
    private let seekStart: Int

    static let headerSize = 284

    init(url: URL) throws {
        self.url = url
        guard let d = try? Data(contentsOf: url, options: .mappedIfSafe), d.count > Self.headerSize else {
            throw FingerprintIndexError.cannotOpen(url.lastPathComponent)
        }
        data = d
        func u32(_ at: Int) -> Int { Int(d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: at, as: UInt32.self) }) }
        let headerLength = u32(0)
        entries = u32(4)
        words = u32(8)
        guard headerLength == 283 || headerLength == Self.headerSize, words > 0, words <= 4096, entries > 0 else {
            throw entries == 0 ? FingerprintIndexError.empty(url.lastPathComponent)
                               : FingerprintIndexError.notAnIndex(url.lastPathComponent)
        }
        func text(_ at: Int, _ length: Int) -> String {
            let bytes = d[(d.startIndex + at) ..< (d.startIndex + at + length)].prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }
        fingerprintID = text(12, 16)
        dataFileName = text(28, 255)
        // The fingerprints and the seek table fill the rest of the file exactly.
        bitsStart = d.count - entries * (words * 4 + 8)
        seekStart = bitsStart + entries * words * 4
        guard bitsStart == Self.headerSize else { throw FingerprintIndexError.notAnIndex(url.lastPathComponent) }
    }

    /// The byte offset of record `i` in the data file the index was built from.
    func offset(of i: Int) -> Int {
        Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: seekStart + i * 8, as: UInt64.self) })
    }

    var offsets: [Int] { (0 ..< entries).map { offset(of: $0) } }

    /// The fingerprint of entry `i` as 32-bit words (used by the tests and for small sets).
    func fingerprint(of i: Int) -> [UInt32] {
        data.withUnsafeBytes { raw in
            (0 ..< words).map { raw.loadUnaligned(fromByteOffset: bitsStart + (i * words + $0) * 4, as: UInt32.self) }
        }
    }

    /// Bits set in each fingerprint, used to skip pairs that cannot reach the threshold.
    func popcounts() -> [UInt32] {
        data.withUnsafeBytes { raw -> [UInt32] in
            (0 ..< entries).map { i in
                var n: UInt32 = 0
                for w in 0 ..< words {
                    n += UInt32(raw.loadUnaligned(fromByteOffset: bitsStart + (i * words + w) * 4, as: UInt32.self).nonzeroBitCount)
                }
                return n
            }
        }
    }

    /// Runs the whole fingerprint block through `body` as 32-bit words.
    func withFingerprints<T>(_ body: (UnsafePointer<UInt32>) throws -> T) rethrows -> T {
        try data.withUnsafeBytes { raw in
            try body(UnsafeRawPointer(raw.baseAddress! + bitsStart).assumingMemoryBound(to: UInt32.self))
        }
    }

    /// Every (query, record) pair reaching `threshold`, in query then record order.
    ///
    /// A score exactly equal to the threshold counts as a hit. (Open Babel's own `-at` keeps only
    /// scores above it, so iBabel can return a few more molecules at round thresholds.)
    ///
    /// The database is split into chunks compared on all cores at once; each chunk keeps its own
    /// hits, so the result does not depend on how the work was shared out. Pairs whose bit counts
    /// make the threshold unreachable (Tanimoto ≤ min/max) are skipped without comparing.
    static func search(queries: FingerprintIndex, database: FingerprintIndex,
                       threshold: Double, maxPerQuery: Int? = nil,
                       isCancelled: @escaping @Sendable () -> Bool = { false },
                       progress: @escaping @Sendable (Double) -> Void = { _ in }) throws -> [FingerprintHit] {
        guard queries.entries > 0 else { throw FingerprintIndexError.noQueries }
        guard queries.words == database.words, queries.fingerprintID == database.fingerprintID else {
            throw FingerprintIndexError.mismatch(index: database.url.lastPathComponent,
                                                 data: queries.url.lastPathComponent)
        }
        let words = database.words
        let nq = queries.entries, nd = database.entries
        let qCounts = queries.popcounts(), dCounts = database.popcounts()
        let t = Float(threshold)

        let chunk = max(2_000, nd / (ProcessInfo.processInfo.activeProcessorCount * 8))
        let chunks = (nd + chunk - 1) / chunk
        let collector = HitCollector(chunks: chunks, total: chunks, progress: progress)

        queries.withFingerprints { qBits in
            database.withFingerprints { dBits in
                DispatchQueue.concurrentPerform(iterations: chunks) { c in
                    if isCancelled() { return }
                    var found: [FingerprintHit] = []
                    let lower = c * chunk, upper = min(nd, lower + chunk)
                    for q in 0 ..< nq {
                        let qc = qCounts[q]
                        guard qc > 0 else { continue }
                        let qp = qBits + q * words
                        // Only bit counts within this range can reach the threshold.
                        let low = UInt32((Float(qc) * t).rounded(.up))
                        let high = qc == 0 ? 0 : UInt32(min(Float(UInt32.max), (Float(qc) / t).rounded(.down)))
                        for d in lower ..< upper {
                            let dc = dCounts[d]
                            if dc < low || dc > high { continue }
                            let dp = dBits + d * words
                            var common: UInt32 = 0
                            for w in 0 ..< words { common += UInt32((qp[w] & dp[w]).nonzeroBitCount) }
                            let union = qc + dc - common
                            guard union > 0 else { continue }
                            let score = Float(common) / Float(union)
                            if score >= t { found.append(FingerprintHit(query: Int32(q), record: Int32(d), score: score)) }
                        }
                    }
                    collector.add(found)
                }
            }
        }
        if isCancelled() { throw CancellationError() }

        var hits = collector.hits
        hits.sort { ($0.query, $0.record) < ($1.query, $1.record) }
        if let cap = maxPerQuery, cap > 0 { hits = capped(hits, perQuery: cap) }
        return hits
    }

    /// Keeps the best `cap` hits of each query (ties broken by record order).
    static func capped(_ hits: [FingerprintHit], perQuery cap: Int) -> [FingerprintHit] {
        var out: [FingerprintHit] = []
        var i = 0
        while i < hits.count {
            var j = i
            while j < hits.count, hits[j].query == hits[i].query { j += 1 }
            var group = Array(hits[i ..< j])
            if group.count > cap {
                group.sort { ($0.score, -Float($0.record)) > ($1.score, -Float($1.record)) }
                group = Array(group.prefix(cap)).sorted { $0.record < $1.record }
            }
            out += group
            i = j
        }
        return out
    }

    /// Gathers each chunk's hits under a lock and reports how far the search has got.
    private final class HitCollector: @unchecked Sendable {
        private let lock = NSLock()
        private var done = 0
        private let total: Int
        private let progress: @Sendable (Double) -> Void
        var hits: [FingerprintHit] = []

        init(chunks: Int, total: Int, progress: @escaping @Sendable (Double) -> Void) {
            self.total = max(1, total)
            self.progress = progress
            hits.reserveCapacity(chunks * 8)
        }

        func add(_ found: [FingerprintHit]) {
            lock.lock()
            hits += found
            done += 1
            let fraction = Double(done) / Double(total)
            lock.unlock()
            progress(fraction)
        }
    }
}
