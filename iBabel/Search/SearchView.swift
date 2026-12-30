//
//  SearchView.swift
//  iBabel
//
//  The Search tab: substructure, exact and similarity searching with a choice of
//  fingerprint, fastsearch indexes, a names-only mode, browsing the file, and a Ketcher sheet for queries.
//

import SwiftUI
import Combine

struct SearchHit: Identifiable, Hashable {
    let id: Int
    let smiles: String
    let title: String
    var similarity: Double? = nil
    /// Multi-structure searches: the query this record matched best, and how many it matched.
    var queryName = ""
    var queriesMatched = 0

    var similarityText: String { similarity.map { String(format: "%.3f", $0) } ?? "" }
    /// For sorting: results without a score sort last.
    var similaritySort: Double { similarity ?? -1 }
    var rank: Int { id + 1 }
}

@MainActor
final class SearchViewModel: TaskViewModel {
    @Published var options = SearchOptions()
    @Published var outputPath = ""
    @Published var outputFormat = ""
    @Published var fingerprints: [(id: String, description: String)] = []
    @Published var hits: [SearchHit] = []
    @Published var names: [SearchHit] = []          // names-only results (smiles empty)
    @Published var sortOrder = [KeyPathComparator(\SearchHit.rank)]
    @Published var lastSearchWasSimilarity = false
    @Published var lastSearchWasMulti = false
    @Published var lastSearchWasSubstructure = false
    @Published var selectedHit: SearchHit.ID?
    @Published var depictionHTML = MoleculeHTML.message("Select a result to see its structure")
    @Published var indexInfo = ""
    @Published var showEditor = false
    @Published var resultsAreNames = false          // the table shows names-only results
    @Published var browsing = false                 // the table shows the whole file, not hits
    let ketcher = KetcherController()
    private var forward: AnyCancellable?

    nonisolated static let previewLimit = 2000
    nonisolated static let browseLimit = 100_000

    override init() {
        super.init()
        // Re-render this tab when the editor becomes ready.
        forward = ketcher.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    /// ECFP2 for similarity, FP2 for substructure, until the user picks a fingerprint.
    func searchKindChanged() {
        guard !options.fingerprintChosen else { return }
        let wanted = options.kind.defaultFingerprint
        if options.fingerprint != wanted, fingerprints.isEmpty || fingerprints.contains(where: { $0.id == wanted }) {
            options.fingerprint = wanted
        }
        refreshIndexInfo()
    }

    func load() async {
        fingerprints = await OpenBabel.plugins("fingerprints")
        if fingerprints.isEmpty { fingerprints = [("FP2", "default")] }
        refreshIndexInfo()
    }

    // MARK: Editor bridge

    /// Copies the drawing into the query field and closes the editor.
    func useDrawn(asSmarts: Bool) {
        Task {
            do {
                let s = asSmarts ? try await ketcher.smarts() : try await ketcher.smiles()
                var trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty { status = "The editor is empty."; return }
                // Explicit H in a SMILES query would force H at those positions; SMARTS is left as drawn.
                if !asSmarts { trimmed = await OpenBabel.smilesWithoutHydrogens(trimmed) }
                options.query = trimmed
                showEditor = false
                status = "Query set from the drawing (\(asSmarts ? "SMARTS" : "SMILES"))"
            } catch { status = error.localizedDescription }
        }
    }

    /// Opens the editor with the current query (a SMILES/SMARTS string, not a file path).
    func editQuery() {
        let q = options.query.trimmingCharacters(in: .whitespaces)
        showEditor = true
        if !q.isEmpty && !FileManager.default.fileExists(atPath: q) {
            Task { try? await ketcher.setMolecule(q) }
        }
    }

    // MARK: Index

    func refreshIndexInfo() {
        let path = options.databasePath
        guard !path.isEmpty else { indexInfo = ""; return }
        let db = URL(fileURLWithPath: path)
        if options.databaseIsIndex {
            let fp = FastSearchIndex.fingerprint(of: db) ?? "unknown"
            indexInfo = "This is a fastsearch index built with \(fp)."
            if fingerprints.contains(where: { $0.id == fp }) { options.fingerprint = fp }
        } else {
            let idx = FastSearchIndex.defaultIndexURL(for: db, fingerprint: options.fingerprint)
            if FileManager.default.fileExists(atPath: idx.path) {
                indexInfo = "Index: \(idx.lastPathComponent)" +
                    (FastSearchIndex.isCurrent(idx, for: db) ? "" : " (older than the data file; will be rebuilt)")
            } else {
                indexInfo = "No \(options.fingerprint) index yet; similarity and exact searches build one first."
            }
        }
    }

    private func buildIndex(for db: URL) async throws -> URL {
        let idx = FastSearchIndex.defaultIndexURL(for: db, fingerprint: options.fingerprint)
        appendLog("Building \(options.fingerprint) fastsearch index (this can take a while for large files)…")
        status = "Building index…"
        try await runLogged(try options.indexArguments(indexPath: idx.path))
        refreshIndexInfo()
        return idx
    }

    /// Searches an existing fastsearch index instead of a structure file, so a `.fs` built
    /// earlier (or elsewhere) can be used as it is.
    func chooseIndex() {
        guard let url = FilePanels.chooseFile(title: "Choose a fastsearch index", types: ["fs"]) else { return }
        options.databasePath = url.path
        options.databaseFormat = ""
        refreshIndexInfo()
    }

    func buildIndexNow() {
        guard Alerts.requireObabel(), !options.databasePath.isEmpty, !options.databaseIsIndex else { return }
        let db = URL(fileURLWithPath: options.databasePath)
        perform("Building index") {
            let idx = try await self.buildIndex(for: db)
            self.status = "Index ready: \(idx.lastPathComponent)"
        }
    }

    // MARK: Search

    func search() {
        guard Alerts.requireObabel() else { return }
        if options.kind == .multiSubstructure { substructureSearch(); return }
        if options.kind.isMulti { multiSearch(); return }
        hits = []; names = []; selectedHit = nil
        browsing = false; lastSearchWasMulti = false; lastSearchWasSubstructure = false
        resultsAreNames = options.namesOnly
        let opts = options
        let out = outputPath.trimmingCharacters(in: .whitespaces)
        perform("Searching") {
            guard !opts.databasePath.isEmpty else { throw SearchOptions.BuildError.noDatabase }
            let dbURL = URL(fileURLWithPath: opts.databasePath)
            var database = opts.databasePath

            // Indexed searches: use the given .fs, or a matching index next to the data file.
            if opts.kind.needsIndex && !opts.databaseIsIndex {
                let idx = FastSearchIndex.defaultIndexURL(for: dbURL, fingerprint: opts.fingerprint)
                if FileManager.default.fileExists(atPath: idx.path),
                   FastSearchIndex.isCurrent(idx, for: dbURL),
                   FastSearchIndex.fingerprint(of: idx) == opts.fingerprint {
                    database = idx.path
                } else {
                    database = try await self.buildIndex(for: dbURL).path
                }
                self.status = "Searching…"
            }

            // Name the saved file after what will be written, when no extension was given.
            let savedExt = SearchOptions.savedExtension(
                format: self.outputFormat, namesOnly: opts.namesOnly,
                databaseExtension: URL(fileURLWithPath: opts.databasePath).pathExtension)
            let outPath = out.isEmpty ? nil : SearchOptions.adding(extension: savedExt, to: out)
            if let outPath, outPath != out { self.outputPath = outPath }
            let similarity = opts.kind.isSimilarity
            self.lastSearchWasSimilarity = similarity
            var count = 0

            if similarity {
                // Results table: always ask obabel for the score (-aa) and show it in its own column.
                let display = try opts.arguments(database: database, outputPath: nil, tanimotoInTitle: true)
                let result = try await self.runLogged(display)
                count = OpenBabel.convertedCount(in: result.errorOutput) ?? 0
                if opts.namesOnly {
                    self.names = Self.parseNames(result.output, similarity: true)
                } else {
                    self.hits = Self.parseSmiles(result.output, similarity: true)
                }
                // Saved file: titles get the score only if "Tanimoto in saved titles" is ticked.
                if let outPath {
                    try await self.runLogged(try opts.arguments(database: database, outputPath: outPath,
                                                                 outputFormat: self.outputFormat))
                    self.appendLog("Saved hits to \(outPath)")
                }
            } else {
                let args = try opts.arguments(database: database, outputPath: outPath, outputFormat: self.outputFormat)
                let result = try await self.runLogged(args)
                count = OpenBabel.convertedCount(in: result.errorOutput) ?? 0
                if opts.namesOnly {
                    let text = outPath.flatMap { try? Data(contentsOf: URL(fileURLWithPath: $0)) }.map { String(utf8OrLatin1: $0) } ?? result.output
                    self.names = Self.parseNames(text, similarity: false)
                } else if let outPath {
                    // Preview the saved hits as SMILES.
                    let preview = try await OpenBabel.run([outPath, "-osmi", "-l", "\(Self.previewLimit)"])
                    self.hits = Self.parseSmiles(preview.output, similarity: false)
                } else {
                    self.hits = Self.parseSmiles(result.output, similarity: false)
                }
            }
            self.sortOrder = [KeyPathComparator(\SearchHit.rank)]
            self.status = "\(count) hit\(count == 1 ? "" : "s")" +
                (count > Self.previewLimit && !opts.namesOnly ? " (showing first \(Self.previewLimit))" : "")
        }
    }

    // MARK: Multi-structure similarity

    /// Searches with every molecule of a query file at once: iBabel reads the fingerprints from the
    /// fastsearch indexes and compares them itself, on all cores, instead of running obabel once
    /// per query.
    func multiSearch() {
        hits = []; names = []; selectedHit = nil
        browsing = false; resultsAreNames = false
        lastSearchWasSimilarity = true; lastSearchWasMulti = true; lastSearchWasSubstructure = false
        let opts = options
        let out = outputPath.trimmingCharacters(in: .whitespaces)
        perform("Searching") {
            let (queryFile, threshold, cap) = try opts.multiSettings()
            let dbURL = URL(fileURLWithPath: opts.databasePath)

            // The fingerprint index of the database, built if it isn't there yet.
            var indexURL = dbURL
            if !opts.databaseIsIndex {
                let idx = FastSearchIndex.defaultIndexURL(for: dbURL, fingerprint: opts.fingerprint)
                if FileManager.default.fileExists(atPath: idx.path),
                   FastSearchIndex.isCurrent(idx, for: dbURL),
                   FastSearchIndex.fingerprint(of: idx) == opts.fingerprint {
                    indexURL = idx
                } else {
                    indexURL = try await self.buildIndex(for: dbURL)
                }
            }
            let index = try FingerprintIndex(url: indexURL)
            // A chosen .fs index names the file it was built from, beside it unless it gives a path.
            let named = index.dataFileName
            let dataURL = !opts.databaseIsIndex ? dbURL
                : (named.hasPrefix("/") ? URL(fileURLWithPath: named)
                                        : indexURL.deletingLastPathComponent().appendingPathComponent(named))
            let ext = dataURL.pathExtension.lowercased()
            let sdf = ["sdf", "sd", "mol", "mdl"].contains(ext)
            guard sdf || ["smi", "ism", "can", "smiles", "txt"].contains(ext) else {
                throw MultiSimilarity.MultiError.unsupportedDatabase(dataURL.lastPathComponent)
            }

            // The queries, fingerprinted the same way as the database.
            self.status = "Fingerprinting the queries…"
            let readable = try MultiSimilarity.readableQueryFile(queryFile)
            let queryIndex = TempFiles.url(readable.deletingPathExtension().lastPathComponent
                                           + "." + opts.fingerprint + ".fs")
            try? FileManager.default.removeItem(at: queryIndex)
            try await self.runLogged(opts.queryIndexArguments(queryPath: readable.path, indexPath: queryIndex.path))

            // The hits keep the database's own format, so the saved file takes its extension.
            let outPath = out.isEmpty ? nil : SearchOptions.adding(extension: ext, to: out)
            if let outPath, outPath != out { self.outputPath = outPath }
            let o = MultiSimilarity.Options(queryFile: readable, queryIndex: queryIndex,
                                            database: dataURL, databaseIndex: indexURL, sdf: sdf,
                                            threshold: threshold, maxPerQuery: cap,
                                            output: outPath.map { URL(fileURLWithPath: $0) },
                                            previewLimit: Self.previewLimit)
            self.status = "Comparing…"
            let stop = RandomSelection.CancelFlag()
            let finished = RandomSelection.CancelFlag()        // stops late progress overwriting the result
            let report = Throttle { f in
                Task { @MainActor in
                    guard !finished.isSet else { return }
                    self.status = "Comparing… \(Int(f * 100))%"
                }
            }
            let outcome: MultiSimilarity.Outcome
            do {
                outcome = try await withTaskCancellationHandler {
                    try await Task.detached(priority: .userInitiated) {
                        try MultiSimilarity.run(o, isCancelled: { stop.isSet }, progress: { report.report($0) })
                    }.value
                } onCancel: { stop.set() }
            } catch {
                finished.set()
                throw error
            }
            finished.set()
            try Task.checkCancellation()

            self.appendLog("\(outcome.queries) queries × \(outcome.databaseRecords) records: "
                           + "\(outcome.pairs) matches in \(outcome.hits.count) molecules, "
                           + String(format: "compared in %.1f s, written in %.1f s",
                                    outcome.compareSeconds, outcome.writeSeconds))
            if let output = o.output { self.appendLog("Saved \(outcome.written) hits to \(output.path)") }
            self.hits = try await self.previewRows(outcome)
            self.sortOrder = [KeyPathComparator(\SearchHit.rank)]
            let n = outcome.hits.count
            self.status = "\(n) molecule\(n == 1 ? "" : "s") matched \(outcome.queries) "
                + "quer\(outcome.queries == 1 ? "y" : "ies")"
                + (n > Self.previewLimit ? " (showing the first \(Self.previewLimit))" : "")
        }
    }

    /// Table rows for the first hits: titles and scores from the search, SMILES from obabel.
    private func previewRows(_ outcome: MultiSimilarity.Outcome) async throws -> [SearchHit] {
        let shown = outcome.previewHits
        var smiles = [String](repeating: "", count: shown.count)
        if let preview = outcome.previewFile {
            let result = try await OpenBabel.run([preview.path, "-osmi", "-l", "\(shown.count)"])
            for (i, line) in result.output.split(separator: "\n").prefix(shown.count).enumerated() {
                smiles[i] = String(line.split(separator: "\t").first ?? "")
            }
        }
        return shown.enumerated().map { i, hit in
            // Some catalogues leave the title line empty and keep the name in a field.
            let title = hit.title.isEmpty ? "record \(hit.record + 1)" : hit.title
            return SearchHit(id: i, smiles: smiles[i], title: title, similarity: hit.best.score,
                             queryName: hit.best.query, queriesMatched: hit.matches.count)
        }
    }

    // MARK: Multi-substructure

    /// Searches for every pattern of a query file in one pass over the database, then says which
    /// patterns each molecule that passed contains.
    func substructureSearch() {
        hits = []; names = []; selectedHit = nil
        browsing = false; resultsAreNames = false
        lastSearchWasSimilarity = false; lastSearchWasMulti = true; lastSearchWasSubstructure = true
        let opts = options
        let out = outputPath.trimmingCharacters(in: .whitespaces)
        perform("Searching") {
            let queryFile = try opts.substructureSettings()
            guard let obabel = OpenBabel.obabelURL else { throw RandomSelection.SelectionError.noObabel }
            let database = URL(fileURLWithPath: opts.databasePath)
            let ext = database.pathExtension.lowercased()
            let sdf = ["sdf", "sd", "mol", "mdl"].contains(ext)
            guard sdf || ["smi", "ism", "can", "smiles", "txt"].contains(ext) else {
                throw MultiSimilarity.MultiError.unsupportedDatabase(database.lastPathComponent)
            }
            // The hits keep the database's own format, so the saved file takes its extension.
            let outPath = out.isEmpty ? nil : SearchOptions.adding(extension: ext, to: out)
            if let outPath, outPath != out { self.outputPath = outPath }
            let o = MultiSubstructure.Options(queryFile: queryFile, database: database, sdf: sdf,
                                              output: outPath.map { URL(fileURLWithPath: $0) },
                                              obabel: obabel, previewLimit: Self.previewLimit)
            self.appendLog("$ searching \(database.lastPathComponent) for the patterns in \(queryFile.lastPathComponent)")
            let stop = RandomSelection.CancelFlag()
            let finished = RandomSelection.CancelFlag()
            let report = Throttle { f in
                Task { @MainActor in
                    guard !finished.isSet else { return }
                    self.status = "Searching… \(Int(f * 100))%"
                }
            }
            let outcome: MultiSubstructure.Outcome
            do {
                outcome = try await withTaskCancellationHandler {
                    try await MultiSubstructure.run(o, isCancelled: { stop.isSet },
                                                    progress: { report.report($0) })
                } onCancel: { stop.set() }
            } catch {
                finished.set()
                throw error
            }
            finished.set()
            try Task.checkCancellation()

            self.appendLog("\(outcome.patterns) patterns × \(outcome.databaseRecords) records: "
                           + "\(outcome.hits.count) molecules matched, "
                           + (outcome.screens == 1 ? "" : "\(outcome.screens) screens, ")
                           + String(format: "in %.1f s, written in %.1f s",
                                    outcome.searchSeconds, outcome.writeSeconds))
            if let warning = outcome.rejectedWarning { self.appendLog("Warning: " + warning) }
            if let output = o.output { self.appendLog("Saved \(outcome.written) hits to \(output.path)") }
            self.hits = try await self.substructureRows(outcome)
            self.sortOrder = [KeyPathComparator(\SearchHit.rank)]
            let n = outcome.hits.count
            self.status = "\(n) molecule\(n == 1 ? "" : "s") matched \(outcome.patterns) "
                + "pattern\(outcome.patterns == 1 ? "" : "s")"
                + (n > Self.previewLimit ? " (showing the first \(Self.previewLimit))" : "")
        }
    }

    private func substructureRows(_ outcome: MultiSubstructure.Outcome) async throws -> [SearchHit] {
        let shown = outcome.previewHits
        var smiles = [String](repeating: "", count: shown.count)
        if let preview = outcome.previewFile {
            let result = try await OpenBabel.run([preview.path, "-osmi", "-l", "\(shown.count)"])
            for (i, line) in result.output.split(separator: "\n").prefix(shown.count).enumerated() {
                smiles[i] = String(line.split(separator: "\t").first ?? "")
            }
        }
        return shown.enumerated().map { i, hit in
            let title = hit.title.isEmpty ? "record \(hit.record + 1)" : hit.title
            return SearchHit(id: i, smiles: smiles[i], title: title, similarity: nil,
                             queryName: hit.descriptions, queriesMatched: hit.patterns.count)
        }
    }

    // MARK: Browse

    /// Loads the file to be searched into the results table so it can be looked through first.
    /// SMILES files are read directly; other formats are converted to SMILES by obabel.
    func browseFile() {
        guard Alerts.requireObabel() else { return }
        let path = options.databasePath
        guard !path.isEmpty, !options.databaseIsIndex else { return }
        let url = URL(fileURLWithPath: path)
        let format = options.databaseFormat
        hits = []; names = []; selectedHit = nil
        browsing = true; resultsAreNames = false
        lastSearchWasSimilarity = false; lastSearchWasMulti = false; lastSearchWasSubstructure = false
        perform("Reading \(url.lastPathComponent)") {
            let limit = Self.browseLimit
            let index = RecordIndex(url: url, format: format)
            var total: Int?
            if index.kind == .lines {
                let records = try await index.load(firstID: 0)
                total = records.count
                self.hits = records.prefix(limit).enumerated().map { i, r in
                    SearchHit(id: i, smiles: r.smiles, title: r.name, similarity: nil)
                }
            } else {
                if index.kind == .sdf {
                    total = try await Task.detached { try FileScanner.count(url).records }.value
                }
                var args: [String] = []
                if !format.isEmpty { args.append("-i" + format) }
                args += [path, "-osmi", "-l", "\(limit)"]
                let result = try await self.runLogged(args)
                self.hits = Self.parseSmiles(result.output, limit: limit)
                if total == nil { total = OpenBabel.convertedCount(in: result.errorOutput) }
            }
            self.sortOrder = [KeyPathComparator(\SearchHit.rank)]
            let shown = self.hits.count
            if let total, total > shown {
                self.status = "\(total) records in \(url.lastPathComponent) (showing the first \(shown))"
            } else {
                self.status = "\(shown) records in \(url.lastPathComponent)"
            }
        }
    }

    /// Parses "SMILES<TAB>title" lines. For similarity searches run with -aa, obabel appends the
    /// Tanimoto coefficient to the title; it is split off into `similarity`.
    nonisolated static func parseSmiles(_ text: String, similarity: Bool = false, limit: Int = previewLimit) -> [SearchHit] {
        text.split(separator: "\n").prefix(limit).enumerated().map { i, line in
            let parts = line.split(separator: "\t", maxSplits: 1)
            let smiles = String(parts.first ?? "")
            let rawTitle = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""
            let (title, score) = similarity ? splitScore(rawTitle) : (rawTitle, nil)
            return SearchHit(id: i, smiles: smiles, title: title, similarity: score)
        }
    }

    /// Parses names-only (-otxt) output, one title per line.
    nonisolated static func parseNames(_ text: String, similarity: Bool) -> [SearchHit] {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .dropLast(text.hasSuffix("\n") ? 1 : 0)
            .enumerated().map { i, line in
                let raw = line.trimmingCharacters(in: .whitespaces)
                let (title, score) = similarity ? splitScore(raw) : (raw, nil)
                return SearchHit(id: i, smiles: "", title: title, similarity: score)
            }
    }

    /// "aspirin 0.8125" -> ("aspirin", 0.8125); "0.5" -> ("", 0.5).
    nonisolated static func splitScore(_ title: String) -> (String, Double?) {
        guard let last = title.split(separator: " ").last, let value = Double(last), value >= 0, value <= 1 else {
            return (title, nil)
        }
        return (String(title.dropLast(last.count)).trimmingCharacters(in: .whitespaces), value)
    }

    var sortedHits: [SearchHit] { hits.sorted(using: sortOrder) }
    var sortedNames: [SearchHit] { names.sorted(using: sortOrder) }

    func showSelected() {
        guard let id = selectedHit, let hit = hits.first(where: { $0.id == id }) else { return }
        let highlight = options.kind == .substructure ? options.query : nil
        Task {
            do {
                let svg = try await Depiction.svg(smiles: hit.smiles, highlight: highlight)
                depictionHTML = MoleculeHTML.fitted(svg)
            } catch {
                depictionHTML = MoleculeHTML.message("Could not draw this structure")
            }
        }
    }

    /// Loads a result into the Ketcher editor so it can be modified and used as a new query.
    func editHitInKetcher(_ id: SearchHit.ID? = nil) {
        guard let id = id ?? selectedHit, let hit = hits.first(where: { $0.id == id }) else { return }
        showEditor = true
        Task {
            do {
                try await ketcher.setMolecule(hit.smiles)
                status = "Loaded \(hit.title.isEmpty ? "result \(id + 1)" : hit.title) into the editor"
            } catch { status = error.localizedDescription }
        }
    }

    #if DEBUG
    /// IBABEL_SUBSTRUCT="<patterns file>|<database>[|<output>]" runs a multi-substructure search.
    func debugSubstructureSearch() async {
        let parts = (ProcessInfo.processInfo.environment["IBABEL_SUBSTRUCT"] ?? "").components(separatedBy: "|")
        guard parts.count >= 2 else { return }
        options.kind = .multiSubstructure
        options.queryFile = parts[0]
        options.databasePath = parts[1]
        if parts.count > 2 { outputPath = parts[2] }
        refreshIndexInfo()
        search()
        while isRunning { try? await Task.sleep(nanoseconds: 200_000_000) }
        if let first = hits.first { selectedHit = first.id; showSelected() }
        NSLog("[SubstructTest] hits=%d status=%@ first=%@ log=%@", hits.count, status,
              hits.first?.queryName ?? "-", log.split(separator: "\n").suffix(3).joined(separator: " | "))
    }

    /// IBABEL_MULTI="<query file>|<database>|<threshold>[|<max per query>][|<output>]" runs a
    /// multi-structure search at launch (for snapshots and checks).
    func debugMultiSearch() async {
        let parts = (ProcessInfo.processInfo.environment["IBABEL_MULTI"] ?? "").components(separatedBy: "|")
        guard parts.count >= 3 else { return }
        options.kind = .multi
        options.queryFile = parts[0]
        options.databasePath = parts[1]
        options.tanimoto = parts[2]
        if parts.count > 3 { options.maxPerQuery = parts[3] }
        if parts.count > 4 { outputPath = parts[4] }
        refreshIndexInfo()
        search()
        while isRunning { try? await Task.sleep(nanoseconds: 200_000_000) }
        if let first = hits.first { selectedHit = first.id; showSelected() }
        NSLog("[MultiTest] hits=%d status=%@ first=%@/%@", hits.count, status,
              hits.first?.queryName ?? "-", hits.first?.similarityText ?? "-")
    }

    /// IBABEL_SEARCH="<file>|<query>" searches at launch, then sends result 2 to Ketcher
    /// and logs what the editor holds (for snapshot checks).
    func debugSearch() async {
        let parts = (ProcessInfo.processInfo.environment["IBABEL_SEARCH"] ?? "").components(separatedBy: "|")
        guard parts.count >= 2 else { return }
        options.databasePath = parts[0]
        options.query = parts[1]
        if parts.count > 2, parts[2] == "browse" {
            browseFile()
            while isRunning { try? await Task.sleep(nanoseconds: 100_000_000) }
            if hits.count > 2 { selectedHit = hits[2].id }
            NSLog("[SearchTest] browse hits=%d status=%@", hits.count, status)
            return
        }
        if parts.count > 2, let n = Int(parts[2].replacingOccurrences(of: "top", with: "")) {
            options.kind = .similarityTop; options.topN = "\(n)"
        }
        search()
        while isRunning { try? await Task.sleep(nanoseconds: 100_000_000) }
        guard hits.count > 1 else { NSLog("[SearchTest] only %d hits", hits.count); return }
        selectedHit = hits[1].id
        editHitInKetcher()
        while !ketcher.isReady { try? await Task.sleep(nanoseconds: 200_000_000) }
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        let inEditor = (try? await ketcher.smiles()) ?? "?"
        let canonical = { (s: String) async -> String in
            (try? await OpenBabel.runChecked(["-:" + s, "-ocan"]).output
                .split(separator: "\t").first.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }) ?? ""
        }
        let same = await canonical(inEditor) == canonical(hits[1].smiles)
        NSLog("[SearchTest] hits=%d selected=%@ editor=%@ sameMolecule=%@", hits.count, hits[1].smiles, inEditor, same ? "yes" : "no")
        showEditor = false      // a sheet left open would stop the snapshot run from quitting
    }
    #endif

    func copyResults() {
        let rows = resultsAreNames ? sortedNames : sortedHits
        let text = rows.map { hit in
            ([resultsAreNames ? nil : hit.smiles, hit.title, lastSearchWasMulti ? hit.queryName : nil,
              lastSearchWasSimilarity ? hit.similarityText : nil]
                .compactMap { $0 }).joined(separator: "\t")
        }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        status = "Copied"
    }
}

struct SearchView: View {
    @StateObject private var model = SearchViewModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            searchForm
            RunBar(model: model, title: "Search") { model.search() }
            resultsArea
            LogView(text: model.log).frame(minHeight: 44, idealHeight: 56, maxHeight: 80)
        }
        .padding()
        .frame(minWidth: 760)
        .sheet(isPresented: $model.showEditor) { editorSheet }
        .task { await model.load() }
        #if DEBUG
        .task { await model.debugSearch() }
        .task { await model.debugMultiSearch() }
        .task { await model.debugSubstructureSearch() }
        #endif
    }

    private var editorSheet: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Query structure").font(.headline)
            KetcherEditorView(controller: model.ketcher)
                .frame(minWidth: 760, minHeight: 520)
                .border(Color(nsColor: .separatorColor))
                .overlay { if !model.ketcher.isReady { ProgressView("Loading editor…") } }
            HStack {
                Text("SMILES matches whole substructures; SMARTS allows query features such as [#6], ~ or [!O].")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { model.showEditor = false }.keyboardShortcut(.cancelAction)
                Button("Use drawn as SMARTS") { model.useDrawn(asSmarts: true) }
                    .disabled(!model.ketcher.isReady)
                Button("Use drawn as SMILES") { model.useDrawn(asSmarts: false) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.ketcher.isReady)
            }
        }
        .padding()
    }

    private var searchForm: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.options.kind.usesQueryFile {
                HStack {
                    FileField(label: "Query file", path: $model.options.queryFile)
                    Text(model.options.kind.isMultiSubstructure
                         ? "A SMARTS pattern and its description on each line, or a structure file"
                         : "SD, SMILES or CSV — every molecule in it is searched for")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            } else {
                HStack {
                    Text("Query").frame(width: 90, alignment: .trailing)
                    TextField("SMILES, SMARTS or path to a query file", text: $model.options.query)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                    Button("Draw / edit query…") { model.editQuery() }
                        .help("Open the Ketcher editor with the current query")
                }
            }
            HStack {
                FileField(label: "Search in", path: $model.options.databasePath) { _ in model.refreshIndexInfo() }
                FormatPicker(label: "Format", code: $model.options.databaseFormat, input: true)
                    .frame(width: 300)
            }
            HStack {
                Text("Search").frame(width: 90, alignment: .trailing)
                Picker("", selection: $model.options.kind) {
                    ForEach(SearchOptions.Kind.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden().frame(width: 220)
                .onChange(of: model.options.kind) { _ in model.searchKindChanged() }
                switch model.options.kind {
                case .similarityThreshold:
                    TextField("0.7", text: $model.options.tanimoto).frame(width: 60)
                case .similarityTop:
                    TextField("20", text: $model.options.topN).frame(width: 60)
                case .multiSubstructure:
                    Text("every pattern in the file, in one pass")
                        .font(.caption).foregroundStyle(.secondary)
                case .multi:
                    TextField("0.7", text: $model.options.tanimoto).frame(width: 60)
                        .help("Keep every molecule whose Tanimoto coefficient reaches this")
                    Text("Max per query")
                    TextField("all", text: $model.options.maxPerQuery).frame(width: 50)
                        .help("Keep at most this many hits for each query structure, best first. Empty keeps them all.")
                default: EmptyView()
                }
                Text("Fingerprint").padding(.leading, 12)
                Picker("", selection: $model.options.fingerprint) {
                    ForEach(model.fingerprints, id: \.id) { fp in
                        Text("\(fp.id) — \(fp.description)").tag(fp.id)
                    }
                }
                .labelsHidden().frame(width: 300)
                .disabled(model.options.databaseIsIndex || model.options.kind.isMultiSubstructure)
                .onChange(of: model.options.fingerprint) { _ in
                    model.options.fingerprintChosen = true
                    model.refreshIndexInfo()
                }
                Button("Build index") { model.buildIndexNow() }
                    .disabled(model.options.databasePath.isEmpty || model.options.databaseIsIndex
                              || model.options.kind.isMultiSubstructure || model.isRunning)
                Button("Use index…") { model.chooseIndex() }
                    .disabled(model.options.kind.isMultiSubstructure || model.isRunning)
                    .help("Search an existing fastsearch (.fs) index instead of building one. "
                          + "The index names the data file it was built from.")
                Spacer()
            }
            HStack {
                Text("").frame(width: 90)
                Toggle("Names only", isOn: $model.options.namesOnly).help("Return just the molecule names (-otxt)")
                    .disabled(model.options.kind.isMulti)
                Toggle("Tanimoto in saved titles", isOn: $model.options.addTanimotoToTitle).help("Also append the Tanimoto score to each title in the saved hits file (-aa). The results table always shows it in its own column.")
                    .disabled(!model.options.kind.isSimilarity || model.options.kind.isMulti)
                if !model.options.kind.isMultiSubstructure {
                    Text("Max candidates")
                    TextField("4000", text: $model.options.maxCandidates).frame(width: 60)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    // A multi-substructure search reads the file itself and uses no index.
                    Text(model.options.kind.isMultiSubstructure
                         ? "No index needed: every pattern is searched in one pass over the file."
                         : model.indexInfo).foregroundStyle(.secondary)
                    if model.options.fingerprint.hasPrefix("ECFP") && !model.options.kind.isSimilarity {
                        Text("ECFP is meant for similarity; substructure pre-screening works best with FP2.")
                            .foregroundStyle(.orange)
                    }
                }
                .font(.caption).lineLimit(1).truncationMode(.middle)
            }
            HStack {
                FileField(label: "Save hits to", path: $model.outputPath, save: true)
                if model.options.kind.isMulti {
                    // Multi searches copy each hit's own bytes, so the format follows the file.
                    Text("Saved in the searched file's own format")
                        .font(.caption).foregroundStyle(.secondary)
                        .frame(width: 300, alignment: .leading).lineLimit(1).truncationMode(.middle)
                } else {
                    FormatPicker(label: "Format", code: $model.outputFormat, input: false)
                        .frame(width: 300)
                        .disabled(model.options.namesOnly)
                }
            }
        }
    }

    private var resultsArea: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(model.browsing ? "File contents" : model.resultsAreNames ? "Names" : "Results").font(.headline)
                    Text("\(model.resultsAreNames ? model.names.count : model.hits.count)")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Browse file") { model.browseFile() }
                        .disabled(model.options.databasePath.isEmpty || model.options.databaseIsIndex || model.isRunning)
                        .help(model.options.databaseIsIndex
                              ? "Choose the data file rather than its .fs index to browse it"
                              : "Show every record of the file to be searched (up to \(SearchViewModel.browseLimit))")
                    if !model.resultsAreNames {
                        Button("Edit in Ketcher") { model.editHitInKetcher() }
                            .disabled(model.selectedHit == nil)
                            .help("Copy the selected structure into the editor to modify it as a new query (or double-click a row)")
                    }
                    Button("Copy") { model.copyResults() }
                        .disabled(model.hits.isEmpty && model.names.isEmpty)
                }
                if model.resultsAreNames {
                    Table(model.sortedNames, sortOrder: $model.sortOrder) {
                        TableColumn("#", value: \.rank) { Text("\($0.rank)").foregroundStyle(.secondary) }.width(40)
                        TableColumn("Name", value: \.title) { Text($0.title).textSelection(.enabled) }
                        TableColumn("Similarity", value: \.similaritySort) { Text($0.similarityText).monospacedDigit() }
                            .width(min: 60, ideal: 80, max: 100)
                    }
                } else if model.lastSearchWasSubstructure {
                    Table(model.sortedHits, selection: $model.selectedHit, sortOrder: $model.sortOrder) {
                        TableColumn("#", value: \.rank) { Text("\($0.rank)").foregroundStyle(.secondary) }.width(40)
                        TableColumn("Title", value: \.title).width(min: 80, ideal: 140)
                        TableColumn("Substructures", value: \.queryName) { hit in
                            Text(hit.queryName).help(hit.queryName)
                        }
                        .width(min: 120, ideal: 260, max: 460)
                        TableColumn("SMILES", value: \.smiles) { SmilesCell(smiles: $0.smiles) }.width(min: 240, ideal: 600)
                    }
                    .horizontalScrollBar()
                    .onChange(of: model.selectedHit) { _ in model.showSelected() }
                    .hitActions(model)
                } else if model.lastSearchWasMulti {
                    Table(model.sortedHits, selection: $model.selectedHit, sortOrder: $model.sortOrder) {
                        TableColumn("#", value: \.rank) { Text("\($0.rank)").foregroundStyle(.secondary) }.width(40)
                        TableColumn("Title", value: \.title).width(min: 80, ideal: 140)
                        TableColumn("Query", value: \.queryName) { hit in
                            Text(hit.queryName + (hit.queriesMatched > 1 ? "  +\(hit.queriesMatched - 1)" : ""))
                                .help(hit.queriesMatched > 1
                                      ? "The best of \(hit.queriesMatched) query structures this molecule matched"
                                      : hit.queryName)
                        }
                        .width(min: 80, ideal: 160, max: 320)
                        TableColumn("Similarity", value: \.similaritySort) { Text($0.similarityText).monospacedDigit() }
                            .width(min: 60, ideal: 80, max: 100)
                        TableColumn("SMILES", value: \.smiles) { SmilesCell(smiles: $0.smiles) }.width(min: 240, ideal: 600)
                    }
                    .horizontalScrollBar()
                    .onChange(of: model.selectedHit) { _ in model.showSelected() }
                    .hitActions(model)
                } else {
                    Table(model.sortedHits, selection: $model.selectedHit, sortOrder: $model.sortOrder) {
                        TableColumn("#", value: \.rank) { Text("\($0.rank)").foregroundStyle(.secondary) }.width(40)
                        TableColumn("Title", value: \.title).width(min: 80, ideal: 140)
                        TableColumn("Similarity", value: \.similaritySort) { Text($0.similarityText).monospacedDigit() }
                            .width(min: 60, ideal: 80, max: 100)
                        TableColumn("SMILES", value: \.smiles) { SmilesCell(smiles: $0.smiles) }.width(min: 300, ideal: 700)
                    }
                    .horizontalScrollBar()
                    .onChange(of: model.selectedHit) { _ in model.showSelected() }
                    .hitActions(model)
                }
            }
            .frame(minWidth: 420, idealWidth: 760, maxWidth: .infinity)
            HTMLView(html: model.depictionHTML).frame(minWidth: 240, idealWidth: 300, maxWidth: 380, minHeight: 180)
        }
        .frame(minHeight: 260, maxHeight: .infinity)
    }
}

private extension View {
    /// The context menu and double-click action shared by the result tables.
    func hitActions(_ model: SearchViewModel) -> some View {
        contextMenu(forSelectionType: SearchHit.ID.self) { ids in
            Button("Edit in Ketcher") { model.editHitInKetcher(ids.first) }
                .disabled(ids.isEmpty)
            Button("Copy SMILES") {
                let text = model.hits.filter { ids.contains($0.id) }.map(\.smiles).joined(separator: "\n")
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        } primaryAction: { ids in
            model.editHitInKetcher(ids.first)
        }
    }
}

final class SearchTabController: SwiftUITabController {
    override func makeView() -> AnyView { AnyView(SearchView()) }
}
