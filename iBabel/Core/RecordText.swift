//
//  RecordText.swift
//  iBabel
//
//  The text of a record from an SD or SMILES file, whatever its line ends and encoding.
//  Tools work on text whose lines end in "\n"; the result is written back with the record's
//  own line ends (Windows files use "\r\n") and encoding (UTF-8, or Latin-1 in older files).
//
//  Swift treats "\r\n" as one Character that equals neither "\r" nor "\n", so code that looks
//  for "\n" in a Windows file's text finds nothing. Read records through this type instead.
//

import Foundation

extension String {
    /// UTF-8 text, or Latin-1 if the bytes aren't valid UTF-8.
    init(utf8OrLatin1 bytes: UnsafeBufferPointer<UInt8>) {
        self = String.utf8(bytes) ?? String.latin1(bytes)
    }

    init(utf8OrLatin1 data: Data) {
        self = data.withUnsafeBytes { String(utf8OrLatin1: $0.bindMemory(to: UInt8.self)) }
    }

    fileprivate static func utf8(_ bytes: UnsafeBufferPointer<UInt8>) -> String? {
        var s = String(decoding: bytes, as: UTF8.self)
        guard hasNonASCII(UnsafeRawBufferPointer(bytes)) else { return s }
        // Decoding replaces invalid bytes, so the text is only right if it gives the same bytes back.
        let same = s.withUTF8 { $0.count == bytes.count && memcmp($0.baseAddress, bytes.baseAddress, bytes.count) == 0 }
        return same ? s : nil
    }

    /// Whether any byte is outside ASCII, checked eight at a time.
    fileprivate static func hasNonASCII(_ raw: UnsafeRawBufferPointer) -> Bool {
        var i = 0
        while i + 8 <= raw.count {
            if raw.loadUnaligned(fromByteOffset: i, as: UInt64.self) & 0x8080_8080_8080_8080 != 0 { return true }
            i += 8
        }
        while i < raw.count { if raw[i] >= 0x80 { return true }; i += 1 }
        return false
    }

    fileprivate static func latin1(_ bytes: UnsafeBufferPointer<UInt8>) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: bytes.lazy.map { Unicode.Scalar($0) })
        return String(scalars)
    }

    /// The text as Latin-1 bytes; nil if it has characters Latin-1 lacks.
    var latin1Data: Data? {
        if utf8.count == unicodeScalars.count { return Data(utf8) }       // ASCII
        var out = Data(capacity: utf8.count)
        for s in unicodeScalars {
            guard s.value < 0x100 else { return nil }
            out.append(UInt8(s.value))
        }
        return out
    }
}

struct RecordText: Sendable {
    /// The record with every line ending in "\n".
    let text: String
    private let original: Data
    private let crlf: Bool
    private let latin1: Bool

    /// - Parameter latin1File: the encoding of the rest of the file, for text added to a record
    ///   that is plain ASCII itself (see `FileScanner.isLatin1`).
    init(_ data: Data, latin1File: Bool = false) {
        original = data
        var latin1 = latin1File, crlf = false
        text = data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> String in
            let bytes = raw.bindMemory(to: UInt8.self)
            func decode(_ b: UnsafeBufferPointer<UInt8>) -> String {
                if let s = String.utf8(b) {
                    if String.hasNonASCII(UnsafeRawBufferPointer(b)) { latin1 = false }
                    return s
                }
                latin1 = true
                return String.latin1(b)
            }
            guard let base = raw.baseAddress, memchr(base, 0x0D, raw.count) != nil else { return decode(bytes) }
            // Copy line by line, leaving out the "\r" of each "\r\n".
            let n = raw.count
            var lines: [UInt8] = []
            lines.reserveCapacity(n)
            var pairs = 0, all = 0, start = 0
            while start < n {
                guard let p = memchr(base + start, 0x0A, n - start) else {
                    lines.append(contentsOf: UnsafeBufferPointer(rebasing: bytes[start ..< n])); break
                }
                let nl = UnsafeRawPointer(p) - base
                let pair = nl > start && bytes[nl - 1] == 0x0D
                lines.append(contentsOf: UnsafeBufferPointer(rebasing: bytes[start ..< (pair ? nl - 1 : nl)]))
                lines.append(0x0A)
                all += 1
                if pair { pairs += 1 }
                start = nl + 1
            }
            crlf = pairs * 2 > all
            return lines.withUnsafeBufferPointer(decode)
        }
        self.latin1 = latin1
        self.crlf = crlf
    }

    /// The bytes to write for `edited`, a changed copy of `text`. An unchanged record gives its
    /// original bytes.
    func data(_ edited: String) -> Data {
        if edited == text { return original }
        let out = (latin1 ? edited.latin1Data : nil) ?? Data(edited.utf8)
        return crlf ? Self.withCRLF(out) : out
    }

    private static func withCRLF(_ data: Data) -> Data {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Data in
            guard let base = raw.baseAddress else { return Data() }
            let n = raw.count
            var out = Data(capacity: n + n / 16)
            var start = 0
            while start < n {
                guard let p = memchr(base + start, 0x0A, n - start) else {
                    out.append(contentsOf: UnsafeRawBufferPointer(rebasing: raw[start ..< n])); break
                }
                let nl = UnsafeRawPointer(p) - base
                out.append(contentsOf: UnsafeRawBufferPointer(rebasing: raw[start ..< nl]))
                out.append(0x0D); out.append(0x0A)
                start = nl + 1
            }
            return out
        }
    }
}

extension FileScanner {
    /// True if the file has text that isn't valid UTF-8, so is taken to be Latin-1.
    static func isLatin1(_ url: URL) throws -> Bool {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        return try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
            guard let base = raw.baseAddress else { return false }
            let bytes = raw.bindMemory(to: UInt8.self)
            let n = raw.count
            var i = 0, nextCheck = 0
            while i < n {
                if i >= nextCheck { try Task.checkCancellation(); nextCheck = i + 1 << 26 }
                // ASCII, eight bytes at a time.
                if i + 8 <= n, raw.loadUnaligned(fromByteOffset: i, as: UInt64.self) & 0x8080_8080_8080_8080 == 0 { i += 8; continue }
                guard let high = (i ..< min(n, i + 8)).first(where: { bytes[$0] >= 0x80 }) else { i += 8; continue }
                // Check to the end of the line; characters never span lines.
                let end = memchr(base + high, 0x0A, n - high).map { UnsafeRawPointer($0) - base } ?? n
                if String.utf8(UnsafeBufferPointer(rebasing: bytes[high ..< end])) == nil { return true }
                i = end + 1
            }
            return false
        }
    }
}
