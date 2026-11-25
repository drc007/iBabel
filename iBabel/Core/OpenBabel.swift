//
//  OpenBabel.swift
//  iBabel
//
//  Locates the Open Babel executables and wraps common obabel queries.
//

import Foundation

enum OpenBabel {

    static let pathDefaultsKey = "pathToobabel"

    /// Folders searched when no path has been saved in Preferences.
    static var candidateFolders: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/miniconda3/bin", "\(home)/miniforge3/bin", "\(home)/anaconda3/bin",
                "\(home)/mambaforge/bin", "/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin"]
    }

    /// The saved obabel path, or nil if none is saved or the file is not executable.
    static var savedPath: String? {
        guard let p = UserDefaults.standard.string(forKey: pathDefaultsKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty else { return nil }
        return p
    }

    /// First executable obabel found in the usual install locations.
    static func detectPath() -> String? {
        candidateFolders.map { $0 + "/obabel" }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// The obabel executable to use: the saved path if valid, otherwise an auto-detected one
    /// (which is then saved).
    static var obabelURL: URL? {
        if let p = savedPath, FileManager.default.isExecutableFile(atPath: p) {
            return URL(fileURLWithPath: p)
        }
        // Nothing saved, or the saved program has gone (moved, uninstalled): find another.
        if let found = detectPath() {
            UserDefaults.standard.set(found, forKey: pathDefaultsKey)
            return URL(fileURLWithPath: found)
        }
        return nil
    }

    static var isConfigured: Bool { obabelURL != nil }

    /// A sibling tool (obprop, obrms, ...) in the same folder as obabel.
    static func toolURL(_ name: String) -> URL? {
        guard let dir = obabelURL?.deletingLastPathComponent() else { return nil }
        let url = dir.appendingPathComponent(name)
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    // MARK: Running

    /// Runs obabel (or a named sibling tool) and returns the result. Throws if the tool is missing.
    static func run(_ arguments: [String], tool: String = "obabel",
                    stdin: Data? = nil, stdoutFile: URL? = nil) async throws -> ProcessResult {
        guard let url = tool == "obabel" ? obabelURL : toolURL(tool) else {
            throw ProcessRunnerError.executableNotFound(tool)
        }
        return try await ProcessRunner.run(url, arguments, stdin: stdin, stdoutFile: stdoutFile)
    }

    /// Runs and throws if the exit status is non-zero.
    @discardableResult
    static func runChecked(_ arguments: [String], tool: String = "obabel",
                           stdin: Data? = nil, stdoutFile: URL? = nil) async throws -> ProcessResult {
        let result = try await run(arguments, tool: tool, stdin: stdin, stdoutFile: stdoutFile)
        if result.crashed { throw ProcessRunnerError.crashed(command: tool, signal: result.status) }
        guard result.succeeded else {
            throw ProcessRunnerError.failed(command: tool, status: result.status, stderr: result.errorOutput)
        }
        return result
    }

    /// The command as it would be typed in Terminal, for display.
    static func commandLine(_ arguments: [String], tool: String = "obabel") -> String {
        let exe = (tool == "obabel" ? obabelURL : toolURL(tool))?.path ?? tool
        return ShellQuoting.commandLine(exe, arguments)
    }

    /// obabel reports "N molecules converted" on stderr; returns N if present.
    /// Removes explicit hydrogens from a SMILES string, for use as a substructure query.
    /// A structure loaded with explicit H gives SMILES full of [H] atoms, and each one would
    /// force a hydrogen at that position (a benzene query with six [H] matches no substituted
    /// rings). Returns the input unchanged if it already has no [H] or obabel can't read it.
    static func smilesWithoutHydrogens(_ smiles: String) async -> String {
        guard smiles.contains("[H") || smiles.contains("H]") else { return smiles }
        guard let out = try? await runChecked(["-ismi", "-", "-osmi", "-d"], stdin: Data((smiles + "\n").utf8)).output,
              let first = out.split(whereSeparator: { $0 == "\t" || $0 == "\n" || $0 == " " }).first,
              !first.isEmpty else { return smiles }
        return String(first)
    }

    static func convertedCount(in stderr: String) -> Int? {
        guard let line = stderr.split(separator: "\n").last(where: { $0.contains("converted") }),
              let n = Int(line.split(separator: " ").first ?? "") else { return nil }
        return n
    }

    // MARK: Queries (cached)

    private actor QueryCache {
        var values: [String: String] = [:]
        func get(_ key: String) -> String? { values[key] }
        func set(_ key: String, _ value: String) { values[key] = value }
        func clear() { values.removeAll() }
    }
    private static let cache = QueryCache()

    private static func cachedOutput(_ args: [String]) async -> String {
        let key = args.joined(separator: "\u{1}")
        if let hit = await cache.get(key) { return hit }
        guard let result = try? await run(args) else { return "" }
        let text = result.output
        await cache.set(key, text)
        return text
    }

    /// Call after the obabel path changes.
    static func clearCache() async { await cache.clear() }

    static func version() async -> String? {
        let v = await cachedOutput(["-V"]).trimmingCharacters(in: .whitespacesAndNewlines)
        return v.isEmpty ? nil : v
    }

    /// A plugin listing such as `obabel -L fingerprints`, as (id, description) pairs.
    static func plugins(_ type: String) async -> [(id: String, description: String)] {
        await cachedOutput(["-L", type]).split(separator: "\n").compactMap { line in
            let parts = line.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
            guard let id = parts.first else { return nil }
            let desc = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
            return (String(id), desc)
        }
    }

    /// Format codes the installed obabel can read or write.
    static func formatCodes(write: Bool) async -> Set<String> {
        let text = await cachedOutput(["-L", "formats", write ? "write" : "read"])
        return Set(text.split(separator: "\n").compactMap { $0.components(separatedBy: " -- ").first })
    }

    /// The `obabel -H<format>` help text.
    static func formatHelp(_ code: String) async -> String {
        await cachedOutput(["-H" + code])
    }
}
