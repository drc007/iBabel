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
    @Published var selected: ToolKind? = .gen3D {
        didSet { if selected != oldValue { toolChanged() } }
    }
    /// The tool that the status, progress and results belong to; other tools' pages don't show them.
    @Published private(set) var owner: ToolKind?
    @Published var settings = ToolSettings()
    @Published var forcefields: [String] = ["MMFF94", "MMFF94s", "UFF", "GAFF", "Ghemical"]
    @Published var textOutput = ""
    @Published var propertyRows: [PropertyRow] = []
    @Published var energyRows: [EnergyRow] = []
    @Published var distanceRows: [DistanceRow] = []
    static let noPreview = MoleculeHTML.message("Run a tool to preview its output in 3D")
    @Published var previewHTML = ToolsViewModel.noPreview

    // Random selection
    @Published var sampleRows: [RandomSelection.Selected] = []
    @Published var sampleFields: [String] = []
    @Published var sampleProgress: RandomSelection.Progress?
    @Published var sampleSecondsLeft: Double?
    @Published var sampleEstimateTime = Date()
    @Published var duplicateRows: [DuplicateCheck.Duplicate] = []
    @Published var stripRows: [SaltStripper.Changed] = []
    @Published var standardiseRows: [Standardiser.Row] = []
    // SD field rename
    @Published var showRename = false
    @Published private(set) var isRenaming = false
    private(set) var renameInput = URL(fileURLWithPath: "/")
    private(set) var renameFields: [SDFieldSummary] = []
    /// Entries in the user's salt and solvent lists (shown on the form).
    @Published var listCounts: [SaltStripper.ListKind: Int] = [:]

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

    /// `<input>_parent.<ext>`.
    nonisolated static func parentOutputPath(for input: URL) -> String {
        let ext = input.pathExtension.isEmpty ? "sdf" : input.pathExtension
        return input.deletingPathExtension().path + "_parent." + ext
    }

    private func autoPath(for url: URL) -> String? {
        switch selected {
        case .randomSelection: return Self.randomOutputPath(for: url, count: settings.sampleSize)
        case .duplicates: return Self.duplicatesOutputPath(for: url, delete: settings.deleteDuplicates)
        case .stripSalts: return Self.parentOutputPath(for: url)
        case .standardise: return Standardiser.outputPath(for: url)
        case .annotate: return url.deletingPathExtension().path + "_annotated."
            + (url.pathExtension.isEmpty ? "sdf" : url.pathExtension)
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

    /// Leaving a page clears it, unless its tool is still running or finished on another page.
    private func toolChanged() {
        resetOutput()
        guard !isRunning, owner != selected else { return }
        clearResults()
        status = ""
        owner = nil
    }

    func owns(_ kind: ToolKind) -> Bool { owner == nil || owner == kind }

    /// The status line for a tool's page.
    func status(for kind: ToolKind) -> String {
        if owns(kind) { return status }
        return isRunning ? "\(owner?.rawValue ?? "Another tool") is running…" : ""
    }

    override func perform(_ label: String, _ work: @escaping () async throws -> Void) {
        guard !isRunning else { return }
        owner = selected
        super.perform(label, work)
    }

    /// Shows a message on the current page.
    private func note(_ message: String) {
        guard !isRunning else { appendLog(message); return }
        if owner != selected { clearResults(); owner = selected }
        status = message
    }

    func clearResults() {
        previewHTML = Self.noPreview
        textOutput = ""; propertyRows = []; energyRows = []; distanceRows = []
        sampleRows = []; sampleProgress = nil; sampleSecondsLeft = nil; duplicateRows = []; stripRows = []; standardiseRows = []
    }

    func run() {
        if selected == .randomSelection { randomSelection(); return }
        if selected == .duplicates { duplicateCheck(); return }
        if selected == .stripSalts { stripSaltsAndSolvents(); return }
        if selected == .standardise { validateAndStandardise(); return }
        if selected == .annotate { addFilterAnnotation(); return }
        guard let kind = selected, Alerts.requireObabel() else { return }
        let s = settings
        let cmd: (tool: String, args: [String], stdoutToFile: Bool)
        do { cmd = try s.command(for: kind) } catch { note(error.localizedDescription); return }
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
            let text = outURL.flatMap { try? Data(contentsOf: $0) }.map { String(utf8OrLatin1: $0) } ?? result.output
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
            note("Choose the dataset (input) and a query molecule file."); return
        }
        clearResults()
        perform("Comparing spectrophores") {
            let q = try await self.runLogged(s.spectrophoreArgs(input: s.spectrophoreQueryPath), tool: "obspectrophore")
            guard let query = ToolOutput.parseSpectrophores(q.output).first else {
                throw ToolSettings.BuildError.missing("a query file with 3D coordinates")
            }
            let datasetText: String
            if !s.outputPath.isEmpty, FileManager.default.fileExists(atPath: s.outputPath) {
                datasetText = try String(utf8OrLatin1: Data(contentsOf: URL(fileURLWithPath: s.outputPath)))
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
            note(error.localizedDescription); return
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
            note(error.localizedDescription); return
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
                self.status = outcome.summary.noKeyWarning ?? (d == 0 ? "No duplicates found"
                    : "\(d.formatted()) duplicate\(d == 1 ? "" : "s") " + (options.deleteDuplicates ? "removed" : "marked"))
                if let warning = outcome.summary.noKeyWarning { self.appendLog("Warning: " + warning) }
            } catch is CancellationError {
                let checked = self.sampleProgress?.examined ?? 0
                self.sampleProgress = nil
                self.textOutput = checked > 0 ? "Cancelled after checking \(checked.formatted()) records. No file was written."
                                              : "Cancelled while indexing the file. No file was written."
                throw CancellationError()
            }
        }
    }

    // MARK: Strip salts and solvents

    /// Reads the user's lists (making them from the defaults if needed) to show their sizes.
    func refreshListCounts() {
        var counts: [SaltStripper.ListKind: Int] = [:]
        for kind in SaltStripper.ListKind.allCases {
            if let url = try? SaltStripper.userListURL(kind), let text = try? String(contentsOf: url, encoding: .utf8) {
                counts[kind] = SaltStripper.parseList(text).count
            }
        }
        listCounts = counts
    }

    func editList(_ kind: SaltStripper.ListKind) {
        do { NSWorkspace.shared.open(try SaltStripper.userListURL(kind)) }
        catch { note(error.localizedDescription) }
    }

    func showListsInFinder() {
        let urls = SaltStripper.ListKind.allCases.compactMap { try? SaltStripper.userListURL($0) }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    func restoreDefaultLists() {
        guard Alerts.confirm("Restore the default salt and solvent lists?",
                             info: "Your edited salts.smi and solvents.smi are replaced by the lists that come with iBabel.",
                             button: "Restore") else { return }
        do {
            for kind in SaltStripper.ListKind.allCases { try SaltStripper.restoreDefault(kind) }
            refreshListCounts()
            note("Default lists restored")
        } catch { note(error.localizedDescription) }
    }

    func stripSaltsAndSolvents() {
        let s = settings
        let options: SaltStripper.Options
        do {
            guard !s.inputPath.isEmpty else { throw ToolSettings.BuildError.missing("an input file") }
            guard !s.outputPath.isEmpty else { throw ToolSettings.BuildError.missing("an output file") }
            let input = URL(fileURLWithPath: s.inputPath)
            guard input.standardizedFileURL != URL(fileURLWithPath: s.outputPath).standardizedFileURL else {
                throw ToolSettings.BuildError.missing("an output file different from the input")
            }
            guard s.stripSalts || s.stripSolvents || s.neutralise else {
                throw ToolSettings.BuildError.missing("at least one of: strip salts, strip solvents, neutralise")
            }
            options = SaltStripper.Options(
                input: input, output: URL(fileURLWithPath: s.outputPath), sdf: try RandomSelection.isSDF(input),
                stripSalts: s.stripSalts, stripSolvents: s.stripSolvents, neutralise: s.neutralise,
                addFields: s.addParentFields,
                saltList: s.stripSalts ? try SaltStripper.userListURL(.salts) : nil,
                solventList: s.stripSolvents ? try SaltStripper.userListURL(.solvents) : nil,
                existingFields: sampleFields, obabel: OpenBabel.obabelURL)
        } catch {
            note(error.localizedDescription); return
        }
        guard Alerts.requireObabel() else { return }
        refreshListCounts()

        clearResults()
        let est = SaltStripper.estimate(fileSize: RandomSelection.fileSize(options.input))
        let steps = [s.stripSalts ? "salts" : nil, s.stripSolvents ? "solvents" : nil, s.neutralise ? "neutralise" : nil].compactMap { $0 }
        appendLog("Strip salts and solvents in \(options.input.lastPathComponent) (\(steps.joined(separator: ", "))). Estimated ≈ \(Self.duration(est)).")
        sampleProgress = RandomSelection.Progress(phase: .indexing, fraction: 0, secondsLeft: est)
        sampleSecondsLeft = est
        sampleEstimateTime = Date()

        perform("Stripping") {
            do {
                let outcome = try await SaltStripper.run(options) { p in
                    Task { @MainActor in self.showProgress(p) }
                }
                self.sampleProgress = nil
                self.stripRows = outcome.changed
                #if DEBUG
                FileHandle.standardError.write(Data("DONE \(Date().timeIntervalSince1970)\n".utf8))
                #endif
                self.textOutput = self.stripSummary(outcome.summary, options: options)
                let changed = outcome.summary.written - outcome.summary.unchanged
                self.status = "\(changed.formatted()) of \(outcome.summary.written.formatted()) records changed"
            } catch is CancellationError {
                let checked = self.sampleProgress?.examined ?? 0
                self.sampleProgress = nil
                self.textOutput = checked > 0 ? "Cancelled after \(checked.formatted()) records. No file was written."
                                              : "Cancelled while indexing the file. No file was written."
                throw CancellationError()
            }
        }
    }

    // MARK: Add filter annotation

    /// Writes every record of the input file with a field naming the filters it matches.
    func addFilterAnnotation() {
        let s = settings
        let o: MultiSubstructure.Options
        do {
            guard !s.annotateQuery.isEmpty else { throw ToolSettings.BuildError.missing("a file of SMARTS filters") }
            guard !s.inputPath.isEmpty else { throw ToolSettings.BuildError.missing("an input file") }
            guard !s.outputPath.isEmpty else { throw ToolSettings.BuildError.missing("an output file") }
            let input = URL(fileURLWithPath: s.inputPath)
            let output = URL(fileURLWithPath: s.outputPath)
            guard input.standardizedFileURL != output.standardizedFileURL else {
                throw ToolSettings.BuildError.missing("an output file different from the input")
            }
            guard let obabel = OpenBabel.obabelURL else { throw RandomSelection.SelectionError.noObabel }
            let field = s.annotateField.trimmingCharacters(in: .whitespaces)
            o = MultiSubstructure.Options(queryFile: URL(fileURLWithPath: s.annotateQuery), database: input,
                                          sdf: try RandomSelection.isSDF(input), output: output, obabel: obabel,
                                          annotate: true,
                                          field: field.isEmpty ? MultiSubstructure.filterField : field)
        } catch {
            note(error.localizedDescription); return
        }
        guard Alerts.requireObabel() else { return }
        clearResults()
        appendLog("Annotate \(o.database.lastPathComponent) with the filters in \(o.queryFile.lastPathComponent)")

        perform("Annotating") {
            let stop = RandomSelection.CancelFlag()
            let finished = RandomSelection.CancelFlag()
            let report = Throttle { f in
                Task { @MainActor in
                    guard !finished.isSet else { return }
                    self.status = "Annotating… \(Int(f * 100))%"
                }
            }
            let outcome: MultiSubstructure.Outcome
            do {
                outcome = try await withTaskCancellationHandler {
                    try await MultiSubstructure.annotate(o, isCancelled: { stop.isSet },
                                                         progress: { report.report($0) })
                } onCancel: { stop.set() }
            } catch {
                finished.set()
                throw error
            }
            finished.set()
            try Task.checkCancellation()
            self.appendLog("\(outcome.patterns) filters in \(outcome.screens) screen\(outcome.screens == 1 ? "" : "s") "
                           + "× \(outcome.databaseRecords) records: \(outcome.hits.count) matched, "
                           + String(format: "screened in %.1f s, identified in %.1f s, written in %.1f s",
                                    outcome.screenSeconds, outcome.identifySeconds, outcome.writeSeconds))
            if let warning = outcome.rejectedWarning { self.appendLog("Warning: " + warning) }
            self.appendLog("Saved \(outcome.written) records to \(o.output?.path ?? "")")
            self.textOutput = self.annotationSummary(outcome, options: o)
            self.status = "\(outcome.hits.count.formatted()) of \(outcome.written.formatted()) records matched a filter"
        }
    }

    private func annotationSummary(_ outcome: MultiSubstructure.Outcome, options o: MultiSubstructure.Options) -> String {
        var lines = ["Filters:             \(outcome.patterns.formatted()) in \(outcome.screens) screen\(outcome.screens == 1 ? "" : "s")",
                     "Records written:     \(outcome.written.formatted())",
                     "Matched a filter:    \(outcome.hits.count.formatted())",
                     "Field:               \(o.field)",
                     String(format: "Searched in:         %.1f s (written in %.1f s)",
                            outcome.searchSeconds, outcome.writeSeconds)]
        if let warning = outcome.rejectedWarning { lines.append("Warning:             " + warning) }
        let top = outcome.counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(15)
        if !top.isEmpty {
            lines.append("")
            lines.append("Most common filters:")
            for (description, count) in top { lines.append("  \(count.formatted())\t\(description)") }
            if outcome.counts.count > top.count {
                lines.append("  … and \(outcome.counts.count - top.count) more")
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Validate and standardise

    func validateAndStandardise() {
        let s = settings
        let options: Standardiser.Options
        do {
            guard !s.inputPath.isEmpty else { throw ToolSettings.BuildError.missing("an input file") }
            guard !s.outputPath.isEmpty else { throw ToolSettings.BuildError.missing("an output file") }
            let input = URL(fileURLWithPath: s.inputPath)
            let output = URL(fileURLWithPath: s.outputPath)
            let rejects = Standardiser.rejectsURL(for: output)
            guard input.standardizedFileURL != output.standardizedFileURL, input.standardizedFileURL != rejects.standardizedFileURL else {
                throw ToolSettings.BuildError.missing("an output file different from the input")
            }
            options = Standardiser.Options(
                input: input, output: output, rejects: rejects, sdf: try RandomSelection.isSDF(input),
                standardise: s.stdStandardise, parent: s.stdParent, inchiChecks: s.stdInChI, addFields: s.stdFields,
                rejectPenalty: s.stdRejectPenalty,
                saltList: try SaltStripper.userListURL(.salts), solventList: try SaltStripper.userListURL(.solvents),
                existingFields: sampleFields, obabel: OpenBabel.obabelURL)
        } catch {
            note(error.localizedDescription); return
        }
        guard Alerts.requireObabel() else { return }
        refreshListCounts()

        clearResults()
        let est = Standardiser.estimate(fileSize: RandomSelection.fileSize(options.input), inchi: options.inchiChecks)
        let steps = ["validate", options.standardise ? "standardise" : nil, options.parent ? "parent" : nil].compactMap { $0 }
        appendLog("Validate and standardise \(options.input.lastPathComponent) (\(steps.joined(separator: ", "))). Estimated ≈ \(Self.duration(est)).")
        sampleProgress = RandomSelection.Progress(phase: .indexing, fraction: 0, secondsLeft: est)
        sampleSecondsLeft = est
        sampleEstimateTime = Date()

        perform("Standardising") {
            do {
                let outcome = try await Standardiser.run(options) { p in
                    Task { @MainActor in self.showProgress(p) }
                }
                self.sampleProgress = nil
                self.standardiseRows = outcome.rows
                #if DEBUG
                FileHandle.standardError.write(Data("DONE \(Date().timeIntervalSince1970)\n".utf8))
                #endif
                self.textOutput = self.standardiseSummary(outcome.summary, options: options)
                let s = outcome.summary
                self.status = "\(s.accepted.formatted()) written, \(s.rejected.formatted()) rejected"
            } catch is CancellationError {
                let checked = self.sampleProgress?.examined ?? 0
                self.sampleProgress = nil
                self.textOutput = checked > 0 ? "Cancelled after \(checked.formatted()) records. No file was written."
                                              : "Cancelled while indexing the file. No file was written."
                throw CancellationError()
            }
        }
    }

    private func standardiseSummary(_ s: Standardiser.Summary, options o: Standardiser.Options) -> String {
        func secs(_ t: Double) -> String { String(format: "%.1f s", t) }
        func records(_ n: Int) -> String { "\(n.formatted()) record\(n == 1 ? "" : "s")" }
        func top(_ d: [String: Int], _ k: Int) -> String {
            d.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(k)
                .map { "\($0.key) \($0.value.formatted())" }.joined(separator: ", ")
        }
        var lines = [
            "\(s.accepted.formatted()) records written to \(o.output.path)",
            s.rejected > 0 ? "\(records(s.rejected)) with a penalty of \(o.rejectPenalty) or more written to \(o.rejects.path)"
                           : "No records rejected (penalty \(o.rejectPenalty) or more)",
            "Records in file:     \(s.records.formatted())  (indexed in \(secs(s.indexSeconds)))",
        ]
        if o.standardise { lines.append("Standardised:        \(records(s.standardised)) changed") }
        if o.parent { lines.append("Parent:              \(records(s.parentChanged)) changed") }
        lines.append("Unchanged:           \(records(s.unchanged))")
        if s.excluded > 0 { lines.append("Excluded:            \(records(s.excluded)) with metals or more than 7 boron atoms (checked, not standardised)") }
        if s.kekulised > 0 { lines.append("Kekulised:           \(records(s.kekulised)) with aromatic bonds (by Open Babel)") }
        let problems = s.issues.filter { !$0.key.hasPrefix("0 ") }, info = s.issues.filter { $0.key.hasPrefix("0 ") }
        if !problems.isEmpty { lines.append("Issues (penalty):    " + top(problems, 8)) }
        if !info.isEmpty { lines.append("Information:         " + top(info, 8)) }
        if !s.rules.isEmpty { lines.append("Changes:             " + top(s.rules, 12)) }
        if !s.removed.isEmpty { lines.append("Most removed:        " + top(s.removed, 8)) }
        if !s.unreadableEntries.isEmpty {
            lines.append("List entries Open Babel could not read (ignored): " + s.unreadableEntries.joined(separator: "; "))
        }
        lines.append("Processed in \(secs(s.processSeconds))." + (o.addFields ? " Every record has <chembl_issues>, <max_penalty> and <std_changes> fields." : ""))
        if s.records > Standardiser.rowLimit && s.records - s.unchanged > Standardiser.rowLimit {
            lines.append("The table shows the first \(Standardiser.rowLimit.formatted()) records with issues or changes.")
        }
        return lines.joined(separator: "\n")
    }

    private func stripSummary(_ s: SaltStripper.Summary, options o: SaltStripper.Options) -> String {
        func secs(_ t: Double) -> String { String(format: "%.1f s", t) }
        func records(_ n: Int) -> String { "\(n.formatted()) record\(n == 1 ? "" : "s")" }
        var lines = [
            "\(s.written.formatted()) records written to \(o.output.path)",
            "Records in file:     \(s.records.formatted())  (indexed in \(secs(s.indexSeconds)))",
        ]
        var lists: [String] = []
        if o.stripSalts { lists.append("\(s.saltEntries) salts") }
        if o.stripSolvents { lists.append("\(s.solventEntries) solvents") }
        if !lists.isEmpty { lines.append("Lists:               \(lists.joined(separator: ", ")) (from \((SaltStripper.userListFolder.path as NSString).abbreviatingWithTildeInPath))") }
        if o.stripSalts || o.stripSolvents {
            lines.append("Fragments removed:   \(records(s.stripped))  (salts \(s.saltRecords.formatted()), solvents \(s.solventRecords.formatted()))")
        }
        if o.neutralise { lines.append("Neutralised:         \(records(s.neutralised))") }
        lines.append("Unchanged:           \(records(s.unchanged))")
        if s.allSaltsKept + s.allSolventsKept > 0 {
            lines.append("Kept as they were:   \(records(s.allSaltsKept + s.allSolventsKept)) made only of listed salts or solvents")
        }
        if s.neutraliseKept > 0 {
            lines.append("Not neutralised:     \(records(s.neutraliseKept)) (it would have left a net charge, e.g. betaines with a quaternary N)")
        }
        if s.notProcessed > 0 { lines.append("Not processed:       \(records(s.notProcessed)) (V3000 or unreadable connection table), written as read") }
        if s.propertiesDropped > 0 {
            lines.append("Property lines:      \(s.propertiesDropped.formatted()) stripped records lost S-group or other atom-referencing lines")
        }
        if !s.removed.isEmpty {
            let top = s.removed.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(8)
            lines.append("Most removed:        " + top.map { "\($0.key) \($0.value.formatted())" }.joined(separator: ", "))
        }
        if !s.unreadableEntries.isEmpty {
            lines.append("List entries Open Babel could not read (ignored): " + s.unreadableEntries.joined(separator: "; "))
        }
        lines.append("Processed in \(secs(s.processSeconds)) (\(s.fragmentsChecked.formatted()) fragments checked by Open Babel)."
                     + (o.addFields ? " Every record has <removed> and <parent_status> fields." : ""))
        if s.written - s.unchanged > SaltStripper.rowLimit { lines.append("The table shows the first \(SaltStripper.rowLimit.formatted()) changed records.") }
        return lines.joined(separator: "\n")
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
        if let warning = s.noKeyWarning { lines.insert("⚠ \(warning). Records without an InChIKey (unreadable or empty) are marked “no key”.", at: 0) }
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
        guard !path.isEmpty else { note("Choose an input file."); return }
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
        guard !path.isEmpty, let n = Int(settings.headLines), n > 0 else { note("Choose a file and number of lines."); return }
        perform("Reading") {
            self.textOutput = try await Task.detached { try FileUtilities.head(URL(fileURLWithPath: path), lines: n) }.value
            self.status = "First \(n) lines"
        }
    }

    func listTags() {
        let path = settings.inputPath
        guard !path.isEmpty else { note("Choose an input file."); return }
        perform("Reading SD fields") {
            let tags = try await Task.detached { try FileScanner.sdTags(URL(fileURLWithPath: path)) }.value
            self.textOutput = tags.isEmpty ? "No SD fields found." : tags.joined(separator: "\n")
            self.status = "\(tags.count) fields"
        }
    }

    /// Reads the file's SD fields and opens the rename dialog.
    func startRename() {
        let path = settings.inputPath
        guard !path.isEmpty else { note("Choose an input file."); return }
        let url = URL(fileURLWithPath: path)
        guard (try? RandomSelection.isSDF(url)) == true else { note("Choose an SD file."); return }
        guard !isRunning else { return }
        isRenaming = true
        perform("Reading SD fields") {
            defer { self.isRenaming = false }
            let fields = try await SDFieldRename.fields(of: url)
            guard !fields.isEmpty else { self.textOutput = ""; self.status = "No SD fields found."; return }
            self.renameInput = url
            self.renameFields = fields
            self.showRename = true
        }
    }

    /// Saves `<input>_updated` with the fields renamed.
    func rename(_ names: [String: String]) {
        let input = renameInput, output = SDFieldRename.outputURL(for: renameInput)
        if FileManager.default.fileExists(atPath: output.path),
           !Alerts.confirm("Replace \(output.lastPathComponent)?",
                           info: "A file with this name is already in the folder.", button: "Replace") { return }
        showRename = false
        let order = renameFields.map(\.name).filter { names[$0] != nil }
        isRenaming = true
        perform("Renaming SD fields") {
            defer { self.isRenaming = false }
            let r = try await SDFieldRename.run(input, output: output, names: names)
            self.textOutput = "Saved \(output.path)\n\(r.records.formatted()) records, \(r.headers.formatted()) field names changed\n\n"
                + order.map { "\($0) → \(names[$0] ?? $0)" }.joined(separator: "\n")
            self.appendLog("Renamed \(order.count) SD field\(order.count == 1 ? "" : "s"): \(output.path)")
            self.status = "Saved \(output.lastPathComponent)"
        }
    }

    func splitFile() {
        let path = settings.inputPath
        guard !path.isEmpty, let n = Int(settings.splitSize), n > 0 else { note("Choose a file and pieces size."); return }
        let folder = settings.outputPath.isEmpty ? nil : URL(fileURLWithPath: settings.outputPath, isDirectory: true)
        perform("Splitting") {
            let plan = try await Task.detached {
                try FileUtilities.splitPlan(URL(fileURLWithPath: path), recordsPerFile: n, outputFolder: folder)
            }.value
            let existing = plan.existing.map(\.lastPathComponent)
            if !existing.isEmpty {
                let names = existing.count > 5 ? existing.prefix(3) + ["…", existing.last!] : existing[...]
                guard Alerts.confirm(existing.count == 1 ? "Replace \(existing[0])?" : "Replace \(existing.count.formatted()) files?",
                                     info: "Splitting makes \(plan.pieces.count.formatted()) file\(plan.pieces.count == 1 ? "" : "s"). "
                                         + "Already in the folder: \(names.joined(separator: ", ")).",
                                     button: "Replace") else { throw CancellationError() }
            }
            let files = try await Task.detached { try FileUtilities.split(plan, replacing: !existing.isEmpty) }.value
            self.textOutput = files.isEmpty ? "The file contains no records." : "Wrote \(files.count) files:\n" + files.map(\.path).joined(separator: "\n")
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
        .onChange(of: model.settings.sampleSize) { _ in model.sampleSizeChanged() }
        .onChange(of: model.settings.deleteDuplicates) { _ in model.sampleSizeChanged() }
        .sheet(isPresented: $model.showRename) {
            SDFieldRenameView(input: model.renameInput, fields: model.renameFields,
                              save: { model.rename($0) }, cancel: { model.showRename = false })
        }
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
            // IBABEL_STRIP="salts|solvents|neutralise|fields" lists the options to switch on.
            if kind == .stripSalts, let st = ProcessInfo.processInfo.environment["IBABEL_STRIP"] {
                let on = Set(st.components(separatedBy: "|"))
                model.settings.stripSalts = on.contains("salts")
                model.settings.stripSolvents = on.contains("solvents")
                model.settings.neutralise = on.contains("neutralise")
                model.settings.addParentFields = on.contains("fields")
            }
            // IBABEL_STD="standardise|parent|inchi|fields|<reject penalty>" sets validate-and-standardise.
            if kind == .standardise, let st = ProcessInfo.processInfo.environment["IBABEL_STD"] {
                let on = Set(st.components(separatedBy: "|"))
                model.settings.stdStandardise = on.contains("standardise")
                model.settings.stdParent = on.contains("parent")
                model.settings.stdInChI = on.contains("inchi")
                model.settings.stdFields = on.contains("fields")
                if let p = on.compactMap({ Int($0) }).first { model.settings.stdRejectPenalty = p }
            }
            // IBABEL_FILTERS="<SMARTS file>" sets the filter list for Add filter annotation.
            if kind == .annotate, let f = ProcessInfo.processInfo.environment["IBABEL_FILTERS"] {
                model.settings.annotateQuery = f
            }
            if [.randomSelection, .duplicates, .stripSalts, .standardise].contains(kind) { try? await Task.sleep(nanoseconds: 500_000_000) }   // field detection
            // IBABEL_RENAME="Name=Drug name|logP=cLogP" opens the SD field rename dialog with those names
            // filled in; with IBABEL_RENAME_SAVE=1 it saves them without the dialog.
            if kind == .fileUtilities {
                if ProcessInfo.processInfo.environment["IBABEL_RENAME"] != nil { model.startRename() }
                if ProcessInfo.processInfo.environment["IBABEL_RENAME_SAVE"] == "1" {
                    while model.isRunning { try? await Task.sleep(nanoseconds: 50_000_000) }
                    let pairs = (ProcessInfo.processInfo.environment["IBABEL_RENAME"] ?? "").components(separatedBy: "|")
                        .map { $0.components(separatedBy: "=") }.filter { $0.count == 2 }
                    model.rename(Dictionary(uniqueKeysWithValues: pairs.map { ($0[0], $0[1]) }))
                }
                return
            }
            model.run()
            if kind == .annotate {
                while model.isRunning { try? await Task.sleep(nanoseconds: 300_000_000) }
                NSLog("[AnnotateTest] status=%@ | %@", model.status,
                      model.log.split(separator: "\n").suffix(3).joined(separator: " | "))
            }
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
        Section("Utilities") { row(.fileUtilities); row(.randomSelection); row(.duplicates); row(.stripSalts); row(.standardise); row(.annotate) }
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
            // Summaries may hold markdown links (opened in the browser).
            Text((try? AttributedString(markdown: kind.summary)) ?? AttributedString(kind.summary)).foregroundStyle(.secondary)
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
            let tracked = kind == .randomSelection || kind == .duplicates || kind == .stripSalts || kind == .standardise
            if tracked, model.isRunning, model.owns(kind), let p = model.sampleProgress {
                SelectionProgressRow(progress: p, secondsLeft: model.sampleSecondsLeft, estimatedAt: model.sampleEstimateTime,
                                     total: Int(model.settings.sampleSize) ?? 0, duplicates: kind == .duplicates,
                                     strip: kind == .stripSalts || kind == .standardise) {
                    model.cancel()
                }
            }
            if kind != .fileUtilities {
                RunBar(model: model, title: runTitle,
                       showsCancel: !tracked || model.sampleProgress == nil || !model.owns(kind), status: model.status(for: kind)) { model.run() }
            } else {
                HStack { Spacer(); if model.isRunning { ProgressView().controlSize(.small) }; Text(model.status(for: kind)).foregroundStyle(.secondary)
                    if model.isRunning && model.isRenaming { Button("Cancel") { model.cancel() } } }
            }
            results
            LogView(text: model.log).frame(minHeight: 30, idealHeight: 80, maxHeight: 120)
        }
        .padding()
        .pinnedToTop()
    }

    private var runTitle: String {
        switch kind {
        case .randomSelection: return "Select"
        case .duplicates: return "Check"
        case .stripSalts: return "Strip"
        case .standardise: return "Check"
        case .annotate: return "Annotate"
        default: return "Run"
        }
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

        case .stripSalts:
            stripForm

        case .standardise:
            standardiseForm

        case .annotate:
            annotateForm

        case .fileUtilities:
            VStack(alignment: .leading, spacing: 8) {
              HStack {
                Button("Count lines and records") { model.countFile() }
                Button("List SD fields") { model.listTags() }
                Button("SD field rename") { model.startRename() }
                    .help("Rename the data fields and save the result as a new file ending in _updated")
              }
              HStack {
                LabeledField("First", text: s.headLines)
                Button("Show lines") { model.showHead() }
                Divider().frame(height: 18)
                LabeledField("Molecules per file", text: s.splitSize, width: 70)
                Button("Split file") { model.splitFile() }
              }
            }
            .disabled(model.isRunning)
            Text("Counting and splitting read the file directly, so they are fast even for multi-gigabyte files. SD files split after each $$$$; other files split by line. Leave “Split into” empty to write the pieces next to the input.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var annotateForm: some View {
        let s = $model.settings
        VStack(alignment: .leading, spacing: 8) {
            FileField(label: "Filters", path: s.annotateQuery)
            HStack {
                Text("Field").frame(width: 90, alignment: .trailing)
                TextField("", text: s.annotateField, prompt: Text(MultiSubstructure.filterField))
                    .textFieldStyle(.roundedBorder).frame(width: 200)
                Text("Each line of the filter file holds a SMARTS pattern and, after a tab or comma, its description.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
        }
        .disabled(model.isRunning)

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

    @ViewBuilder private var stripForm: some View {
        let s = $model.settings
        let salts = model.listCounts[.salts].map { " (\($0) entries)" } ?? ""
        let solvents = model.listCounts[.solvents].map { " (\($0) entries)" } ?? ""
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Remove").frame(width: 90, alignment: .trailing)
                Toggle("Salts" + salts, isOn: s.stripSalts)
                Button("Edit…") { model.editList(.salts) }.controlSize(.small)
                Toggle("Solvents" + solvents, isOn: s.stripSolvents).padding(.leading, 12)
                Button("Edit…") { model.editList(.solvents) }.controlSize(.small)
            }
            HStack {
                Text("").frame(width: 90)
                Toggle("Neutralise the parent (add or remove hydrogens)", isOn: s.neutralise)
            }
            HStack {
                Text("Output").frame(width: 90, alignment: .trailing)
                Picker("", selection: s.addParentFields) {
                    Text("Add fields describing changes").tag(true)
                    Text("Structure only").tag(false)
                }
                .labelsHidden().frame(width: 330, alignment: .leading)
                .help("Adds <removed> (the names of the removed fragments) and <parent_status> to each record; SMILES: appended to the title.")
            }
            HStack {
                Text("Lists").frame(width: 90, alignment: .trailing)
                Button("Show in Finder") { model.showListsInFinder() }.controlSize(.small)
                Button("Restore Defaults") { model.restoreDefaultLists() }.controlSize(.small)
            }
        }
        .onAppear { model.refreshListCounts() }
        Text("Only fragments that are exactly a listed structure are removed (charge, protonation and stereo ignored), and only if something else is left. The lists are the ChEMBL Structure Pipeline's, as files you can edit (name, tab, SMILES).")
            .font(.caption).foregroundStyle(.secondary)
    }

    @ViewBuilder private var standardiseForm: some View {
        let s = $model.settings
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Validate").frame(width: 90, alignment: .trailing)
                Toggle("InChI checks (valence, stereo; slower)", isOn: s.stdInChI)
                Stepper("Reject at penalty \(model.settings.stdRejectPenalty) or more", value: s.stdRejectPenalty, in: 2 ... 8)
                    .padding(.leading, 12)
                    .help("ChEMBL penalties: 0 information, 2 minor, 5 serious, 6 very serious (3D, polymer, bad valence…), 7 illegal input. 8 rejects nothing.")
            }
            HStack {
                Text("Standardise").frame(width: 90, alignment: .trailing)
                Toggle("Standardise (ChEMBL rules)", isOn: s.stdStandardise)
                Toggle("Get parent (remove isotopes, solvents, salts)", isOn: s.stdParent).padding(.leading, 12)
                Button("Edit Salts…") { model.editList(.salts) }.controlSize(.small)
                Button("Edit Solvents…") { model.editList(.solvents) }.controlSize(.small)
            }
            HStack {
                Text("Output").frame(width: 90, alignment: .trailing)
                Picker("", selection: s.stdFields) {
                    Text("Add fields describing issues and changes").tag(true)
                    Text("Structure only").tag(false)
                }
                .labelsHidden().frame(width: 330, alignment: .leading)
                .help("Adds <chembl_issues>, <max_penalty> and <std_changes> to each record; SMILES: appended to the title.")
                if !model.settings.outputPath.isEmpty {
                    Text("Rejects: " + Standardiser.rejectsURL(for: URL(fileURLWithPath: model.settings.outputPath)).lastPathComponent)
                        .foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .onAppear { model.refreshListCounts() }
        Text("ChEMBL checker penalties plus [MolVS](https://github.com/mcs07/MolVS) messages; ChEMBL normalisation and uncharging rules. Tautomers are left as drawn; records with metals are checked, not standardised.")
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

    private var output: String { model.owns(kind) ? model.textOutput : "" }

    @ViewBuilder private var results: some View {
        if kind == .duplicates && (!model.duplicateRows.isEmpty || !output.isEmpty) {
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
                    .frame(minHeight: 80)
                }
                LogView(text: output).frame(minHeight: 50, maxHeight: 135)
            }
        } else if kind == .stripSalts && (!model.stripRows.isEmpty || !output.isEmpty) {
            VStack(spacing: 6) {
                if !model.stripRows.isEmpty {
                    Table(model.stripRows) {
                        TableColumn("Record") { Text("\($0.index + 1)").monospacedDigit() }.width(70)
                        TableColumn("Title") { Text($0.title).textSelection(.enabled) }.width(min: 120, ideal: 200)
                        TableColumn("Removed") { Text($0.removed).textSelection(.enabled) }.width(min: 160, ideal: 280)
                        TableColumn("Status") { Text($0.status) }.width(min: 120, ideal: 200)
                    }
                    .frame(minHeight: 80)
                }
                LogView(text: output).frame(minHeight: 50, maxHeight: 140)
            }
        } else if kind == .standardise && (!model.standardiseRows.isEmpty || !output.isEmpty) {
            VStack(spacing: 6) {
                if !model.standardiseRows.isEmpty {
                    Table(model.standardiseRows) {
                        TableColumn("Record") { Text("\($0.index + 1)").monospacedDigit() }.width(60)
                        TableColumn("Title") { Text($0.title).textSelection(.enabled) }.width(min: 100, ideal: 150)
                        TableColumn("Penalty") {
                            Text($0.rejected ? "\($0.penalty) rejected" : "\($0.penalty)").monospacedDigit()
                                .foregroundStyle($0.rejected ? Color.red : ($0.penalty >= 5 ? Color.orange : Color.primary))
                        }.width(80)
                        TableColumn("Issues") { Text($0.issues).textSelection(.enabled).help($0.issues) }.width(min: 160, ideal: 300)
                        TableColumn("Changes") { Text($0.changes).textSelection(.enabled).help($0.changes) }.width(min: 160, ideal: 300)
                    }
                    .frame(minHeight: 80)
                }
                LogView(text: output).frame(minHeight: 50, maxHeight: 140)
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
                .frame(minHeight: 80)
                LogView(text: output).frame(minHeight: 50, maxHeight: 120)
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
                LogView(text: output).frame(minWidth: 200)
                HTMLView(html: (model.owns(kind) ? model.previewHTML : ToolsViewModel.noPreview)).frame(minWidth: 260, minHeight: 80)
            }
        } else {
            LogView(text: output)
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
    var strip = false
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
        case .selecting where strip:
            return "\(progress.examined.formatted()) of \(progress.total.formatted()) records, \(progress.accepted.formatted()) changed"
        case .writing where strip: return "Writing…"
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
