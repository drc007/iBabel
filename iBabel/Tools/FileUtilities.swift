//
//  FileUtilities.swift
//  iBabel
//
//  Native replacements for the old shell utilities (head, split) used by the Tools tab.
//

import Foundation

enum FileUtilities {

    /// The first `count` lines of a file, read without loading the whole file.
    static func head(_ url: URL, lines count: Int) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        var newlines = 0
        while newlines < count, let chunk = try handle.read(upToCount: 1 << 16), !chunk.isEmpty {
            for (i, byte) in chunk.enumerated() where byte == 0x0A {
                newlines += 1
                if newlines == count {
                    data.append(chunk.prefix(i + 1))
                    return String(decoding: data, as: UTF8.self)
                }
            }
            data.append(chunk)
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Splits a file into pieces of `size` records. SD files split after `$$$$` lines;
    /// other files split by lines (one molecule per line, e.g. SMILES).
    /// Pieces are written next to the input as name_001.ext, name_002.ext …
    /// Returns the files written.
    static func split(_ url: URL, recordsPerFile size: Int, outputFolder: URL? = nil,
                      isCancelled: () -> Bool = { false }) throws -> [URL] {
        precondition(size > 0)
        let ext = url.pathExtension
        let isSD = ["sdf", "sd", "mol", "mdl"].contains(ext.lowercased())
        let folder = outputFolder ?? url.deletingLastPathComponent()
        let base = url.deletingPathExtension().lastPathComponent

        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        var written: [URL] = []
        var out: FileHandle?
        var inPiece = 0
        var pending = Data()
        var outBuffer = Data()

        func openNext() throws {
            try flush(); try out?.close()
            let name = String(format: "%@_%03d", base, written.count + 1) + (ext.isEmpty ? "" : "." + ext)
            let file = folder.appendingPathComponent(name)
            FileManager.default.createFile(atPath: file.path, contents: nil)
            out = try FileHandle(forWritingTo: file)
            written.append(file)
            inPiece = 0
        }
        func flush() throws {
            if !outBuffer.isEmpty { try out?.write(contentsOf: outBuffer); outBuffer.removeAll(keepingCapacity: true) }
        }

        func handle(line: Data) throws {
            if out == nil || inPiece >= size { try openNext() }
            outBuffer.append(line)
            if outBuffer.count > 1 << 20 { try flush() }
            let isRecordEnd = isSD ? line.starts(with: [0x24, 0x24, 0x24, 0x24]) : true
            if isRecordEnd { inPiece += 1 }
        }

        while let chunk = try input.read(upToCount: 1 << 20), !chunk.isEmpty {
            if isCancelled() { break }
            pending.append(chunk)
            var start = pending.startIndex
            while let nl = pending[start...].firstIndex(of: 0x0A) {
                try handle(line: pending[start...nl])
                start = pending.index(after: nl)
            }
            pending.removeSubrange(pending.startIndex..<start)
        }
        if !pending.isEmpty { try handle(line: pending) }
        try flush()
        try out?.close()
        return written
    }
}
