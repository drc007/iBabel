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
                    return String(utf8OrLatin1: data)
                }
            }
            data.append(chunk)
        }
        return String(utf8OrLatin1: data)
    }

    /// The pieces `split` would write for a file, in order. SD files split after `$$$$` lines;
    /// other files split by lines (one molecule per line, e.g. SMILES). Anything after the
    /// last record (blank lines) goes with the last piece.
    struct SplitPlan: Sendable {
        let input: URL
        var pieces: [(file: URL, bytes: Range<Int>)]

        /// Files that are already there and would be replaced.
        var existing: [URL] { pieces.map(\.file).filter { FileManager.default.fileExists(atPath: $0.path) } }
    }

    /// Pieces are named name_001.ext, name_002.ext … next to the input, or in `outputFolder`.
    static func splitPlan(_ url: URL, recordsPerFile size: Int, outputFolder: URL? = nil) throws -> SplitPlan {
        precondition(size > 0)
        let ext = url.pathExtension
        let isSD = RandomSelection.sdfExtensions.contains(ext.lowercased())
        let folder = outputFolder ?? url.deletingLastPathComponent()
        let base = url.deletingPathExtension().lastPathComponent
        let ends = try FileScanner.recordEnds(url, sdf: isSD)
        var plan = SplitPlan(input: url, pieces: [])
        var start = 0
        for first in stride(from: 0, to: ends.count, by: size) {
            let last = first + size >= ends.count
            let end = last ? RandomSelection.fileSize(url) : ends[first + size - 1]
            let name = String(format: "%@_%03d", base, plan.pieces.count + 1) + (ext.isEmpty ? "" : "." + ext)
            plan.pieces.append((folder.appendingPathComponent(name), start ..< end))
            start = end
        }
        return plan
    }

    /// Writes the pieces and returns the files. Without `replacing` it writes nothing if any of
    /// them is already there.
    @discardableResult
    static func split(_ plan: SplitPlan, replacing: Bool = false) throws -> [URL] {
        if !replacing, let file = plan.existing.first {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: file.path])
        }
        let input = try FileHandle(forReadingFrom: plan.input)
        defer { try? input.close() }
        for (file, bytes) in plan.pieces {
            // Each piece appears only when complete.
            let partial = file.deletingLastPathComponent().appendingPathComponent(".\(file.lastPathComponent).\(UUID().uuidString.prefix(8)).partial")
            guard FileManager.default.createFile(atPath: partial.path, contents: nil) else {
                throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: file.path])
            }
            do {
                let out = try FileHandle(forWritingTo: partial)
                defer { try? out.close() }
                try input.seek(toOffset: UInt64(bytes.lowerBound))
                var left = bytes.count
                while left > 0 {
                    let more = try autoreleasepool { () -> Int in
                        guard let chunk = try input.read(upToCount: min(left, 4 << 20)), !chunk.isEmpty else { return 0 }
                        try out.write(contentsOf: chunk)
                        return chunk.count
                    }
                    guard more > 0 else { throw CocoaError(.fileReadCorruptFile) }      // shortened since it was indexed
                    left -= more
                }
                try out.close()
                if replacing, FileManager.default.fileExists(atPath: file.path) {
                    _ = try FileManager.default.replaceItemAt(file, withItemAt: partial)
                } else {
                    try FileManager.default.moveItem(at: partial, to: file)             // fails if it has appeared since
                }
            } catch {
                try? FileManager.default.removeItem(at: partial)
                throw error
            }
        }
        return plan.pieces.map(\.file)
    }
}
