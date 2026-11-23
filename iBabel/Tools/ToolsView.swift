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

    func load() async {
        let ffs = await OpenBabel.plugins("forcefields").map(\.id)
        if !ffs.isEmpty { forcefields = ffs }
    }

    func inputChosen(_ url: URL) {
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
    }

    func run() {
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
        .onChange(of: model.selected) { _ in model.clearResults(); model.settings.outputPath = "" }
        .task { await model.load() }
        #if DEBUG
        .task {
            // IBABEL_TOOLS="<tool name>|<input>" selects a tool and runs it (screenshots).
            let parts = (ProcessInfo.processInfo.environment["IBABEL_TOOLS"] ?? "").components(separatedBy: "|")
            guard parts.count == 2, let kind = ToolKind.allCases.first(where: { $0.rawValue.hasPrefix(parts[0]) }) else { return }
            model.selected = kind
            try? await Task.sleep(nanoseconds: 400_000_000)
            model.settings.inputPath = parts[1]
            model.settings.forcefield = "MMFF94"
            model.inputChosen(URL(fileURLWithPath: parts[1]))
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
        Section("Utilities") { row(.fileUtilities) }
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
            if kind != .fileUtilities {
                RunBar(model: model, title: "Run") { model.run() }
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
        if kind == .properties && !model.propertyRows.isEmpty {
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
