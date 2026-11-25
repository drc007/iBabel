//
//  ConvertView.swift
//  iBabel
//
//  The Convert tab: a GUI for obabel conversions.
//

import SwiftUI

@MainActor
final class ConvertViewModel: TaskViewModel {
    @Published var options = ConvertOptions()
    @Published var commandText = ""
    @Published var inputFormatOptions: [FormatOption] = []
    @Published var outputFormatOptions: [FormatOption] = []
    @Published var selectedInputOption: FormatOption?
    @Published var inputOptionValue = ""
    @Published var selectedOutputOption: FormatOption?
    @Published var outputOptionValue = ""
    @Published var chargeMethods: [String] = []
    @Published var descriptors: [(id: String, description: String)] = []
    @Published var readable: Set<String> = []
    @Published var writable: Set<String> = []

    func load() async {
        readable = await OpenBabel.formatCodes(write: false)
        writable = await OpenBabel.formatCodes(write: true)
        chargeMethods = await OpenBabel.plugins("charges").map(\.id)
        descriptors = await OpenBabel.plugins("descriptors")
    }

    func inputFormatChanged() async {
        selectedInputOption = nil
        inputFormatOptions = await formatOptions(code: effectiveCode(options.inputFormat, path: options.inputPath),
                                                 kind: .read)
    }

    func outputFormatChanged() async {
        selectedOutputOption = nil
        outputFormatOptions = await formatOptions(code: effectiveCode(options.outputFormat, path: options.outputPath),
                                                  kind: .write)
    }

    private func effectiveCode(_ code: String, path: String) -> String {
        code.isEmpty ? URL(fileURLWithPath: path).pathExtension.lowercased() : code
    }

    private func formatOptions(code: String, kind: FormatOption.Kind) async -> [FormatOption] {
        guard !code.isEmpty else { return [] }
        return await FormatCatalog.options(for: code, kind: kind)
    }

    /// Copies the format option pickers into the options struct.
    private func syncFormatOptions() {
        options.inputOption = selectedInputOption?.argument(value: inputOptionValue) ?? ""
        options.outputOption = selectedOutputOption?.argument(value: outputOptionValue) ?? ""
    }

    func inputChosen(_ url: URL) {
        if options.outputPath.isEmpty {
            options.outputPath = url.deletingLastPathComponent().path + "/"
        }
        Task { await inputFormatChanged() }
    }

    func showCommand() {
        syncFormatOptions()
        do {
            commandText = OpenBabel.commandLine(try options.arguments())
        } catch {
            commandText = ""
            status = error.localizedDescription
        }
    }

    func convert() {
        guard Alerts.requireObabel() else { return }
        syncFormatOptions()
        let args: [String]
        do { args = try options.arguments() } catch { status = error.localizedDescription; return }
        commandText = OpenBabel.commandLine(args)
        perform("Converting") {
            let result = try await self.runLogged(args)
            let n = OpenBabel.convertedCount(in: result.errorOutput)
            self.status = n.map { "\($0) molecule\($0 == 1 ? "" : "s") converted" } ?? "Done"
        }
    }

    /// Runs the command typed (or edited) in the command field.
    func runCommandText() {
        guard Alerts.requireObabel() else { return }
        let parts = CommandLineParser.split(commandText)
        guard parts.count > 1 else { return }
        let args = Array(parts.dropFirst())
        perform("Running") {
            try await self.runLogged(args)
            self.status = "Done"
        }
    }

    /// Counts records: native scan for SD and line-based files, obabel for everything else.
    func countMolecules() {
        let path = options.inputPath
        guard !path.isEmpty else { status = "Choose an input file first."; return }
        let url = URL(fileURLWithPath: path)
        let code = effectiveCode(options.inputFormat, path: path)
        perform("Counting") {
            if ["sdf", "sd", "mol", "mdl"].contains(code) {
                let c = try await Task.detached { try FileScanner.count(url) }.value
                self.status = "\(c.records.formatted()) records"
                self.appendLog("\(url.lastPathComponent): \(c.records.formatted()) records, \(c.lines.formatted()) lines")
            } else if ["smi", "smiles", "can", "inchi", "txt"].contains(code) {
                let c = try await Task.detached { try FileScanner.count(url) }.value
                self.status = "\(c.lines.formatted()) lines"
                self.appendLog("\(url.lastPathComponent): \(c.lines.formatted()) lines (one molecule per line)")
            } else {
                var args: [String] = []
                if !self.options.inputFormat.isEmpty { args.append("-i" + self.options.inputFormat) }
                args += [path, "-onul"]
                let r = try await self.runLogged(args)
                let n = OpenBabel.convertedCount(in: r.errorOutput) ?? 0
                self.status = "\(n.formatted()) molecules"
            }
        }
    }

    func listFields() {
        let path = options.inputPath
        guard !path.isEmpty else { status = "Choose an input file first."; return }
        let url = URL(fileURLWithPath: path)
        perform("Reading fields") {
            let tags = try await Task.detached { try FileScanner.sdTags(url) }.value
            self.appendLog("SD fields in \(url.lastPathComponent):\n" + (tags.isEmpty ? "(none)" : tags.joined(separator: "\n")))
            self.status = "\(tags.count) fields"
        }
    }
}

/// Splits a command line typed by the user (handles quotes and backslashes).
enum CommandLineParser {
    static func split(_ text: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var quote: Character?
        var escaped = false
        var hasToken = false
        for ch in text {
            if escaped { current.append(ch); escaped = false; continue }
            if ch == "\\" && quote != "'" { escaped = true; hasToken = true; continue }
            if let q = quote {
                if ch == q { quote = nil } else { current.append(ch) }
                continue
            }
            if ch == "'" || ch == "\"" { quote = ch; hasToken = true; continue }
            if ch.isWhitespace {
                if hasToken { parts.append(current); current = ""; hasToken = false }
                continue
            }
            current.append(ch); hasToken = true
        }
        if hasToken { parts.append(current) }
        return parts
    }
}

struct ConvertView: View {
    @StateObject private var model = ConvertViewModel()
    @State private var pane = 0
    @State private var showFilterHelp = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            filesSection
            Picker("", selection: $pane) {
                Text("General").tag(0)
                Text("Titles & properties").tag(1)
                Text("Structure processing").tag(2)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 520)

            Group {
                switch pane {
                case 1: titlesPane
                case 2: structurePane
                default: generalPane
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)

            HStack {
                Text("Command").frame(width: 90, alignment: .trailing)
                TextField("obabel command", text: $model.commandText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                Button("Run this command") { model.runCommandText() }
                    .disabled(model.commandText.isEmpty || model.isRunning)
            }
            RunBar(model: model, title: "Convert", showCommand: model.showCommand) { model.convert() }
            LogView(text: model.log).frame(minHeight: 80)
        }
        .padding()
        .task { await model.load() }
        #if DEBUG
        .task {
            // IBABEL_CONVERT="<input>|<output format>|<pane>" fills the form and converts (screenshots).
            let parts = (ProcessInfo.processInfo.environment["IBABEL_CONVERT"] ?? "").components(separatedBy: "|")
            guard parts.count >= 2 else { return }
            model.options.inputPath = parts[0]
            model.options.outputPath = URL(fileURLWithPath: parts[0]).deletingPathExtension().path + "_clean.smi"
            model.options.outputFormat = parts[1]
            model.options.removeSalts = true
            model.options.gen2D = true
            model.options.hydrogens = .deletePolar
            model.options.addDescriptors = "MW logP TPSA"
            model.options.addOutIndex = true
            model.options.neutralize = true
            if parts.count > 2, let p = Int(parts[2]) { pane = p }
            try? await Task.sleep(nanoseconds: 500_000_000)
            await model.inputFormatChanged()
            await model.outputFormatChanged()
            model.convert()
        }
        #endif
    }

    // MARK: Files

    private var filesSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            FileField(label: "Input", path: $model.options.inputPath, onChoose: model.inputChosen)
            HStack {
                Text("").frame(width: 90)
                FormatPicker(label: "Format", code: $model.options.inputFormat, input: true, available: model.readable)
                    .frame(maxWidth: 380)
                    .onChange(of: model.options.inputFormat) { _ in Task { await model.inputFormatChanged() } }
                optionPicker(model.inputFormatOptions, selection: $model.selectedInputOption, value: $model.inputOptionValue)
                Button("Count") { model.countMolecules() }
                Button("List fields") { model.listFields() }
            }
            FileField(label: "Output", path: $model.options.outputPath, save: true)
            HStack {
                Text("").frame(width: 90)
                FormatPicker(label: "Format", code: $model.options.outputFormat, input: false, available: model.writable)
                    .frame(maxWidth: 380)
                    .onChange(of: model.options.outputFormat) { _ in Task { await model.outputFormatChanged() } }
                optionPicker(model.outputFormatOptions, selection: $model.selectedOutputOption, value: $model.outputOptionValue)
            }
        }
    }

    @ViewBuilder
    private func optionPicker(_ list: [FormatOption], selection: Binding<FormatOption?>, value: Binding<String>) -> some View {
        Picker("Option", selection: selection) {
            Text(list.isEmpty ? "No options" : "None").tag(FormatOption?.none)
            ForEach(list, id: \.self) { opt in Text(opt.title).tag(FormatOption?.some(opt)) }
        }
        .disabled(list.isEmpty)
        .frame(maxWidth: 360)
        if selection.wrappedValue?.takesValue == true {
            TextField("value", text: value).textFieldStyle(.roundedBorder).frame(width: 90)
        }
    }

    // MARK: Panes

    private var generalPane: some View {
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 6) {
                GroupHeader(title: "Hydrogens")
                Picker("", selection: $model.options.hydrogens) {
                    ForEach(ConvertOptions.Hydrogens.allCases) { Text($0.rawValue).tag($0) }
                }.labelsHidden().frame(width: 280)
                if model.options.hydrogens == .addForPH {
                    HStack { Text("pH"); TextField("7.4", text: $model.options.pH).frame(width: 60) }
                }
                GroupHeader(title: "Coordinates")
                Toggle("Generate 2D coordinates (--gen2d)", isOn: $model.options.gen2D)
                HStack {
                    Toggle("Generate 3D coordinates (--gen3d)", isOn: $model.options.gen3D)
                    Picker("", selection: $model.options.gen3DSpeed) {
                        ForEach(ConvertOptions.gen3DSpeeds, id: \.self) { Text($0).tag($0) }
                    }.labelsHidden().frame(width: 90).disabled(!model.options.gen3D)
                }
                Toggle("Centre coordinates at origin (-c)", isOn: $model.options.centre)
            }
            VStack(alignment: .leading, spacing: 6) {
                GroupHeader(title: "Output")
                Toggle("Remove salts, keep largest fragment (-r)", isOn: $model.options.removeSalts)
                Toggle("Convert dative bonds (-b)", isOn: $model.options.dativeBonds)
                Toggle("Unique molecules only (--unique)", isOn: $model.options.unique)
                Toggle("Canonical atom order (--canonical)", isOn: $model.options.canonical)
                Toggle("Join into a single molecule (-j)", isOn: $model.options.join)
                Toggle("Split into individual files (-m)", isOn: $model.options.split)
                Toggle("Compress output with gzip (-z)", isOn: $model.options.gzip)
                Toggle("Continue after errors (-e)", isOn: $model.options.continueOnError)
            }
            VStack(alignment: .leading, spacing: 6) {
                GroupHeader(title: "Selection")
                HStack {
                    Toggle("Records", isOn: $model.options.useRange)
                    TextField("from", text: $model.options.rangeFrom).frame(width: 70)
                    Text("to")
                    TextField("to", text: $model.options.rangeTo).frame(width: 70)
                }
                Picker("SMARTS", selection: $model.options.smartsMode) {
                    ForEach(ConvertOptions.SmartsMode.allCases) { Text($0.rawValue).tag($0) }
                }.frame(width: 300)
                TextField("SMARTS pattern", text: $model.options.smarts)
                    .textFieldStyle(.roundedBorder)
                    .disabled(model.options.smartsMode == .none)
                HStack {
                    Toggle("Filter (--filter)", isOn: $model.options.useFilter)
                    Button("Help") { showFilterHelp = true }
                        .popover(isPresented: $showFilterHelp) { FilterHelpView() }
                }
                TextField("e.g. MW<400 HBD<=5 logP<5", text: $model.options.filter)
                    .textFieldStyle(.roundedBorder)
                    .disabled(!model.options.useFilter)
                GroupHeader(title: "Title")
                HStack {
                    Toggle("Set title (--title)", isOn: $model.options.setTitle)
                    TextField("title", text: $model.options.title).textFieldStyle(.roundedBorder)
                        .disabled(!model.options.setTitle)
                }
                HStack {
                    Toggle("Append to title (--append)", isOn: $model.options.appendToTitle)
                    TextField("descriptors, e.g. MW logP", text: $model.options.appendValues)
                        .textFieldStyle(.roundedBorder).disabled(!model.options.appendToTitle)
                }
            }
            .frame(maxWidth: 420)
        }
    }

    private var titlesPane: some View {
        Form {
            TextField("Text after title (--addtotitle)", text: $model.options.addToTitle)
            Toggle("Add input file name to title (--addfilename)", isOn: $model.options.addFilename)
            Toggle("Append input index to title (--addinindex)", isOn: $model.options.addInIndex)
            Toggle("Append output index to title (--addoutindex)", isOn: $model.options.addOutIndex)
            // Rows with more than one control use LabeledContent so the label sits in the
            // form's label column (a bare HStack lets the first field's label run off the left edge).
            LabeledContent("Add/replace property (--property)") {
                HStack {
                    TextField("name", text: $model.options.propertyName, prompt: Text("name"))
                        .labelsHidden()
                    Text("value")
                    TextField("value", text: $model.options.propertyValue, prompt: Text("value"))
                        .labelsHidden().frame(width: 160)
                }
            }
            LabeledContent("Add descriptors as properties (--add)") {
                HStack {
                TextField("descriptors", text: $model.options.addDescriptors, prompt: Text("e.g. MW logP"))
                    .labelsHidden()
                Menu("Insert") {
                    ForEach(model.descriptors, id: \.id) { d in
                        Button("\(d.id) — \(d.description)") {
                            let current = model.options.addDescriptors.trimmingCharacters(in: .whitespaces)
                            model.options.addDescriptors = current.isEmpty ? d.id : current + " " + d.id
                        }
                    }
                }.frame(width: 90)
                }
            }
            TextField("Delete properties (--delete)", text: $model.options.deleteProperties, prompt: Text("names, space separated"))
            Text("Property names with spaces are not supported by obabel's --add/--delete lists.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: 700)
    }

    private var structurePane: some View {
        Form {
            Toggle("Separate disconnected fragments into separate records (--separate)", isOn: $model.options.separate)
            Toggle("Neutralise +1/−1 charges (--neutralize)", isOn: $model.options.neutralize)
            Picker("Partial charges (--partialcharge)", selection: $model.options.partialCharge) {
                Text("None").tag("")
                ForEach(model.chargeMethods, id: \.self) { Text($0).tag($0) }
            }
            Picker("Fill unit cell (--fillUC)", selection: $model.options.fillUnitCell) {
                Text("No").tag("")
                Text("strict").tag("strict")
                Text("keepconnect").tag("keepconnect")
            }
            Toggle("Combine adjacent conformers into one molecule (--readconformer)", isOn: $model.options.readConformers)
            Toggle("Write each conformer as a separate molecule (--writeconformers)", isOn: $model.options.writeConformers)
            Toggle("Translate computational chemistry keywords (-k)", isOn: $model.options.translateKeywords)
            Text("Hydrogen handling (including polar / non-polar only) and --gen3d speed are on the General pane.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: 700)
    }
}

struct FilterHelpView: View {
    var body: some View {
        ScrollView {
            Text("""
            --filter selects molecules by property. Combine tests with spaces (AND), \
            || (OR) and ! (NOT); use parentheses to group.

            Examples
              MW<400                    molecular weight below 400
              MW<400 HBD<=5 logP<5      all three must hold
              (MW<130 || MW>250)
              title="aspirin"           match the molecule title
              s='c1ccccc1'              contains a benzene ring (SMARTS)
              L5                        passes Lipinski's rule of five

            Descriptors available here: atoms, bonds, HBA1, HBA2, HBD, logP, MR, MW, \
            nF, rotors, TPSA, L5, formula, InChI, InChIKey, title, and SD properties by name.
            """)
            .font(.system(.body, design: .monospaced))
            .textSelection(.enabled)
            .padding()
        }
        .frame(width: 520, height: 340)
    }
}

final class ConvertTabController: SwiftUITabController {
    override func makeView() -> AnyView { AnyView(ConvertView()) }
}
