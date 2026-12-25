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
        hits = []; names = []; selectedHit = nil
        browsing = false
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

            let outPath = out.isEmpty ? nil : out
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
        browsing = true; resultsAreNames = false; lastSearchWasSimilarity = false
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
            ([resultsAreNames ? nil : hit.smiles, hit.title, lastSearchWasSimilarity ? hit.similarityText : nil]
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
            HStack {
                Text("Query").frame(width: 90, alignment: .trailing)
                TextField("SMILES, SMARTS or path to a query file", text: $model.options.query)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                Button("Draw / edit query…") { model.editQuery() }
                    .help("Open the Ketcher editor with the current query")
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
                }.labelsHidden().frame(width: 220)
                switch model.options.kind {
                case .similarityThreshold:
                    TextField("0.7", text: $model.options.tanimoto).frame(width: 60)
                case .similarityTop:
                    TextField("20", text: $model.options.topN).frame(width: 60)
                default: EmptyView()
                }
                Text("Fingerprint").padding(.leading, 12)
                Picker("", selection: $model.options.fingerprint) {
                    ForEach(model.fingerprints, id: \.id) { fp in
                        Text("\(fp.id) — \(fp.description)").tag(fp.id)
                    }
                }
                .labelsHidden().frame(width: 300)
                .disabled(model.options.databaseIsIndex)
                .onChange(of: model.options.fingerprint) { _ in model.refreshIndexInfo() }
                Button("Build index") { model.buildIndexNow() }
                    .disabled(model.options.databasePath.isEmpty || model.options.databaseIsIndex || model.isRunning)
                Spacer()
            }
            HStack {
                Text("").frame(width: 90)
                Toggle("Names only", isOn: $model.options.namesOnly).help("Return just the molecule names (-otxt)")
                Toggle("Tanimoto in saved titles", isOn: $model.options.addTanimotoToTitle).help("Also append the Tanimoto score to each title in the saved hits file (-aa). The results table always shows it in its own column.")
                    .disabled(!model.options.kind.isSimilarity)
                Text("Max candidates")
                TextField("4000", text: $model.options.maxCandidates).frame(width: 60)
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(model.indexInfo).foregroundStyle(.secondary)
                    if model.options.fingerprint.hasPrefix("ECFP") && !model.options.kind.isSimilarity {
                        Text("ECFP is meant for similarity; substructure pre-screening works best with FP2.")
                            .foregroundStyle(.orange)
                    }
                }
                .font(.caption).lineLimit(1).truncationMode(.middle)
            }
            HStack {
                FileField(label: "Save hits to", path: $model.outputPath, save: true)
                FormatPicker(label: "Format", code: $model.outputFormat, input: false)
                    .frame(width: 300)
                    .disabled(model.options.namesOnly)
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
                    .contextMenu(forSelectionType: SearchHit.ID.self) { ids in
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
            .frame(minWidth: 420, idealWidth: 760, maxWidth: .infinity)
            HTMLView(html: model.depictionHTML).frame(minWidth: 240, idealWidth: 300, maxWidth: 380, minHeight: 180)
        }
        .frame(minHeight: 260, maxHeight: .infinity)
    }
}

final class SearchTabController: SwiftUITabController {
    override func makeView() -> AnyView { AnyView(SearchView()) }
}
