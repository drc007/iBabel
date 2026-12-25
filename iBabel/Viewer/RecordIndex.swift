//
//  RecordIndex.swift
//  iBabel
//
//  Fast random access to the records of a structure file. SD and SMILES-style files
//  are indexed natively (byte offsets), so showing or exporting record 50,000 does not
//  require obabel to read the 49,999 before it. Other formats go through obabel.
//

import Foundation

struct MoleculeRecord: Identifiable, Hashable {
    let id: Int                 // unique across the viewer
    let fileIndex: Int          // 1-based record number within its file
    let name: String
    var smiles: String          // filled for SMILES files (and edited records); empty otherwise
    let source: URL
    /// MDL molfile of the structure after editing in Ketcher; nil = unchanged.
    var editedMolfile: String? = nil

    var isEdited: Bool { editedMolfile != nil }
    var editMark: String { isEdited ? "✎" : "" }
}

enum MolfileEdit {
    /// The molfile with `name` as its title line, cut after "M  END".
    static func normalised(_ molfile: String, name: String) -> String {
        var lines = molfile.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if let end = lines.firstIndex(where: { $0.hasPrefix("M  END") }) { lines = Array(lines[...end]) }
        if lines.isEmpty { return molfile }
        lines[0] = name
        return lines.joined(separator: "\n") + "\n"
    }

    /// An SD record with the edited structure and the original record's data fields.
    static func sdRecord(edited molfile: String, original: String?, name: String) -> String {
        var record = normalised(molfile, name: name)
        if let original, let range = original.range(of: "M  END") {
            var tail = String(original[range.upperBound...])
            if tail.hasPrefix("\r\n") { tail.removeFirst(2) } else if tail.hasPrefix("\n") { tail.removeFirst() }
            record += tail
        }
        if !record.contains("$$$$") { record += "$$$$\n" }
        return record.hasSuffix("\n") ? record : record + "\n"
    }
}

final class RecordIndex: @unchecked Sendable {
    enum Kind { case sdf, lines, other }

    let url: URL
    let kind: Kind
    let format: String           // obabel format code, "" = from extension
    private(set) var offsets: [UInt64] = []   // start of each record; last element = file end

    init(url: URL, format: String = "") {
        self.url = url
        self.format = format
        let code = (format.isEmpty ? url.pathExtension : format).lowercased()
        if ["sdf", "sd", "mol", "mdl"].contains(code) { kind = .sdf }
        else if ["smi", "smiles", "can", "inchi"].contains(code) { kind = .lines }
        else { kind = .other }
    }

    var count: Int { max(0, offsets.count - 1) }

    /// Indexes the file and returns the records' names (and SMILES for SMILES files).
    func load(firstID: Int) async throws -> [MoleculeRecord] {
        switch kind {
        case .sdf, .lines:
            return try await Task.detached { try self.scanNative(firstID: firstID) }.value
        case .other:
            var args: [String] = []
            if !format.isEmpty { args.append("-i" + format) }
            args += [url.path, "-otxt"]
            let result = try await OpenBabel.runChecked(args)
            return result.output.split(separator: "\n", omittingEmptySubsequences: false)
                .dropLast(result.output.hasSuffix("\n") ? 1 : 0)
                .enumerated().map { i, name in
                    MoleculeRecord(id: firstID + i, fileIndex: i + 1,
                                   name: name.isEmpty ? "mol\(i + 1)" : String(name), smiles: "", source: url)
                }
        }
    }

    private func scanNative(firstID: Int) throws -> [MoleculeRecord] {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        var records: [MoleculeRecord] = []
        var offs: [UInt64] = []
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            let n = raw.count
            var lineStart = 0
            var recordStart = 0
            var atRecordStart = true
            func line(_ a: Int, _ b: Int) -> String {
                var end = b
                if end > a && base[end - 1] == 0x0D { end -= 1 }
                return String(utf8OrLatin1: UnsafeBufferPointer(start: base + a, count: max(0, end - a)))
            }
            while lineStart < n {
                var lineEnd = lineStart
                if let p = memchr(base + lineStart, 0x0A, n - lineStart) {
                    lineEnd = UnsafeRawPointer(p) - UnsafeRawPointer(base)
                } else { lineEnd = n }
                let next = min(n, lineEnd + 1)
                switch kind {
                case .sdf:
                    if atRecordStart {
                        recordStart = lineStart
                        offs.append(UInt64(recordStart))
                        let i = records.count
                        let name = line(lineStart, lineEnd).trimmingCharacters(in: .whitespaces)
                        records.append(MoleculeRecord(id: firstID + i, fileIndex: i + 1,
                                                      name: name.isEmpty ? "mol\(i + 1)" : name,
                                                      smiles: "", source: url))
                        atRecordStart = false
                    }
                    if lineEnd - lineStart >= 4 && base[lineStart] == 0x24 && base[lineStart + 1] == 0x24
                        && base[lineStart + 2] == 0x24 && base[lineStart + 3] == 0x24 {
                        atRecordStart = true
                    }
                case .lines:
                    let text = line(lineStart, lineEnd)
                    if !text.trimmingCharacters(in: .whitespaces).isEmpty {
                        offs.append(UInt64(lineStart))
                        let i = records.count
                        let parts = text.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
                        let smiles = parts.first.map(String.init) ?? ""
                        let name = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
                        records.append(MoleculeRecord(id: firstID + i, fileIndex: i + 1,
                                                      name: name.isEmpty ? "mol\(i + 1)" : name,
                                                      smiles: smiles, source: url))
                    }
                case .other: break
                }
                lineStart = next
            }
            offs.append(UInt64(n))
        }
        // Drop a final "record" that is only whitespace (e.g. after the last $$$$).
        if kind == .sdf, records.count > 0, offs.count >= 2 {
            let a = Int(offs[offs.count - 2]), b = Int(offs[offs.count - 1])
            let tail = data[a..<b]
            if tail.allSatisfy({ $0 == 0x0A || $0 == 0x0D || $0 == 0x20 || $0 == 0x09 }) {
                records.removeLast()
                offs.removeLast()       // the whitespace tail's start becomes the last record's end
            }
        }
        offsets = offs
        return records
    }

    /// The text of record `fileIndex` (1-based) for natively indexed files, with "\n" line ends.
    func rawRecord(_ fileIndex: Int) throws -> String? {
        try rawData(fileIndex).map { RecordText($0).text }
    }

    /// The bytes of record `fileIndex` (1-based) for natively indexed files.
    func rawData(_ fileIndex: Int) throws -> Data? {
        guard kind != .other, fileIndex >= 1, fileIndex < offsets.count else { return nil }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: offsets[fileIndex - 1])
        let length = Int(offsets[fileIndex] - offsets[fileIndex - 1])
        var data = try handle.read(upToCount: length) ?? Data()
        if kind == .lines, let nl = data.firstIndex(of: 0x0A) {
            data = data[..<data.index(after: nl)]      // one line only, not the blank lines after it
        }
        return data
    }

    /// The record as SD bytes for export: copied from an SD file as it is, with the edited
    /// structure if there is one, or converted by obabel from other formats.
    func sdData(for record: MoleculeRecord) async throws -> Data {
        let raw = kind == .sdf ? try rawData(record.fileIndex) : nil
        if let mol = record.editedMolfile {
            guard let raw else { return Data(MolfileEdit.sdRecord(edited: mol, original: nil, name: record.name).utf8) }
            let source = RecordText(raw)
            return source.data(MolfileEdit.sdRecord(edited: mol, original: source.text, name: record.name))
        }
        if var raw {
            if raw.last != 0x0A { raw.append(0x0A) }
            return raw
        }
        let (args, stdin) = try obabelInput(record.fileIndex)
        return try await OpenBabel.runChecked(args + ["-osdf"], stdin: stdin).stdout
    }

    /// obabel arguments that read record `fileIndex`: from stdin when it can be extracted
    /// natively, otherwise with -f/-l on the file. Returns (args, stdin).
    func obabelInput(_ fileIndex: Int) throws -> (args: [String], stdin: Data?) {
        if let raw = try rawData(fileIndex) {
            let code = kind == .sdf ? "sdf" : (format.isEmpty ? url.pathExtension.lowercased() : format)
            return (["-i" + code, "-"], raw)
        }
        var args: [String] = []
        if !format.isEmpty { args.append("-i" + format) }
        args += [url.path, "-f", "\(fileIndex)", "-l", "\(fileIndex)"]
        return (args, nil)
    }

    /// File indexes (1-based) of records matching (or not matching) a SMARTS pattern,
    /// or passing an obabel --filter expression.
    func matching(smarts: String?, exclude: Bool, filter: String?) async throws -> Set<Int> {
        var args: [String] = []
        var stdin: Data?
        if kind == .lines {
            // obabel stops reading SMILES at a blank line, so pass only the indexed lines.
            var lines = Data()
            for i in 1...max(1, count) {
                guard let line = try rawData(i) else { continue }
                lines.append(line)
                if line.last != 0x0A { lines.append(0x0A) }
            }
            stdin = lines
            let code = format.isEmpty ? url.pathExtension.lowercased() : format
            args += ["-i" + code, "-"]
        } else {
            if !format.isEmpty { args.append("-i" + format) }
            args.append(url.path)
        }
        args += ["-otxt", "--addinindex"]   // title + " <index>"; the index is the last word
        if let smarts, !smarts.isEmpty { args += [exclude ? "-v" : "-s", smarts] }
        if let filter, !filter.isEmpty { args += ["--filter", filter] }
        let result = try await OpenBabel.runChecked(args, stdin: stdin)
        return Set(result.output.split(separator: "\n").compactMap { line in
            line.split(separator: " ").last.flatMap { Int($0) }
        })
    }
}
