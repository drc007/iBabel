//
//  SDFieldRename.swift
//  iBabel
//
//  Renames the data fields of an SD file (Tools ▸ File utilities). Only the names in the
//  `> <NAME>` lines change; every other byte is copied as it is.
//

import SwiftUI

enum SDFieldRename {

    struct Outcome: Equatable, Sendable {
        var records = 0
        var headers = 0              // `> <NAME>` lines changed
    }

    /// `<input>_updated.<ext>`, next to the input.
    static func outputURL(for input: URL) -> URL {
        let ext = input.pathExtension
        let name = input.deletingPathExtension().lastPathComponent + "_updated" + (ext.isEmpty ? "" : "." + ext)
        return input.deletingLastPathComponent().appendingPathComponent(name)
    }

    /// Why the new names can't be used, or nil if they can. `names` are (current, new) pairs
    /// for every field in the file.
    static func problem(_ names: [(old: String, new: String)]) -> String? {
        var seen = Set<String>()
        for (old, new) in names {
            if new.isEmpty { return "Enter a name for “\(old)”." }
            if new != old, new.contains(where: { $0 == "<" || $0 == ">" || $0.isNewline }) {
                return "“\(new)” can't contain < or >."
            }
            if !seen.insert(new).inserted { return "Two fields can't both be called “\(new)”." }
        }
        return nil
    }

    /// The file's data fields in the order they first appear.
    static func fields(of url: URL) async throws -> [SDFieldSummary] {
        try await SDFields.summaries(url, offsets: offsets(url))
    }

    /// Writes `input` to `output` with the fields renamed (current name → new name). All the
    /// names change in one pass, so two fields can swap names. `output` appears only when complete.
    static func run(_ input: URL, output: URL, names: [String: String]) async throws -> Outcome {
        guard input.standardizedFileURL != output.standardizedFileURL else { throw CocoaError(.fileWriteFileExists) }
        let offsets = try await offsets(input)
        let partial = output.appendingPathExtension("partial")
        let work = Task.detached { () throws -> Outcome in
            // New names are written in the file's own encoding.
            let latin1 = try names.values.contains { $0.utf8.contains { $0 >= 0x80 } } && FileScanner.isLatin1(input)
            let names = names.mapValues { (latin1 ? $0.latin1Data : nil) ?? Data($0.utf8) }
            let data = try Data(contentsOf: input, options: .alwaysMapped)
            let last = offsets.last ?? 0
            guard last <= data.count else { throw CocoaError(.fileReadCorruptFile) }
            guard FileManager.default.createFile(atPath: partial.path, contents: nil) else {
                throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: output.path])
            }
            var finished = false
            defer { if !finished { try? FileManager.default.removeItem(at: partial) } }
            let out = try FileHandle(forWritingTo: partial)
            defer { try? out.close() }
            var outcome = Outcome(records: max(0, offsets.count - 1))

            // Runs of records of about 4 MB are rewritten in parallel and written in order.
            var runs: [Range<Int>] = []
            var start = 0
            for i in offsets.indices.dropFirst() where offsets[i] - offsets[start] >= 4 << 20 || i == offsets.count - 1 {
                runs.append(start..<i); start = i
            }
            let threads = max(1, min(8, ProcessInfo.processInfo.activeProcessorCount))
            for first in stride(from: 0, to: runs.count, by: threads) {
                try Task.checkCancellation()
                let batch = Array(runs[first..<min(runs.count, first + threads)])
                var parts = [(data: Data, headers: Int)](repeating: (Data(), 0), count: batch.count)
                let lock = NSLock()
                data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                    nonisolated(unsafe) let bytes = raw.bindMemory(to: UInt8.self)   // read-only
                    DispatchQueue.concurrentPerform(iterations: batch.count) { w in
                        let part = rewrite(bytes, batch[w].map { offsets[$0]..<offsets[$0 + 1] }, names)
                        lock.lock(); parts[w] = part; lock.unlock()
                    }
                }
                for p in parts { try out.write(contentsOf: p.data); outcome.headers += p.headers }
            }
            // Blank lines after the last record.
            if last < data.count { try out.write(contentsOf: data[last...]) }
            try out.close()
            if FileManager.default.fileExists(atPath: output.path) {
                _ = try FileManager.default.replaceItemAt(output, withItemAt: partial)
            } else {
                try FileManager.default.moveItem(at: partial, to: output)
            }
            finished = true
            return outcome
        }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }

    private static func rewrite(_ bytes: SDFields.Bytes, _ records: [Range<Int>],
                                _ names: [String: Data]) -> (data: Data, headers: Int) {
        guard let first = records.first?.lowerBound, let end = records.last?.upperBound else { return (Data(), 0) }
        var out = Data(capacity: end - first + 4096)
        var copied = first, headers = 0
        for r in records {
            SDFields.forEach(in: SDFields.Bytes(rebasing: bytes[r]), wanted: { _ in false }, header: { name, range in
                guard let new = names[name] else { return }
                out.append(SDFields.Bytes(rebasing: bytes[copied..<(r.lowerBound + range.lowerBound)]))
                out.append(new)
                copied = r.lowerBound + range.upperBound
                headers += 1
            }, visit: { _, _ in })
        }
        out.append(SDFields.Bytes(rebasing: bytes[copied..<end]))
        return (out, headers)
    }

    /// Record boundaries: record k is offsets[k] ..< offsets[k + 1].
    private static func offsets(_ url: URL) async throws -> [Int] {
        let work = Task.detached {
            [0] + (try FileScanner.recordEnds(url, sdf: true, isCancelled: { Task.isCancelled }))
        }
        return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
    }
}

/// The dialog listing every data field with an editable new name.
struct SDFieldRenameView: View {
    let input: URL
    let fields: [SDFieldSummary]
    /// Called with current name → new name for the fields that changed.
    let save: ([String: String]) -> Void
    let cancel: () -> Void
    @State private var newNames: [String]

    init(input: URL, fields: [SDFieldSummary], save: @escaping ([String: String]) -> Void, cancel: @escaping () -> Void) {
        self.input = input
        self.fields = fields
        self.save = save
        self.cancel = cancel
        var names = fields.map(\.name)
        #if DEBUG
        for pair in (ProcessInfo.processInfo.environment["IBABEL_RENAME"] ?? "").components(separatedBy: "|") {
            let p = pair.components(separatedBy: "=")
            if p.count == 2, let i = names.firstIndex(of: p[0]) { names[i] = p[1] }
        }
        #endif
        _newNames = State(initialValue: names)
    }

    private var pairs: [(old: String, new: String)] {
        zip(fields, newNames).map { ($0.name, $1.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    var body: some View {
        let pairs = self.pairs
        let changed = pairs.filter { $0.old != $0.new }
        let problem = SDFieldRename.problem(pairs)
        VStack(alignment: .leading, spacing: 10) {
            Text("Rename SD fields in \(input.lastPathComponent)").font(.headline)
            Text("Type a new name for any field. The result is saved as \(SDFieldRename.outputURL(for: input).lastPathComponent) in the same folder; the original file is not changed.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("Current name").frame(width: 170, alignment: .leading)
                Text("New name").frame(width: 200, alignment: .leading)
                Text("Example value")
            }
            .font(.caption.bold()).foregroundStyle(.secondary).padding(.horizontal, 8)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(fields.indices, id: \.self) { i in
                        HStack {
                            Text(fields[i].name).lineLimit(1).truncationMode(.middle)
                                .frame(width: 170, alignment: .leading).help(fields[i].name)
                            TextField(fields[i].name, text: $newNames[i])
                                .textFieldStyle(.roundedBorder).frame(width: 200)
                                .fontWeight(pairs[i].old == pairs[i].new ? .regular : .semibold)
                                .accessibilityLabel("New name for \(fields[i].name)")
                            Text(fields[i].example.replacingOccurrences(of: "\n", with: " "))
                                .foregroundStyle(.secondary).lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(8)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .border(Color(nsColor: .separatorColor))
            HStack {
                if let problem {
                    Text(problem).foregroundStyle(.red).lineLimit(2)
                } else {
                    Text("\(changed.count) of \(fields.count) renamed").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button("Save") { save(Dictionary(uniqueKeysWithValues: changed.map { ($0.old, $0.new) })) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(changed.isEmpty || problem != nil)
            }
            .font(.callout)
        }
        .padding()
        .frame(width: 640, height: 460)
    }
}
