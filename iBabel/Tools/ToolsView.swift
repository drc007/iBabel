//
//  ToolsView.swift
//  iBabel
//
//  The Tools tab: a sidebar of tools and a form for the selected one, with shared
//  run/cancel, log, result tables and a 3D preview.
//

import SwiftUI

struct PropertyRow: Identifiable { let id: Int; let values: [String: String] }
struct EnergyRow: Identifiable { let id: Int; let title: String; let smiles: String; let energy: Double? }
struct DistanceRow: Identifiable { let id: Int; let title: String; let distance: Double }

@MainActor
final class ToolsViewModel: TaskViewModel {
    @Published var selected: ToolKind? = .gen3D
    @Published var settings = ToolSettings()
    @Published var forcefields: [String] = ["MMFF94", "MMFF94s", "UFF", "GAFF", "Ghemical"]
    @Published var textOutput = ""
    @Published var propertyRows: [PropertyRow] = []
    @Published var energyRows: [EnergyRow] = []
    @Published var distanceRows: [DistanceRow] = []
    @Published var previewHTML = MoleculeHTML.message("Run a tool to preview its output in 3D")

    // Random selection
    @Published var sampleRows: [RandomSelection.Selected] = []
    @Published var sampleFields: [String] = []
    @Published var sampleProgress: RandomSelection.Progress?
    @Published var sampleSecondsLeft: Double?
    @Published var sampleEstimateTime = Date()
    @Published var duplicateRows: [DuplicateCheck.Duplicate] = []

    func load() async {
        let ffs = await OpenBabel.plugins("forcefields").map(\.id)
        if !ffs.isEmpty { forcefields = ffs }
    }

    /// The output path random selection / duplicate check filled in itself; it follows the
    /// options and input until the user picks or types a different one.
    private(set) var autoOutputPath: String?

    /// `<input>_random_<N>.<ext>`, or `<input>_random.<ext>` while the size isn't a number.
    nonisolated static func randomOutputPath(for input: URL, count: String) -> String {
        let ext = input.pathExtension.isEmpty ? "sdf" : input.pathExtension
        let base = input.deletingPathExtension().path
        if let n = Int(count.trimmingCharacters(in: .whitespaces)), n > 0 {
            return base + "_random_\(n)." + ext
        }
        return base + "_random." + ext
    }

    /// `<input>_duplicates.<ext>` when marking, `<input>_unique.<ext>` when removing duplicates.
    nonisolated static func duplicatesOutputPath(for input: URL, delete: Bool) -> String {
        let ext = input.pathExtension.isEmpty ? "sdf" : input.pathExtension
        return input.deletingPathExtension().path + (delete ? "_unique." : "_duplicates.") + ext
    }

    private func autoPath(for url: URL) -> String? {
        switch selected {
        case .randomSelection: return Self.randomOutputPath(for: url, count: settings.sampleSize)
        case .duplicates: return Self.duplicatesOutputPath(for: url, delete: settings.deleteDuplicates)
        default: return nil
        }
    }

    func resetOutput() {
        settings.outputPath = ""
        autoOutputPath = nil
    }

    /// Called when an option that is part of the automatic output name changes.
    func sampleSizeChanged() {
        guard !settings.inputPath.isEmpty, let auto = autoOutputPath, settings.outputPath == auto,
              let path = autoPath(for: URL(fileURLWithPath: settings.inputPath)) else { return }
        settings.outputPath = path
        autoOutputPath = path
    }

    func inputChosen(_ url: URL) {
        if let path = autoPath(for: url) {
            detectFields(url)
            if settings.outputPath.isEmpty || settings.outputPath == autoOutputPath {
                settings.outputPath = path
                autoOutputPath = path
            }
            return
        }
        guard settings.outputPath.isEmpty, let kind = selected else { return }
        let base = url.deletingPathExtension()
        switch kind {
        case .gen3D, .conformers, .confab, .minimise, .align, .rotate:
            settings.outputPath = base.path + "_" + suffix(kind) + ".sdf"
        case .properties, .symmetry, .thermo, .spectrophore, .probe:
            settings.outputPath = base.path + "_" + suffix(kind) + ".txt"
        case .tautomers:
            settings.outputPath = base.path + "_tautomers.smi"
        default: break
        }
    }

    private func suffix(_ kind: ToolKind) -> String {
        switch kind {
        case .gen3D: return "3D"
        case .conformers: return "conformers"
        case .confab: return "confab"
        case .minimise: return "min"
        case .align: return "aligned"
        case .rotate: return "rotated"
        case .properties: return "props"
        case .symmetry: return "symmetry"
        case .thermo: return "thermo"
        case .spectrophore: return "spectrophores"
        case .probe: return "probe"
        default: return "out"
        }
    }

    func clearResults() {
        textOutput = ""; propertyRows = []; energyRows = []; distanceRows = []
        sampleRows = []; sampleProgress = nil; sampleSecondsLeft = nil; duplicateRows = []
    }

    func run() {
        if selected == .randomSelection { randomSelection(); return }
        if selected == .duplicates { duplicateCheck(); return }
        guard let kind = selected, Alerts.requireObabel() else { return }
        let s = settings
        let cmd: (tool: String, args: [String], stdoutToFile: Bool)
        do { cmd = try s.command(for: kind) } catch { status = error.localizedDescription; return }
        if cmd.tool != "obabel", OpenBabel.toolURL(cmd.tool) == nil {
            Alerts.show("\(cmd.tool) was not found", info: "It should be in the same folder as obabel. Some Open Babel packages leave it out.")
            return
        }
        clearResults()
        perform("Running \(kind.rawValue)") {
            let outURL = cmd.stdoutToFile ? URL(fileURLWithPath: s.outputPath) : nil
            let result: ProcessResult
            do {
                result = try await self.runLogged(cmd.args, tool: cmd.tool, stdoutFile: outURL,
                                                 tolerateFailure: cmd.tool != "obabel")
            } catch ProcessRunnerError.crashed where kind == .conformers && s.conformerMethod == .genetic {
                self.appendLog("The genetic-algorithm conformer search crashes in Open Babel 3.2.1. "
                               + "Choose Random, Weighted, Systematic or Fast systematic instead (they use a force field).")
                throw ProcessRunnerError.crashed(command: "obabel --conformer", signal: 6)
            }
            let text = outURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? result.output
            switch kind {
            case .properties:
                self.propertyRows = ToolOutput.parseProperties(text).enumerated().map { PropertyRow(id: $0, values: $1) }
            case .energy:
                self.energyRows = ToolOutput.parseEnergies(text).enumerated()
                    .map { EnergyRow(id: $0, title: $1.title, smiles: $1.smiles, energy: $1.energy) }
            case .symmetry:
                // obsym prints the point group of each molecule on stderr.
                let groups = result.errorOutput.split(separator: "\n").filter { $0.contains("Point Group") }
                self.textOutput = groups.enumerated().map { "\($0 + 1): \($1)" }.joined(separator: "\n")
                    + (outURL == nil ? "" : "\n\nSymmetrised structures saved to \(s.outputPath)")
            default:
                self.textOutput = text.count > 200_000 ? String(text.prefix(200_000)) + "\n… (truncated; see the output file)" : text
            }
            if let n = OpenBabel.convertedCount(in: result.errorOutput) {
                self.status = "\(n) molecule\(n == 1 ? "" : "s") written"
            } else {
                self.status = "Done"
            }
            if kind.produces3D, !s.outputPath.isEmpty { await self.preview(URL(fileURLWithPath: s.outputPath)) }
        }
    }

    func preview(_ url: URL) async {
        do {
            let sdf = try await OpenBabel.runChecked([url.path, "-l", "1", "-osdf"]).output
            previewHTML = MoleculeHTML.viewer3D(sdf, format: "sdf")
        } catch {
            previewHTML = MoleculeHTML.message("No preview available")
        }
    }

    /// Ranks the dataset's spectrophores (the output file) by distance to the query's.
    func spectrophoreSearch() {
        let s = settings
        guard !s.spectrophoreQueryPath.isEmpty, !s.inputPath.isEmpty else {
            status = "Choose the dataset (input) and a query molecule file."; return
        }
        clearResults()
        perform("Comparing spectrophores") {
            let q = try await self.runLogged(s.spectrophoreArgs(input: s.spectrophoreQueryPath), tool: "obspectrophore")
            guard let query = ToolOutput.parseSpectrophores(q.output).first else {
                throw ToolSettings.BuildError.missing("a query file with 3D coordinates")
            }
            let datasetText: String
            if !s.outputPath.isEmpty, FileManager.default.fileExists(atPath: s.outputPath) {
                datasetText = try String(contentsOfFile: s.outputPath, encoding: .utf8)
                self.appendLog("Using spectrophores saved in \(s.outputPath)")
            } else {
                datasetText = try await self.runLogged(s.spectrophoreArgs(input: s.inputPath), tool: "obspectrophore").output
            }
            let rows = ToolOutput.parseSpectrophores(datasetText)
                .map { (title: $0.title, distance: ToolOutput.euclidean(query.values, $0.values)) }
                .sorted { $0.distance < $1.distance }
            self.distanceRows = rows.enumerated().map { DistanceRow(id: $0, title: $1.title.isEmpty ? "record \($0 + 1)" : $1.title, distance: $1.distance) }
            self.status = "\(rows.count) molecules ranked (smaller distance = more similar)"
        }
    }

    // MARK: Random selection

    /// Reads the SD fields near the start of the file and picks MW / logP fields if present.
    func detectFields(_ url: URL) {
        sampleFields = []
        settings.mwSource = .calculate
        settings.logPSource = .calculate
        settings.dupKeySource = .calculate
        guard (try? RandomSelection.isSDF(url)) == true else { return }
        Task {
            let tags = (try? await Task.detached { try FileScanner.sdTags(url, limitBytes: 5 << 20) }.value) ?? []
            guard self.settings.inputPath == url.path else { return }
            self.sampleFields = tags
            if let f = RandomSelection.matchingFields(tags, for: .mw).first { self.settings.mwSource = .field(f) }
            if let f = RandomSelection.matchingFields(tags, for: .logP).first { self.settings.logPSource = .field(f) }
            if let f = DuplicateCheck.matchingFields(tags).first { self.settings.dupKeySource = .field(f) }
        }
    }

    private func parseRange(_ on: Bool, _ lo: String, _ hi: String, _ what: String) throws -> RandomSelection.ValueRange? {
        guard on else { return nil }
        let l = lo.trimmingCharacters(in: .whitespaces), h = hi.trimmingCharacters(in: .whitespaces)
        guard l.isEmpty || Double(l) != nil, h.isEmpty || Double(h) != nil else {
            throw ToolSettings.BuildError.missing("numbers for the \(what) range (leave one empty for no limit)")
        }
        return RandomSelection.ValueRange(min: Double(l), max: Double(h))
    }

    static func duration(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "unknown" }
        if seconds < 1 { return "under a second" }
        if seconds < 90 { return "\(Int(seconds.rounded())) s" }
        if seconds < 5400 { return "\(Int((seconds / 60).rounded())) min" }
        return String(format: "%.1f h", seconds / 3600)
    }

    func randomSelection() {
        let s = settings
        let options: RandomSelection.Options
        do {
            guard !s.inputPath.isEmpty else { throw ToolSettings.BuildError.missing("an input file") }
            guard !s.outputPath.isEmpty else { throw ToolSettings.BuildError.missing("an output file") }
            guard let n = Int(s.sampleSize.trimmingCharacters(in: .whitespaces)), n > 0 else {
                throw ToolSettings.BuildError.missing("how many molecules to pick")
            }
            let seedText = s.seed.trimmingCharacters(in: .whitespaces)
            guard seedText.isEmpty || UInt64(seedText) != nil else {
                throw ToolSettings.BuildError.missing("a whole number for the seed, or leave it empty")
            }
            let input = URL(fileURLWithPath: s.inputPath)
            guard input.standardizedFileURL != URL(fileURLWithPath: s.outputPath).standardizedFileURL else {
                throw ToolSettings.BuildError.missing("an output file different from the input")
            }
            let sdf = try RandomSelection.isSDF(input)
            options = RandomSelection.Options(
                input: input, output: URL(fileURLWithPath: s.outputPath), sdf: sdf, count: n,
                mwRange: try parseRange(s.filterMW, s.mwMin, s.mwMax, "MW"),
                logPRange: try parseRange(s.filterLogP, s.logPMin, s.logPMax, "logP"),
                mwSource: sdf ? s.mwSource : .calculate, logPSource: sdf ? s.logPSource : .calculate,
                seed: UInt64(seedText) ?? UInt64.random(in: 1 ... 999_999),
                keepFileOrder: s.keepFileOrder, existingFields: sampleFields,
                obabel: OpenBabel.obabelURL)
        } catch {
            status = error.localizedDescription; return
        }
        if !options.calculated.isEmpty && !Alerts.requireObabel() { return }

        clearResults()
        let est = RandomSelection.estimate(fileSize: RandomSelection.fileSize(options.input), options: options)
        appendLog("Random selection of \(options.count) from \(options.input.lastPathComponent) (seed \(options.seed)). "
                  + "Estimated ≈ \(Self.duration(est.index)) to index + ≈ \(Self.duration(est.select)) to select.")
        sampleProgress = RandomSelection.Progress(phase: .indexing, fraction: 0, secondsLeft: est.index + est.select)
        sampleSecondsLeft = est.index + est.select
        sampleEstimateTime = Date()

        perform("Selecting") {
            do {
                let outcome = try await RandomSelection.run(options, progress: { p in
                    Task { @MainActor in self.showProgress(p) }
                }, confirmLongRun: { secs in
                    await MainActor.run {
                        Alerts.confirm("This selection will take about \(Self.duration(secs))",
                                       info: "Few molecules pass the MW and logP range, so many records have to be checked. Continue, or cancel and widen the range?",
                                       button: "Continue")
                    }
                })
                self.sampleProgress = nil
                self.sampleRows = outcome.selected
                #if DEBUG
                FileHandle.standardError.write(Data("DONE \(Date().timeIntervalSince1970)\n".utf8))
                #endif
                self.textOutput = self.summaryText(outcome, options: options)
                let short = outcome.summary.accepted < options.count
                self.status = "\(outcome.summary.accepted.formatted()) molecules written" + (short ? " (fewer pass the filters than requested)" : "")
            } catch is CancellationError {
                self.cancelledSummary(); throw CancellationError()
            }
        }
    }

    private func cancelledSummary() {
        let examined = sampleProgress?.examined ?? 0
        sampleProgress = nil
        textOutput = examined > 0 ? "Cancelled after examining \(examined.formatted()) records. No file was written."
                                  : "Cancelled while indexing the file. No file was written."
    }

    // MARK: Duplicate check

    func duplicateCheck() {
        let s = settings
        let options: DuplicateCheck.Options
        do {
            guard !s.inputPath.isEmpty else { throw ToolSettings.BuildError.missing("an input file") }
            guard !s.outputPath.isEmpty else { throw ToolSettings.BuildError.missing("an output file") }
            let input = URL(fileURLWithPath: s.inputPath)
            guard input.standardizedFileURL != URL(fileURLWithPath: s.outputPath).standardizedFileURL else {
                throw ToolSettings.BuildError.missing("an output file different from the input")
            }
            let sdf = try RandomSelection.isSDF(input)
            options = DuplicateCheck.Options(
                input: input, output: URL(fileURLWithPath: s.outputPath), sdf: sdf,
                keySource: sdf ? s.dupKeySource : .calculate, match: s.dupMatch,
                deleteDuplicates: s.deleteDuplicates, existingFields: sampleFields, obabel: OpenBabel.obabelURL)
        } catch {
            status = error.localizedDescription; return
        }
        if options.keySource == .calculate && !Alerts.requireObabel() { return }

        clearResults()
        let est = DuplicateCheck.estimate(fileSize: RandomSelection.fileSize(options.input), records: nil, options: options)
        appendLog("Duplicate check of \(options.input.lastPathComponent) by \(options.match == .full ? "full InChIKey" : "InChIKey connectivity block"). "
                  + "Estimated ≈ \(Self.duration(est)).")
        sampleProgress = RandomSelection.Progress(phase: .indexing, fraction: 0, secondsLeft: est)
        sampleSecondsLeft = est
        sampleEstimateTime = Date()

        perform("Checking") {
            do {
                let outcome = try await DuplicateCheck.run(options) { p in
                    Task { @MainActor in self.showProgress(p) }
                }
                self.sampleProgress = nil
                self.duplicateRows = outcome.duplicates
                #if DEBUG
                FileHandle.standardError.write(Data("DONE \(Date().timeIntervalSince1970)\n".utf8))
                #endif
                self.textOutput = self.duplicateSummary(outcome.summary, options: options)
                let d = outcome.summary.duplicates
                self.status = d == 0 ? "No duplicates found"
                    : "\(d.formatted()) duplicate\(d == 1 ? "" : "s") " + (options.deleteDuplicates ? "removed" : "marked")
            } catch is CancellationError {
                let checked = self.sampleProgress?.examined ?? 0
                self.sampleProgress = nil
                self.textOutput = checked > 0 ? "Cancelled after checking \(checked.formatted()) records. No file was written."
                                              : "Cancelled while indexing the file. No file was written."
                throw CancellationError()
            }
        }
    }

    private func duplicateSummary(_ s: DuplicateCheck.Summary, options o: DuplicateCheck.Options) -> String {
        func secs(_ t: Double) -> String { String(format: "%.1f s", t) }
        let source: String
        switch o.keySource {
        case .calculate: source = "calculated by Open Babel, saved as <\(o.keyField)>"
        case .field(let f): source = "from field <\(f)>" + (s.keysCalculated > 0 ? "; \(s.keysCalculated.formatted()) missing or invalid, calculated and saved as <\(o.keyField)>" : "")
        }
        var lines = [
            "\(s.written.formatted()) records written to \(o.output.path)" + (o.deleteDuplicates ? " (duplicates removed, first occurrences kept)" : ""),
            "Records in file:     \(s.records.formatted())  (indexed in \(secs(s.indexSeconds)))",
            "InChIKeys:           \(source)  (\(secs(s.keySeconds)))",
            "Matched on:          \(o.match.rawValue)  (hash table, \(String(format: "%.0f", s.matchSeconds * 1000)) ms)",
            "Unique structures:   \(s.unique.formatted())",
            "Duplicated structures: \(s.groups.formatted())  (marked first)",
            "Duplicate records:   \(s.duplicates.formatted())  (marked yes" + (o.deleteDuplicates ? ", removed)" : ")"),
        ]
        if s.noKey > 0 { lines.append("No InChIKey (unreadable or empty): \(s.noKey.formatted())  (marked no key)") }
        lines.append("Written in \(secs(s.writeSeconds)). Every record has a <duplicate> field (no, first, yes); repeats also have <duplicate_of>.")
        if s.duplicates > DuplicateCheck.rowLimit { lines.append("The table shows the first \(DuplicateCheck.rowLimit.formatted()) duplicates.") }
        return lines.joined(separator: "\n")
    }

    private func showProgress(_ p: RandomSelection.Progress) {
        guard isRunning else { return }
        let phaseChanged = sampleProgress?.phase != p.phase
        sampleProgress = p
        #if DEBUG
        if ProcessInfo.processInfo.environment["IBABEL_ETA_LOG"] == "1" {
            FileHandle.standardError.write(Data(String(format: "ETA %.2f %@ f=%.3f left=%.1f smoothed=%.1f examined=%d accepted=%d\n",
                Date().timeIntervalSince1970, "\(p.phase)", p.fraction, p.secondsLeft ?? -1, sampleSecondsLeft ?? -1,
                p.examined, p.accepted).utf8))
        }
        #endif
        if let left = p.secondsLeft, left.isFinite {
            // Smooth the estimate so it doesn't jump with each batch.
            // Smooth against the countdown value, not the stale one.
            let shown = sampleSecondsLeft.map { $0 - Date().timeIntervalSince(sampleEstimateTime) }
            sampleSecondsLeft = phaseChanged ? left : shown.map { $0.isFinite ? 0.7 * max($0, 0) + 0.3 * left : left } ?? left
            sampleEstimateTime = Date()
        } else if p.phase == .writing {
            sampleSecondsLeft = nil
        }
    }

    private func summaryText(_ o: RandomSelection.Outcome, options: RandomSelection.Options) -> String {
        let s = o.summary
        func source(_ p: RandomSelection.Property) -> String {
            guard options.range(p) != nil else { return "not filtered" }
            switch options.source(p) {
            case .calculate: return "calculated by Open Babel, saved as <\(options.outputField(p))>"
            case .field(let f): return "from field <\(f)>"
            }
        }
        func range(_ r: RandomSelection.ValueRange?) -> String {
            guard let r else { return "" }
            return " \(r.min.map { String($0) } ?? "–∞") to \(r.max.map { String($0) } ?? "∞"),"
        }
        var lines = [
            "\(s.accepted.formatted()) of \(options.count.formatted()) requested written to \(options.output.path)",
            "Records in file:    \(s.records.formatted())  (indexed in \(String(format: "%.1f", s.indexSeconds)) s)",
            "Records examined:   \(s.examined.formatted())  (\(String(format: "%.1f", s.selectSeconds)) s)",
            "MW:  \(range(options.mwRange)) \(source(.mw)); outside range: \(s.outsideMW.formatted())",
            "logP:\(range(options.logPRange)) \(source(.logP)); outside range: \(s.outsideLogP.formatted())",
        ]
        if s.missing > 0 { lines.append("Missing or non-numeric values: \(s.missing.formatted())") }
        if s.unreadable > 0 { lines.append("Not readable by Open Babel: \(s.unreadable.formatted())") }
        lines.append("Seed: \(options.seed)  (enter it in Seed to repeat this selection)")
        if s.accepted < options.count { lines.append("Only \(s.accepted.formatted()) molecules in the file pass the filters.") }
        return lines.joined(separator: "\n")
    }

    // MARK: File utilities

    func countFile() {
        let path = settings.inputPath
        guard !path.isEmpty else { status = "Choose an input file."; return }
        let url = URL(fileURLWithPath: path)
        perform("Counting") {
            let start = Date()
            let c = try await Task.detached { try FileScanner.count(url) }.value
            let secs = Date().timeIntervalSince(start)
            self.textOutput = "\(url.lastPathComponent)\nLines:       \(c.lines.formatted())\nSD records:  \(c.records.formatted())\n(\(String(format: "%.2f", secs)) s)"
            self.status = "Done"
        }
    }

    func showHead() {
        let path = settings.inputPath
        guard !path.isEmpty, let n = Int(settings.headLines), n > 0 else { status = "Choose a file and number of lines."; return }
        perform("Reading") {
            self.textOutput = try await Task.detached { try FileUtilities.head(URL(fileURLWithPath: path), lines: n) }.value
            self.status = "First \(n) lines"
        }
    }

    func listTags() {
        let path = settings.inputPath
        guard !path.isEmpty else { status = "Choose an input file."; return }
        perform("Reading SD fields") {
            let tags = try await Task.detached { try FileScanner.sdTags(URL(fileURLWithPath: path)) }.value
            self.textOutput = tags.isEmpty ? "No SD fields found." : tags.joined(separator: "\n")
            self.status = "\(tags.count) fields"
        }
    }

    func splitFile() {
        let path = settings.inputPath
        guard !path.isEmpty, let n = Int(settings.splitSize), n > 0 else { status = "Choose a file and pieces size."; return }
        let folder = settings.outputPath.isEmpty ? nil : URL(fileURLWithPath: settings.outputPath, isDirectory: true)
        perform("Splitting") {
            let files = try await Task.detached {
                try FileUtilities.split(URL(fileURLWithPath: path), recordsPerFile: n, outputFolder: folder)
            }.value
            self.textOutput = "Wrote \(files.count) files:\n" + files.map(\.path).joined(separator: "\n")
            self.status = "\(files.count) files written"
        }
    }
}

struct ToolsView: View {
    @StateObject private var model = ToolsViewModel()

    var body: some View {
        NavigationSplitView {
            sidebar
            .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        } detail: {
            if let kind = model.selected {
                ToolDetail(model: model, kind: kind)
                    .id(kind)
            } else {
                Text("Choose a tool").foregroundStyle(.secondary)
            }
        }
        .onChange(of: model.selected) { _ in model.clearResults(); model.resetOutput() }
        .onChange(of: model.settings.sampleSize) { _ in model.sampleSizeChanged() }
        .onChange(of: model.settings.deleteDuplicates) { _ in model.sampleSizeChanged() }
        .task { await model.load() }
        #if DEBUG
        .task {
            // IBABEL_TOOLS="<tool name>|<input>" selects a tool and runs it (screenshots).
            let parts = (ProcessInfo.processInfo.environment["IBABEL_TOOLS"] ?? "").components(separatedBy: "|")
            // An optional third part sets the output file; IBABEL_RANDOM="n|mwMin|mwMax|logPMin|logPMax|seed"
            // sets the random-selection options; IBABEL_DUP="full|connectivity" + "|mark|delete" the duplicate check.
            guard parts.count >= 2, let kind = ToolKind.allCases.first(where: { $0.rawValue.hasPrefix(parts[0]) }) else { return }
            model.selected = kind
            try? await Task.sleep(nanoseconds: 400_000_000)
            model.settings.inputPath = parts[1]
            model.settings.forcefield = "MMFF94"
            if parts.count > 2 { model.settings.outputPath = parts[2] }
            model.inputChosen(URL(fileURLWithPath: parts[1]))
            let r = (ProcessInfo.processInfo.environment["IBABEL_RANDOM"] ?? "").components(separatedBy: "|")
            if r.count == 6 {
                model.settings.sampleSize = r[0]
                model.settings.mwMin = r[1]; model.settings.mwMax = r[2]
                model.settings.logPMin = r[3]; model.settings.logPMax = r[4]
                model.settings.seed = r[5]
            }
            let d = (ProcessInfo.processInfo.environment["IBABEL_DUP"] ?? "").components(separatedBy: "|")
            if kind == .duplicates, d.count == 2 {
                model.settings.dupMatch = d[0] == "connectivity" ? .connectivity : .full
                model.settings.deleteDuplicates = d[1] == "delete"
            }
            if kind == .randomSelection || kind == .duplicates { try? await Task.sleep(nanoseconds: 500_000_000) }   // field detection
            model.run()
        }
        #endif
    }
}

extension ToolsView {
    /// True in DEBUG screenshot runs, where the system's sidebar selection can't be captured.
    private var drawsOwnSelection: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["IBABEL_SNAPSHOT_DIR"] != nil
        #else
        return false
        #endif
    }

    @ViewBuilder fileprivate var sidebar: some View {
        if drawsOwnSelection {
            List { sidebarSections }
        } else {
            List(selection: $model.selected) { sidebarSections }
        }
    }

    @ViewBuilder private var sidebarSections: some View {
        Section("Open Babel operations") { ForEach(ToolKind.obabelOps) { row($0) } }
        Section("Open Babel programs") { ForEach(ToolKind.programs) { row($0) } }
        Section("Utilities") { row(.fileUtilities); row(.randomSelection); row(.duplicates) }
    }

    @ViewBuilder private func row(_ kind: ToolKind) -> some View {
        if drawsOwnSelection {
            let selected = model.selected == kind
            Label(kind.rawValue, systemImage: kind.symbol)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .padding(.vertical, 3).padding(.horizontal, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 5).fill(selected ? Color.accentColor : Color.clear))
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
        } else {
            Label(kind.rawValue, systemImage: kind.symbol).tag(kind)
        }
    }
}

struct ToolDetail: View {
    @ObservedObject var model: ToolsViewModel
    let kind: ToolKind

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(kind.rawValue).font(.title2.bold())
            Text(kind.summary).foregroundStyle(.secondary)
            FileField(label: kind == .rmsd ? "Reference" : (kind == .align ? "Molecules" : "Input"),
                      path: $model.settings.inputPath, onChoose: model.inputChosen)
            if ToolKind.obabelOps.contains(kind) {
                HStack {
                    Text("").frame(width: 90)
                    FormatPicker(label: "Format", code: $model.settings.inputFormat, input: true).frame(maxWidth: 360)
                }
            }
            if kind != .energy {
                FileField(label: outputLabel, path: $model.settings.outputPath, save: kind != .fileUtilities)
            }
            Divider()
            form
            let tracked = kind == .randomSelection || kind == .duplicates
            if tracked, model.isRunning, let p = model.sampleProgress {
                SelectionProgressRow(progress: p, secondsLeft: model.sampleSecondsLeft, estimatedAt: model.sampleEstimateTime,
                                     total: Int(model.settings.sampleSize) ?? 0, duplicates: kind == .duplicates) {
                    model.cancel()
                }
            }
            if kind != .fileUtilities {
                RunBar(model: model, title: kind == .randomSelection ? "Select" : (kind == .duplicates ? "Check" : "Run"),
                       showsCancel: !tracked || model.sampleProgress == nil) { model.run() }
            } else {
                HStack { Spacer(); if model.isRunning { ProgressView().controlSize(.small) }; Text(model.status).foregroundStyle(.secondary) }
            }
            results
            LogView(text: model.log).frame(minHeight: 60, idealHeight: 80, maxHeight: 120)
        }
        .padding()
    }

    private var outputLabel: String {
        switch kind {
        case .fileUtilities: return "Split into"
        case .rmsd: return "Re-oriented"
        case .properties, .symmetry, .thermo, .tautomers, .probe, .spectrophore: return "Save to"
        default: return "Output"
        }
    }

    @ViewBuilder private var form: some View {
        let s = $model.settings
        switch kind {
        case .gen3D:
            Picker("Speed / quality", selection: s.gen3DSpeed) {
                ForEach(ConvertOptions.gen3DSpeeds, id: \.self) { Text($0).tag($0) }
            }.frame(width: 300)

        case .conformers:
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                GridRow {
                    Picker("Method", selection: s.conformerMethod) {
                        ForEach(ToolSettings.ConformerMethod.allCases) { Text($0.rawValue).tag($0) }
                    }.frame(width: 340)
                    LabeledField("Conformers", text: s.nconf)
                }
                if model.settings.conformerMethod == .genetic {
                    GridRow {
                        Text("Note: the genetic algorithm crashes in Open Babel 3.2.1; the force-field methods work.")
                            .font(.caption).foregroundStyle(.orange)
                            .gridCellColumns(2)
                    }
                    GridRow {
                        HStack {
                            LabeledField("Children", text: s.children)
                            LabeledField("Mutability", text: s.mutability)
                            LabeledField("Convergence", text: s.convergence)
                        }
                        Picker("Score", selection: s.score) {
                            ForEach(ToolSettings.scores, id: \.self) { Text($0).tag($0) }
                        }.frame(width: 200)
                    }
                } else {
                    GridRow { forcefieldPicker; EmptyView() }
                }
            }
            prepToggles
            HStack {
                Toggle("Write all conformers (--writeconformers)", isOn: s.writeConformers)
                Toggle("Sample ring torsions (--rings)", isOn: s.sampleRings)
                Toggle("Log", isOn: s.log)
            }

        case .confab:
            HStack {
                LabeledField("Max conformers tested", text: s.confabMax, width: 90)
                LabeledField("RMSD cutoff (Å)", text: s.rcutoff)
                LabeledField("Energy cutoff (kcal/mol)", text: s.ecutoff)
            }
            prepToggles
            HStack {
                Toggle("Include input conformation (--original)", isOn: s.includeOriginal)
                Toggle("Verbose", isOn: s.log)
            }

        case .minimise:
            HStack {
                forcefieldPicker
                Picker("Algorithm", selection: s.minAlgorithm) {
                    ForEach(ToolSettings.MinAlgorithm.allCases) { Text($0.rawValue).tag($0) }
                }.frame(width: 260)
            }
            HStack {
                LabeledField("Steps", text: s.steps)
                LabeledField("Convergence", text: s.crit)
                Toggle("Newton line search", isOn: s.newton)
                Toggle("Log", isOn: s.log)
            }
            HStack {
                Toggle("Non-bonded cut-offs", isOn: s.useCutoff)
                LabeledField("VDW (Å)", text: s.rvdw).disabled(!model.settings.useCutoff)
                LabeledField("Electrostatic (Å)", text: s.rele).disabled(!model.settings.useCutoff)
                LabeledField("Update every", text: s.freq).disabled(!model.settings.useCutoff)
            }

        case .energy:
            HStack { forcefieldPicker; Toggle("Log", isOn: s.log) }

        case .align:
            FileField(label: "Reference", path: s.referencePath)
            HStack {
                Text("SMARTS").frame(width: 90, alignment: .trailing)
                TextField("atoms to superimpose (blank = all atoms of the first molecule)", text: s.alignSmarts)
                    .textFieldStyle(.roundedBorder)
                Toggle("Append RMSD to title", isOn: s.appendRMSD)
            }

        case .properties, .symmetry:
            EmptyView()

        case .rmsd:
            FileField(label: "Test", path: s.rmsTestPath).disabled(model.settings.rmsCross)
            HStack {
                Toggle("First reference only (-f)", isOn: s.rmsFirstOnly)
                Toggle("Minimum RMSD (-m)", isOn: s.rmsMinimize)
                Toggle("All pairs in reference (-x)", isOn: s.rmsCross)
                Toggle("Separate fragments (-s)", isOn: s.rmsSeparate)
            }

        case .rotate:
            HStack {
                Text("SMARTS").frame(width: 90, alignment: .trailing)
                TextField("e.g. [nH]1cccc1-c1ccccc1", text: s.rotateSmarts).textFieldStyle(.roundedBorder)
            }
            HStack {
                LabeledField("Atoms (1–4 in the match)", text: s.rotateAtoms, width: 90)
                LabeledField("Angle (°)", text: s.rotateAngle)
            }

        case .spectrophore:
            HStack {
                Picker("Normalisation", selection: s.normalization) {
                    ForEach(ToolSettings.normalizations, id: \.self) { Text($0).tag($0) }
                }.frame(width: 260)
                Picker("Accuracy (°)", selection: s.accuracy) {
                    ForEach(ToolSettings.accuracies, id: \.self) { Text($0).tag($0) }
                }.frame(width: 160)
                Picker("Stereo", selection: s.stereo) {
                    ForEach(ToolSettings.stereoTreatments, id: \.self) { Text($0).tag($0) }
                }.frame(width: 160)
                LabeledField("Resolution (Å)", text: s.resolution)
            }
            Text("Spectrophores need 3D coordinates.").font(.caption).foregroundStyle(.secondary)
            HStack {
                FileField(label: "Query", path: s.spectrophoreQueryPath)
                Button("Rank by similarity") { model.spectrophoreSearch() }.disabled(model.isRunning)
            }

        case .tautomers:
            Toggle("Canonical tautomer only (-c)", isOn: s.canonicalTautomerOnly)

        case .thermo:
            HStack {
                LabeledField("Symmetry number", text: s.symmetryNumber)
                LabeledField("Rotatable bonds", text: s.rotors)
                LabeledField("dB/dT", text: s.dbdt)
                Toggle("kJ/mol", isOn: s.kJ)
            }

        case .probe:
            HStack {
                Picker("Preset", selection: Binding(
                    get: { model.settings.probeType },
                    set: { t in
                        model.settings.probeType = t
                        if let p = ToolSettings.probePresets.first(where: { $0.type == t }) { model.settings.probeCharge = p.charge }
                    })) {
                    ForEach(ToolSettings.probePresets, id: \.type) { Text("\($0.type): \($0.label)").tag($0.type) }
                    if !ToolSettings.probePresets.contains(where: { $0.type == model.settings.probeType }) {
                        Text("Custom").tag(model.settings.probeType)
                    }
                }.frame(width: 360)
                LabeledField("MMFF94 type", text: s.probeType)
                LabeledField("Charge", text: s.probeCharge)
                LabeledField("Step", text: s.probeStep)
                LabeledField("Padding", text: s.probePadding)
            }

        case .randomSelection:
            randomSelectionForm

        case .duplicates:
            duplicatesForm

        case .fileUtilities:
            HStack {
                Button("Count lines and records") { model.countFile() }
                Button("List SD fields") { model.listTags() }
                Divider().frame(height: 18)
                LabeledField("First", text: s.headLines)
                Button("Show lines") { model.showHead() }
                Divider().frame(height: 18)
                LabeledField("Molecules per file", text: s.splitSize, width: 70)
                Button("Split file") { model.splitFile() }
            }
            .disabled(model.isRunning)
            Text("Counting and splitting read the file directly, so they are fast even for multi-gigabyte files. SD files split after each $$$$; other files split by line. Leave “Split into” empty to write the pieces next to the input.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var randomSelectionForm: some View {
        let s = $model.settings
        let isSmiles = (try? RandomSelection.isSDF(URL(fileURLWithPath: model.settings.inputPath))) == false
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow {
                Text("Molecules").fixedSize().gridColumnAlignment(.trailing)
                HStack {
                    TextField("", text: s.sampleSize).textFieldStyle(.roundedBorder).frame(width: 90)
                    Text("Seed").fixedSize()
                    TextField("", text: s.seed, prompt: Text("random")).textFieldStyle(.roundedBorder).frame(width: 90)
                        .help("Enter the seed from an earlier run to repeat the same selection.")
                    Toggle("Keep file order", isOn: s.keepFileOrder)
                        .help("Off: molecules are written in the random order they were picked.")
                }
            }
            rangeRow("Molecular weight", on: s.filterMW, lo: s.mwMin, hi: s.mwMax, source: s.mwSource,
                     property: .mw, smiles: isSmiles)
            rangeRow("logP", on: s.filterLogP, lo: s.logPMin, hi: s.logPMax, source: s.logPSource,
                     property: .logP, smiles: isSmiles)
        }
        Text("Reads SD and SMILES files directly, so multi-gigabyte files are fine. Records are visited in random order and the first that pass the ranges are kept, so values are only calculated for the records checked, not the whole file. Calculated values are added to the output as new fields (SMILES: appended to the title). Leave a limit empty for no limit.")
            .font(.caption).foregroundStyle(.secondary)
    }

    @ViewBuilder private var duplicatesForm: some View {
        let s = $model.settings
        let isSmiles = (try? RandomSelection.isSDF(URL(fileURLWithPath: model.settings.inputPath))) == false
        let matches = DuplicateCheck.matchingFields(model.sampleFields)
        let others = model.sampleFields.filter { !matches.contains($0) }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("InChIKey").frame(width: 90, alignment: .trailing)
                Picker("", selection: s.dupKeySource) {
                    Text("Calculate with Open Babel").tag(DuplicateCheck.KeySource.calculate)
                    if !isSmiles && !matches.isEmpty {
                        Divider()
                        ForEach(matches, id: \.self) { Text("Field <\($0)>").tag(DuplicateCheck.KeySource.field($0)) }
                    }
                    if !isSmiles && !others.isEmpty {
                        Divider()
                        ForEach(others, id: \.self) { Text("Field <\($0)>").tag(DuplicateCheck.KeySource.field($0)) }
                    }
                }
                .labelsHidden().frame(width: 330, alignment: .leading)
            }
            HStack {
                Text("Match on").frame(width: 90, alignment: .trailing)
                Picker("", selection: s.dupMatch) {
                    ForEach(DuplicateCheck.Match.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden().frame(width: 330, alignment: .leading)
                .help("Connectivity compares only the first block of the InChIKey, so stereoisomers, isotopes and protonation states count as duplicates.")
            }
            HStack {
                Text("").frame(width: 90)
                Toggle("Delete duplicates, keeping the first occurrence", isOn: s.deleteDuplicates)
            }
        }
        Text("Every record is written with a new “duplicate” field: no, first (the first of several copies) or yes, and repeats also get “duplicate_of” naming the first. Keys come from the chosen field when it holds a valid InChIKey; otherwise Open Babel calculates them and they are added as an InChIKey field (SMILES: appended to the title).")
            .font(.caption).foregroundStyle(.secondary)
    }

    @ViewBuilder private func rangeRow(_ title: String, on: Binding<Bool>, lo: Binding<String>, hi: Binding<String>,
                                       source: Binding<RandomSelection.Source>, property: RandomSelection.Property,
                                       smiles: Bool) -> some View {
        let matches = RandomSelection.matchingFields(model.sampleFields, for: property)
        let others = model.sampleFields.filter { !matches.contains($0) }
        GridRow {
            Toggle(title, isOn: on).fixedSize().gridColumnAlignment(.trailing)
            HStack {
                Text("from").fixedSize()
                TextField("", text: lo, prompt: Text("no limit")).textFieldStyle(.roundedBorder).frame(width: 70)
                Text("to").fixedSize()
                TextField("", text: hi, prompt: Text("no limit")).textFieldStyle(.roundedBorder).frame(width: 70)
                Picker("Values", selection: source) {
                    Text("Calculate with Open Babel").tag(RandomSelection.Source.calculate)
                    if !smiles && !matches.isEmpty {
                        Divider()
                        ForEach(matches, id: \.self) { Text("Field <\($0)>").tag(RandomSelection.Source.field($0)) }
                    }
                    if !smiles && !others.isEmpty {
                        Divider()
                        ForEach(others, id: \.self) { Text("Field <\($0)>").tag(RandomSelection.Source.field($0)) }
                    }
                }
                .frame(width: 330)
            }
            .disabled(!on.wrappedValue)
        }
    }

    private var forcefieldPicker: some View {
        Picker("Force field", selection: $model.settings.forcefield) {
            ForEach(model.forcefields, id: \.self) { Text($0).tag($0) }
        }.frame(width: 240)
    }

    private var prepToggles: some View {
        HStack {
            Toggle("Add hydrogens first (-h)", isOn: $model.settings.addHydrogensFirst)
            Toggle("Generate 3D first (--gen3d fast)", isOn: $model.settings.gen3DFirst)
        }
    }

    @ViewBuilder private var results: some View {
        if kind == .duplicates && (!model.duplicateRows.isEmpty || !model.textOutput.isEmpty) {
            VStack(spacing: 6) {
                if !model.duplicateRows.isEmpty {
                    Table(model.duplicateRows) {
                        TableColumn("Record") { Text("\($0.index + 1)").monospacedDigit() }.width(70)
                        TableColumn("Title") { Text($0.title).textSelection(.enabled) }.width(min: 120, ideal: 200)
                        TableColumn("InChIKey") { Text($0.key).font(.system(.body, design: .monospaced)).textSelection(.enabled) }
                            .width(min: 200, ideal: 260)
                        TableColumn("Duplicate of") {
                            Text($0.firstTitle.isEmpty ? "record \($0.firstIndex + 1)" : "\($0.firstTitle) (record \($0.firstIndex + 1))")
                                .textSelection(.enabled)
                        }.width(min: 120, ideal: 240)
                    }
                    .frame(minHeight: 200)
                }
                LogView(text: model.textOutput).frame(height: 135)
            }
        } else if kind == .randomSelection && !model.sampleRows.isEmpty {
            VStack(spacing: 6) {
                Table(model.sampleRows) {
                    TableColumn("Record") { Text("\($0.index + 1)").monospacedDigit() }.width(70)
                    TableColumn("Title") { Text($0.title).textSelection(.enabled) }.width(min: 120, ideal: 260)
                    TableColumn("MW") { Text(Self.format($0.values[.mw], 2)).monospacedDigit() }.width(80)
                    TableColumn("logP") { Text(Self.format($0.values[.logP], 2)).monospacedDigit() }.width(70)
                    TableColumn("Values") { Text(Self.valueSource($0)) }.width(min: 80, ideal: 120)
                }
                .frame(minHeight: 120)
                LogView(text: model.textOutput).frame(height: 120)
            }
        } else if kind == .properties && !model.propertyRows.isEmpty {
            Table(model.propertyRows) {
                TableColumn("#") { Text("\($0.id + 1)") }.width(36)
                TableColumn("Formula") { Text($0.values["formula"] ?? "") }
                TableColumn("MW") { Text($0.values["mol_weight"] ?? "") }.width(70)
                TableColumn("logP") { Text($0.values["logP"] ?? "") }.width(60)
                TableColumn("PSA") { Text($0.values["PSA"] ?? "") }.width(60)
                TableColumn("MR") { Text($0.values["MR"] ?? "") }.width(60)
                TableColumn("Rotors") { Text($0.values["num_rotors"] ?? "") }.width(50)
                TableColumn("Rings") { Text($0.values["num_rings"] ?? "") }.width(50)
                TableColumn("SMILES") { SmilesCell(smiles: $0.values["canonical_SMILES"] ?? "") }.width(min: 300, ideal: 700)
            }
            .horizontalScrollBar()
        } else if kind == .energy && !model.energyRows.isEmpty {
            Table(model.energyRows) {
                TableColumn("#") { Text("\($0.id + 1)") }.width(36)
                TableColumn("Title", value: \.title)
                TableColumn("Energy (\(model.settings.forcefield))") {
                    Text($0.energy.map { String(format: "%.4f", $0) } ?? "–").monospacedDigit()
                }.width(130)
                TableColumn("SMILES") { SmilesCell(smiles: $0.smiles) }.width(min: 300, ideal: 700)
            }
            .horizontalScrollBar()
        } else if kind == .spectrophore && !model.distanceRows.isEmpty {
            Table(model.distanceRows) {
                TableColumn("Rank") { Text("\($0.id + 1)") }.width(44)
                TableColumn("Molecule", value: \.title)
                TableColumn("Distance") { Text(String(format: "%.3f", $0.distance)).monospacedDigit() }.width(90)
            }
        } else if kind.produces3D {
            HSplitView {
                LogView(text: model.textOutput).frame(minWidth: 200)
                HTMLView(html: model.previewHTML).frame(minWidth: 260, minHeight: 200)
            }
        } else {
            LogView(text: model.textOutput)
        }
    }
}

extension ToolDetail {
    static func format(_ v: Double?, _ places: Int) -> String {
        v.map { String(format: "%.\(places)f", $0) } ?? "–"
    }

    static func valueSource(_ s: RandomSelection.Selected) -> String {
        if s.values.isEmpty { return "–" }
        if s.calculated.isEmpty { return "file" }
        return s.calculated.count == s.values.count ? "calculated" : "file + calculated"
    }
}

/// Progress bar, phase, estimated time left and Cancel for random selection and duplicate check.
struct SelectionProgressRow: View {
    let progress: RandomSelection.Progress
    let secondsLeft: Double?
    let estimatedAt: Date
    let total: Int
    var duplicates = false
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ProgressView(value: min(max(progress.fraction, 0), 1)).frame(maxWidth: 260)
            Text(phaseText).monospacedDigit().lineLimit(1)
            if let left = secondsLeft, progress.phase != .writing {
                // Counts down between estimates.
                TimelineView(.periodic(from: estimatedAt, by: 1)) { context in
                    let now = max(left - context.date.timeIntervalSince(estimatedAt), 0)
                    Text(now < 1 ? "almost done" : "about \(ToolsViewModel.duration(now)) left")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
            }
            Spacer()
            Button("Cancel", role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.08)))
    }

    private var phaseText: String {
        switch progress.phase {
        case .indexing: return "Indexing records… \(Int(progress.fraction * 100))%"
        case .selecting where duplicates:
            return "InChIKeys: \(progress.examined.formatted()) of \(progress.total.formatted()) records"
        case .writing where duplicates: return "Writing…"
        case .selecting: return "Selecting: \(progress.accepted.formatted()) of \(total.formatted()) found, \(progress.examined.formatted()) checked"
        case .writing: return "Writing \(progress.accepted.formatted()) molecules…"
        }
    }
}

/// A small caption + text field pair.
struct LabeledField: View {
    let label: String
    @Binding var text: String
    var width: CGFloat = 60
    init(_ label: String, text: Binding<String>, width: CGFloat = 60) {
        self.label = label; self._text = text; self.width = width
    }
    var body: some View {
        HStack(spacing: 4) {
            Text(label)
            TextField("", text: $text).textFieldStyle(.roundedBorder).frame(width: width)
        }
    }
}

final class ToolsTabController: SwiftUITabController {
    override func makeView() -> AnyView { AnyView(ToolsView()) }
}
