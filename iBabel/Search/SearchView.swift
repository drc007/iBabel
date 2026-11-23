//
//  SearchView.swift
//  iBabel
//
//  The Search tab: substructure, exact and similarity searching with a choice of
//  fingerprint, fastsearch indexes, a names-only mode, and the Ketcher editor for queries.
//

import SwiftUI
import Combine

struct SearchHit: Identifiable, Hashable {
    let id: Int
    let smiles: String
    let title: String
}

@MainActor
final class SearchViewModel: TaskViewModel {
    @Published var options = SearchOptions()
    @Published var outputPath = ""
    @Published var outputFormat = ""
    @Published var fingerprints: [(id: String, description: String)] = []
    @Published var hits: [SearchHit] = []
    @Published var names: [String] = []
    @Published var selectedHit: SearchHit.ID?
    @Published var depictionHTML = MoleculeHTML.message("Select a result to see its structure")
    @Published var indexInfo = ""
    let ketcher = KetcherController()
    private var forward: AnyCancellable?

    nonisolated static let previewLimit = 2000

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

    func useDrawn(asSmarts: Bool) {
        Task {
            do {
                let s = asSmarts ? try await ketcher.smarts() : try await ketcher.smiles()
                let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty { status = "The editor is empty."; return }
                options.query = trimmed
            } catch { status = error.localizedDescription }
        }
    }

    func loadQueryIntoEditor() {
        let q = options.query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        Task { try? await ketcher.setMolecule(q) }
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
            let args = try opts.arguments(database: database, outputPath: outPath, outputFormat: self.outputFormat)
            let result = try await self.runLogged(args)
            let count = OpenBabel.convertedCount(in: result.errorOutput) ?? 0

            if opts.namesOnly {
                let text = outPath.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } ?? result.output
                self.names = text.split(separator: "\n").map { String($0) }
            } else if let outPath {
                // Preview the saved hits as SMILES.
                let preview = try await OpenBabel.run([outPath, "-osmi", "-l", "\(Self.previewLimit)"])
                self.hits = Self.parseSmiles(preview.output)
            } else {
                self.hits = Self.parseSmiles(result.output)
            }
            self.status = "\(count) hit\(count == 1 ? "" : "s")" +
                (count > Self.previewLimit && !opts.namesOnly ? " (showing first \(Self.previewLimit))" : "")
        }
    }

    nonisolated static func parseSmiles(_ text: String) -> [SearchHit] {
        text.split(separator: "\n").prefix(previewLimit).enumerated().map { i, line in
            let parts = line.split(separator: "\t", maxSplits: 1)
            let smiles = String(parts.first ?? "")
            let title = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""
            return SearchHit(id: i, smiles: smiles, title: title)
        }
    }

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
        guard parts.count == 2 else { return }
        options.databasePath = parts[0]
        options.query = parts[1]
        while !ketcher.isReady { try? await Task.sleep(nanoseconds: 200_000_000) }
        search()
        while isRunning { try? await Task.sleep(nanoseconds: 100_000_000) }
        guard hits.count > 1 else { NSLog("[SearchTest] only %d hits", hits.count); return }
        selectedHit = hits[1].id
        editHitInKetcher()
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        let inEditor = (try? await ketcher.smiles()) ?? "?"
        let canonical = { (s: String) async -> String in
            (try? await OpenBabel.runChecked(["-:" + s, "-ocan"]).output
                .split(separator: "\t").first.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }) ?? ""
        }
        let same = await canonical(inEditor) == canonical(hits[1].smiles)
        NSLog("[SearchTest] hits=%d selected=%@ editor=%@ sameMolecule=%@", hits.count, hits[1].smiles, inEditor, same ? "yes" : "no")
    }
    #endif

    func copyResults() {
        let text = options.namesOnly ? names.joined(separator: "\n")
            : hits.map { $0.smiles + "\t" + $0.title }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        status = "Copied"
    }
}

struct SearchView: View {
    @StateObject private var model = SearchViewModel()

    var body: some View {
        HSplitView {
            editorColumn.frame(minWidth: 380, idealWidth: 460)
            VStack(alignment: .leading, spacing: 10) {
                searchForm
                RunBar(model: model, title: "Search") { model.search() }
                resultsArea
                LogView(text: model.log).frame(minHeight: 70, idealHeight: 90)
            }
            .padding()
            .frame(minWidth: 560)
        }
        .task { await model.load() }
        #if DEBUG
        .task { await model.debugSearch() }
        #endif
    }

    private var editorColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Query structure").font(.headline)
            KetcherEditorView(controller: model.ketcher)
                .frame(minHeight: 380)
                .border(Color(nsColor: .separatorColor))
                .overlay {
                    if !model.ketcher.isReady { ProgressView("Loading editor…") }
                }
            HStack {
                Button("Use drawn as SMILES") { model.useDrawn(asSmarts: false) }
                Button("Use drawn as SMARTS") { model.useDrawn(asSmarts: true) }
                Spacer()
                Button("Edit query") { model.loadQueryIntoEditor() }
                    .help("Load the query text into the editor")
            }
            .disabled(!model.ketcher.isReady)
            Text("SMILES matches whole substructures; SMARTS allows query features such as [#6], ~ or [!O].")
                .font(.caption).foregroundStyle(.secondary)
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
            }
            FileField(label: "Search in", path: $model.options.databasePath) { _ in model.refreshIndexInfo() }
            HStack {
                Text("").frame(width: 90)
                FormatPicker(label: "Format", code: $model.options.databaseFormat, input: true)
                    .frame(maxWidth: 360)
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
                Spacer()
            }
            HStack {
                Text("Fingerprint").frame(width: 90, alignment: .trailing)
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
            }
            HStack {
                Text("").frame(width: 90)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.indexInfo).font(.caption).foregroundStyle(.secondary)
                    if model.options.fingerprint.hasPrefix("ECFP") && !model.options.kind.isSimilarity {
                        Text("ECFP fingerprints are meant for similarity; substructure pre-screening works best with FP2.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
            }
            HStack {
                Text("").frame(width: 90)
                Toggle("Names only", isOn: $model.options.namesOnly).help("Return just the molecule names (-otxt)")
                Toggle("Tanimoto in title", isOn: $model.options.addTanimotoToTitle).help("Append the Tanimoto score to each title (-aa)")
                    .disabled(!model.options.kind.isSimilarity)
                Text("Max candidates")
                TextField("4000", text: $model.options.maxCandidates).frame(width: 60)
            }
            FileField(label: "Save hits to", path: $model.outputPath, save: true)
            if !model.options.namesOnly {
                HStack {
                    Text("").frame(width: 90)
                    FormatPicker(label: "Format", code: $model.outputFormat, input: false).frame(maxWidth: 360)
                }
            }
        }
    }

    private var resultsArea: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(model.options.namesOnly ? "Names" : "Results").font(.headline)
                    Text("\(model.options.namesOnly ? model.names.count : model.hits.count)")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !model.options.namesOnly {
                        Button("Edit in Ketcher") { model.editHitInKetcher() }
                            .disabled(model.selectedHit == nil || !model.ketcher.isReady)
                            .help("Copy the selected structure into the editor to modify it as a new query (or double-click a row)")
                    }
                    Button("Copy") { model.copyResults() }
                        .disabled(model.hits.isEmpty && model.names.isEmpty)
                }
                if model.options.namesOnly {
                    List(model.names, id: \.self) { Text($0).textSelection(.enabled) }
                } else {
                    Table(model.hits, selection: $model.selectedHit) {
                        TableColumn("#") { Text("\($0.id + 1)").foregroundStyle(.secondary) }.width(40)
                        TableColumn("Title", value: \.title).width(min: 80, ideal: 140)
                        TableColumn("SMILES", value: \.smiles)
                    }
                    .onChange(of: model.selectedHit) { _ in model.showSelected() }
                    .contextMenu(forSelectionType: SearchHit.ID.self) { ids in
                        Button("Edit in Ketcher") { model.editHitInKetcher(ids.first) }
                            .disabled(ids.isEmpty || !model.ketcher.isReady)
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
            .frame(minWidth: 300)
            HTMLView(html: model.depictionHTML).frame(minWidth: 200, minHeight: 180)
        }
        .frame(minHeight: 200)
    }
}

final class SearchTabController: SwiftUITabController {
    override func makeView() -> AnyView { AnyView(SearchView()) }
}
