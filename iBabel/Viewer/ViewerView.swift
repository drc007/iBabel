//
//  ViewerView.swift
//  iBabel
//
//  The Viewer tab: browse the records of one or more files in a table, see 2D or 3D
//  structures, filter by SMARTS / properties / name, remove records, export, and
//  edit a record in Ketcher.
//

import SwiftUI
import Combine

@MainActor
final class ViewerViewModel: TaskViewModel {
    @Published var records: [MoleculeRecord] = []          // everything loaded
    @Published var visibleIDs: Set<Int>?                     // nil = no filter
    @Published var selection = Set<MoleculeRecord.ID>()
    @Published var sortOrder = [KeyPathComparator(\MoleculeRecord.id)]
    @Published var nameSearch = ""
    @Published var show3D = false
    @Published var style3D = "stick"
    @Published var smarts = ""
    @Published var smartsExclude = false
    @Published var propertyFilter = ""
    @Published var highlight = true
    @Published var hideHydrogens = true
    @Published var displayHTML = MoleculeHTML.message("Open a file, then select a record")
    @Published var filterDescription = ""
    @Published var inputFormat = ""
    @Published var showEditor = false
    @Published var editingID: MoleculeRecord.ID?
    let ketcher = KetcherController()
    private var indexes: [URL: RecordIndex] = [:]
    private var forward: AnyCancellable?

    override init() {
        super.init()
        forward = ketcher.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    /// The records shown in the table (filter + name search + sort).
    var shown: [MoleculeRecord] {
        var list = records
        if let visibleIDs { list = list.filter { visibleIDs.contains($0.id) } }
        let q = nameSearch.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty { list = list.filter { $0.name.localizedCaseInsensitiveContains(q) } }
        return list.sorted(using: sortOrder)
    }

    var countText: String {
        let total = records.count
        let showing = shown.count
        var text = showing == total ? "\(total.formatted()) record\(total == 1 ? "" : "s")"
                                    : "Showing \(showing.formatted()) of \(total.formatted()) records"
        if selection.count > 1 { text += " · \(selection.count.formatted()) selected" }
        let edited = records.filter(\.isEdited).count
        if edited > 0 { text += " · \(edited) edited" }
        return text
    }

    // MARK: Loading

    func open(append: Bool) {
        guard let url = FilePanels.chooseFile(title: append ? "Add file" : "Open file") else { return }
        load(url, append: append)
    }

    func load(_ url: URL, append: Bool) {
        guard Alerts.requireObabel() else { return }
        perform("Loading \(url.lastPathComponent)") {
            let index = RecordIndex(url: url, format: self.inputFormat)
            let firstID = append ? (self.records.map(\.id).max() ?? -1) + 1 : 0
            let new = try await index.load(firstID: firstID)
            if append {
                self.records += new
            } else {
                self.records = new
                self.indexes.removeAll()
                self.visibleIDs = nil
                self.filterDescription = ""
                self.selection = []
            }
            self.indexes[url] = index
            self.appendLog("Loaded \(new.count.formatted()) records from \(url.path)")
            self.status = ""
            if let first = self.shown.first { self.selection = [first.id] }
        }
    }

    func index(for record: MoleculeRecord) -> RecordIndex {
        if let i = indexes[record.source] { return i }
        let i = RecordIndex(url: record.source)
        indexes[record.source] = i
        return i
    }

    /// obabel input for a record: its edited structure if it has one, otherwise the file record.
    func input(for record: MoleculeRecord) throws -> (args: [String], stdin: Data?) {
        if let mol = record.editedMolfile { return (["-imol", "-"], Data(mol.utf8)) }
        return try index(for: record).obabelInput(record.fileIndex)
    }

    // MARK: Display

    var selectedRecord: MoleculeRecord? {
        guard selection.count == 1, let id = selection.first else { return nil }
        return records.first { $0.id == id }
    }

    func refreshDisplay() {
        guard let record = selectedRecord else {
            displayHTML = MoleculeHTML.message(selection.isEmpty ? "Select a record" : "\(selection.count) records selected")
            return
        }
        let source: (args: [String], stdin: Data?)
        do { source = try input(for: record) } catch {
            displayHTML = MoleculeHTML.message(error.localizedDescription); return
        }
        let want3D = show3D, style = style3D
        let hl = highlight && !smartsExclude ? smarts : ""
        let hideH = hideHydrogens
        Task {
            do {
                let (inArgs, stdin) = source
                if want3D {
                    var sdf = try await OpenBabel.runChecked(inArgs + ["-osdf"], stdin: stdin).output
                    if !Depiction.has3DCoordinates(sdf) {
                        sdf = try await OpenBabel.runChecked(inArgs + ["-osdf", "-h", "--gen3d"], stdin: stdin).output
                    }
                    displayHTML = MoleculeHTML.viewer3D(sdf, format: "sdf", style: style)
                } else {
                    var args = inArgs + ["-osvg", "-xC", "-xd"] + (hideH ? ["-d"] : [])
                    if !hl.isEmpty { args += ["--highlight", "\(hl) red"] }
                    let svg = try await OpenBabel.runChecked(args, stdin: stdin).output
                    displayHTML = MoleculeHTML.fitted(svg)
                }
            } catch {
                displayHTML = MoleculeHTML.message("Could not display record \(record.fileIndex): \(error.localizedDescription)")
            }
        }
    }

    // MARK: Filter / remove

    func applyFilter() {
        let s = smarts.trimmingCharacters(in: .whitespaces)
        let f = propertyFilter.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty || !f.isEmpty else { status = "Enter a SMARTS pattern or a property filter."; return }
        guard !records.isEmpty else { return }
        let exclude = smartsExclude
        perform("Filtering") {
            var keep = Set<Int>()
            let bySource = Dictionary(grouping: self.records, by: \.source)
            for (url, recs) in bySource {
                let matches = try await self.index(for: recs[0]).matching(smarts: s, exclude: exclude, filter: f)
                self.appendLog("\(url.lastPathComponent): \(matches.count) of \(recs.count) records match")
                for r in recs where !r.isEdited && matches.contains(r.fileIndex) { keep.insert(r.id) }
            }
            // Edited records are tested on their edited structures.
            let edited = self.records.filter(\.isEdited)
            if !edited.isEmpty {
                let sd = edited.map { MolfileEdit.sdRecord(edited: $0.editedMolfile ?? "", original: nil, name: $0.name) }.joined()
                var args = ["-isdf", "-", "-otxt", "--addinindex"]
                if !s.isEmpty { args += [exclude ? "-v" : "-s", s] }
                if !f.isEmpty { args += ["--filter", f] }
                let out = try await OpenBabel.runChecked(args, stdin: Data(sd.utf8)).output
                let hits = Set(out.split(separator: "\n").compactMap { $0.split(separator: " ").last.flatMap { Int($0) } })
                for (i, r) in edited.enumerated() where hits.contains(i + 1) { keep.insert(r.id) }
                self.appendLog("Edited records: \(hits.count) of \(edited.count) match")
            }
            // Filters narrow the current view; Clear filter shows everything again.
            self.visibleIDs = self.visibleIDs.map { $0.intersection(keep) } ?? keep
            var parts: [String] = []
            if !s.isEmpty { parts.append((exclude ? "not " : "") + "matching " + s) }
            if !f.isEmpty { parts.append(f) }
            self.filterDescription = "Filter: " + parts.joined(separator: ", ")
            self.selection = self.selection.filter { keep.contains($0) }
            self.status = ""
        }
    }

    func clearFilter() {
        visibleIDs = nil
        nameSearch = ""
        filterDescription = ""
    }

    func removeSelected() {
        guard !selection.isEmpty else { return }
        let gone = selection
        records.removeAll { gone.contains($0.id) }
        visibleIDs = visibleIDs?.subtracting(gone)
        appendLog("Removed \(gone.count) record\(gone.count == 1 ? "" : "s") from the list (files are unchanged)")
        selection = []
    }

    func keepOnlyShown() {
        let keep = Set(shown.map(\.id))
        records.removeAll { !keep.contains($0.id) }
        visibleIDs = nil
        nameSearch = ""
        filterDescription = ""
    }

    func removeAll() {
        records = []; visibleIDs = nil; selection = []; filterDescription = ""; indexes.removeAll()
        displayHTML = MoleculeHTML.message("Open a file, then select a record")
    }

    // MARK: Export

    func export(selectedOnly: Bool) {
        let list = selectedOnly ? shown.filter { selection.contains($0.id) } : shown
        guard !list.isEmpty else { status = "Nothing to export."; return }
        guard let out = FilePanels.saveFile(title: "Export records", suggestedName: "export.sdf") else { return }
        perform("Exporting \(list.count) records") {
            let format = out.pathExtension.isEmpty ? "sdf" : out.pathExtension.lowercased()
            // Collect the records as SD text (natively where possible), then convert once.
            var sd = ""
            for r in list {
                let idx = self.index(for: r)
                if let mol = r.editedMolfile {
                    let original = idx.kind == .sdf ? try idx.rawRecord(r.fileIndex) : nil
                    sd += MolfileEdit.sdRecord(edited: mol, original: original, name: r.name)
                } else if idx.kind == .sdf, let raw = try idx.rawRecord(r.fileIndex) {
                    sd += raw.hasSuffix("\n") ? raw : raw + "\n"
                } else {
                    let (args, stdin) = try idx.obabelInput(r.fileIndex)
                    sd += try await OpenBabel.runChecked(args + ["-osdf"], stdin: stdin).output
                }
                try Task.checkCancellation()
            }
            if format == "sdf" || format == "sd" {
                try sd.write(to: out, atomically: true, encoding: .utf8)
            } else {
                try await self.runLogged(["-isdf", "-", "-o" + format, "-O", out.path], stdin: Data(sd.utf8))
            }
            self.status = "Exported \(list.count) records"
            self.appendLog("Exported \(list.count) records to \(out.path)")
        }
    }

    // MARK: PubChem name list

    /// Reads a text file of names/identifiers (one per line), looks up SMILES on PubChem,
    /// writes "<SMILES> <name>" lines to <file>_pubchem.smi and opens it.
    func fetchPubChemList() {
        guard let url = FilePanels.chooseFile(title: "Choose a text file of compound names") else { return }
        perform("Looking up names on PubChem") {
            let names = try String(contentsOf: url, encoding: .utf8)
                .split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            var lines: [String] = []
            var missing: [String] = []
            for (i, name) in names.enumerated() {
                try Task.checkCancellation()
                self.status = "PubChem \(i + 1)/\(names.count)…"
                if let smiles = try? await PubChem.smiles(forName: name) {
                    lines.append("\(smiles) \(name)")
                } else {
                    missing.append(name)
                }
                try await Task.sleep(nanoseconds: 220_000_000)   // PubChem asks for ≤5 requests/s
            }
            let out = url.deletingPathExtension().appendingPathExtension("pubchem.smi")
            try (lines.joined(separator: "\n") + "\n").write(to: out, atomically: true, encoding: .utf8)
            self.appendLog("PubChem: found \(lines.count) of \(names.count); saved \(out.path)")
            if !missing.isEmpty { self.appendLog("Not found: " + missing.joined(separator: ", ")) }
            self.isRunning = false
            self.load(out, append: false)
        }
    }

    #if DEBUG
    /// IBABEL_VIEWER_OPEN=<file> loads a file at launch; IBABEL_VIEWER_SMARTS then filters it
    /// and IBABEL_VIEWER_REMOVE=1 removes the first shown record (for snapshot checks).
    func debugAutoload() async {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["IBABEL_VIEWER_OPEN"], !path.isEmpty else { return }
        load(URL(fileURLWithPath: path), append: false)
        while isRunning { try? await Task.sleep(nanoseconds: 100_000_000) }
        NSLog("[ViewerTest] loaded: %@", countText)
        if let s = env["IBABEL_VIEWER_SMARTS"], !s.isEmpty {
            smarts = s
            applyFilter()
            while isRunning { try? await Task.sleep(nanoseconds: 100_000_000) }
            NSLog("[ViewerTest] filtered: %@", countText)
        }
        if env["IBABEL_VIEWER_REMOVE"] == "1", let first = shown.first {
            selection = [first.id]
            removeSelected()
            NSLog("[ViewerTest] removed one: %@", countText)
        }
        if let s = shown.dropFirst().first { selection = [s.id] }
        if env["IBABEL_VIEWER_3D"] == "1" { show3D = true; refreshDisplay() }
        if env["IBABEL_VIEWER_EDIT"] == "smarts", let target = shown.dropFirst().first {
            // Simulate the default action: edit record 2 into a query and send it to the SMARTS field.
            edit(target.id)
            while !ketcher.isReady { try? await Task.sleep(nanoseconds: 200_000_000) }
            try? await Task.sleep(nanoseconds: 800_000_000)
            try? await ketcher.setMolecule("[H]c1c([H])c(Cl)c([H])c([H])c1C(=O)N([H])[H]")
            try? await Task.sleep(nanoseconds: 500_000_000)
            useEditorAsSmarts()
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            let rec = records.first { $0.id == target.id }
            NSLog("[EditTest] smarts=%@ status=%@ recordEdited=%@ sheetOpen=%@", smarts, status, rec?.isEdited == true ? "yes" : "no", showEditor ? "yes" : "no")
        }
        if env["IBABEL_VIEWER_EDIT"] == "1", let target = shown.dropFirst().first {
            // Simulate: edit record 2 → chlorobenzene amide, apply, filter on Cl, export.
            edit(target.id)
            while !ketcher.isReady { try? await Task.sleep(nanoseconds: 200_000_000) }
            try? await Task.sleep(nanoseconds: 800_000_000)
            let before = (try? await ketcher.smiles()) ?? "?"
            try? await ketcher.setMolecule("Clc1ccc(cc1)C(=O)N")
            try? await Task.sleep(nanoseconds: 500_000_000)
            applyEdit()
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            let rec = records.first { $0.id == target.id }
            NSLog("[EditTest] editorLoaded=%@ edited=%@ smiles=%@ count=%@", before, rec?.isEdited == true ? "yes" : "no", rec?.smiles ?? "", countText)
            smarts = "[Cl]"
            applyFilter()
            while isRunning { try? await Task.sleep(nanoseconds: 100_000_000) }
            NSLog("[EditTest] after Cl filter: %@ ; edited record shown=%@", countText, shown.contains { $0.id == target.id } ? "yes" : "no")
            let out = TempFiles.url("edit-export.sdf")
            var sd = ""
            if let r = records.first(where: { $0.id == target.id }), let mol = r.editedMolfile {
                sd = MolfileEdit.sdRecord(edited: mol, original: try? index(for: r).rawRecord(r.fileIndex), name: r.name)
            }
            try? sd.write(to: out, atomically: true, encoding: .utf8)
            let check = (try? await OpenBabel.runChecked([out.path, "-ocan"]).output) ?? "?"
            NSLog("[EditTest] export=%@ fields=%@ reread=%@", out.path,
                  sd.components(separatedBy: "\n").filter { $0.hasPrefix(">") }.joined(separator: ","), check.trimmingCharacters(in: .whitespacesAndNewlines))
            showEditor = false
        }
    }
    #endif

    // MARK: Ketcher

    func editSelected() { edit(selectedRecord?.id) }

    /// Opens the editor on a record (its edited version if it has one).
    func edit(_ id: MoleculeRecord.ID?) {
        guard let id, let record = records.first(where: { $0.id == id }) else { return }
        editingID = id
        showEditor = true
        Task {
            do {
                let mol: String
                if let edited = record.editedMolfile {
                    mol = edited
                } else {
                    let (args, stdin) = try input(for: record)
                    mol = try await OpenBabel.runChecked(args + ["-omol", "-l", "1"], stdin: stdin).output
                }
                try await ketcher.setMolecule(mol)
            } catch { status = error.localizedDescription }
        }
    }

    /// Replaces the record's structure in the list with the one in the editor.
    func applyEdit() {
        guard let id = editingID, let i = records.firstIndex(where: { $0.id == id }) else { showEditor = false; return }
        Task {
            do {
                let mol = try await ketcher.molfile()
                let smi = try await ketcher.smiles()
                guard !smi.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    status = "The editor is empty; nothing applied."; return
                }
                records[i].editedMolfile = MolfileEdit.normalised(mol, name: records[i].name)
                records[i].smiles = smi.trimmingCharacters(in: .whitespacesAndNewlines)
                appendLog("Edited \(records[i].name) (record \(records[i].fileIndex)): \(records[i].smiles)")
                showEditor = false
                selection = [id]
                refreshDisplay()
            } catch { status = error.localizedDescription }
        }
    }

    /// Restores the original structure of the selected records.
    func revertEdits(_ ids: Set<MoleculeRecord.ID>) {
        var n = 0
        for i in records.indices where ids.contains(records[i].id) && records[i].isEdited {
            records[i].editedMolfile = nil
            records[i].smiles = index(for: records[i]).kind == .lines
                ? ((try? index(for: records[i]).rawRecord(records[i].fileIndex))?
                    .split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).first.map(String.init) ?? "")
                : ""
            n += 1
        }
        if n > 0 { appendLog("Reverted \(n) edited record\(n == 1 ? "" : "s")"); refreshDisplay() }
    }

    /// Puts the drawing's SMILES in the SMARTS filter field (and on the clipboard) and closes
    /// the editor, leaving the record unchanged. This is the editor's default action, so that
    /// drawing a query from a record never edits the record by accident.
    func useEditorAsSmarts() {
        Task {
            do {
                let drawn = try await ketcher.smiles().trimmingCharacters(in: .whitespacesAndNewlines)
                guard !drawn.isEmpty else { status = "The editor is empty."; return }
                let smi = await OpenBabel.smilesWithoutHydrogens(drawn)
                smarts = smi
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(smi, forType: .string)
                showEditor = false
                status = "SMILES copied to the SMARTS field" + (smi != drawn ? " (explicit H removed)" : "") + ". Press Filter to use it."
            } catch { status = error.localizedDescription }
        }
    }
}

struct ViewerView: View {
    @StateObject private var model = ViewerViewModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            toolbar
            HSplitView {
                tablePane.frame(minWidth: 420, idealWidth: 520)
                displayPane.frame(minWidth: 360)
            }
            LogView(text: model.log).frame(minHeight: 50, idealHeight: 70, maxHeight: 110)
        }
        .padding()
        .sheet(isPresented: $model.showEditor) { editorSheet }
        #if DEBUG
        .task { await model.debugAutoload() }
        #endif
    }

    private var toolbar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button("Open…") { model.open(append: false) }
                Button("Add file…") { model.open(append: true) }
                FormatPicker(label: "Format", code: $model.inputFormat, input: true).frame(maxWidth: 300)
                Button("Names from PubChem…") { model.fetchPubChemList() }
                    .help("Look up SMILES for a text file of compound names and open the result")
                Spacer()
                if model.isRunning { ProgressView().controlSize(.small); Button("Cancel") { model.cancel() } }
                Text(model.status).foregroundStyle(.secondary).lineLimit(1)
            }
            HStack {
                Picker("", selection: $model.smartsExclude) {
                    Text("Matching").tag(false)
                    Text("Not matching").tag(true)
                }.labelsHidden().frame(width: 130)
                TextField("SMARTS", text: $model.smarts).textFieldStyle(.roundedBorder).frame(minWidth: 160)
                TextField("Property filter, e.g. MW<350 logP<3", text: $model.propertyFilter)
                    .textFieldStyle(.roundedBorder).frame(minWidth: 160)
                Button("Filter") { model.applyFilter() }.disabled(model.records.isEmpty || model.isRunning)
                Button("Clear filter") { model.clearFilter() }.disabled(model.visibleIDs == nil && model.nameSearch.isEmpty)
            }
        }
    }

    private var tablePane: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(model.countText).font(.headline).monospacedDigit()
                Spacer()
                TextField("Search names", text: $model.nameSearch).textFieldStyle(.roundedBorder).frame(width: 180)
            }
            if !model.filterDescription.isEmpty {
                Text(model.filterDescription).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Table(model.shown, selection: $model.selection, sortOrder: $model.sortOrder) {
                TableColumn("✎", value: \.editMark) { r in
                    Text(r.editMark).foregroundStyle(.orange).help(r.isEdited ? "Edited in Ketcher" : "")
                }.width(18)
                TableColumn("#", value: \.fileIndex) { Text("\($0.fileIndex)").monospacedDigit() }.width(min: 40, ideal: 60)
                TableColumn("Name", value: \.name)
                TableColumn("SMILES", value: \.smiles) { SmilesCell(smiles: $0.smiles) }.width(min: 300, ideal: 700)
                TableColumn("File", value: \.source.lastPathComponent).width(min: 60, ideal: 120)
            }
            .horizontalScrollBar()
            .onChange(of: model.selection) { _ in model.refreshDisplay() }
            .contextMenu(forSelectionType: MoleculeRecord.ID.self) { ids in
                Button("Edit in Ketcher") { model.edit(ids.first) }.disabled(ids.count != 1)
                Button("Revert to original") { model.revertEdits(ids) }
                    .disabled(!model.records.contains { ids.contains($0.id) && $0.isEdited })
                Divider()
                Button("Remove from list") { model.selection = ids; model.removeSelected() }.disabled(ids.isEmpty)
            } primaryAction: { ids in
                model.edit(ids.first)
            }
            HStack {
                Button("Remove selected") { model.removeSelected() }.disabled(model.selection.isEmpty)
                Button("Keep only shown") { model.keepOnlyShown() }
                    .disabled(model.visibleIDs == nil && model.nameSearch.isEmpty)
                Button("Remove all") { model.removeAll() }.disabled(model.records.isEmpty)
                Spacer()
                Menu("Export") {
                    Button("Selected records…") { model.export(selectedOnly: true) }.disabled(model.selection.isEmpty)
                    Button("All shown records…") { model.export(selectedOnly: false) }
                }.frame(width: 90).disabled(model.records.isEmpty)
            }
        }
    }

    private var displayPane: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Picker("", selection: $model.show3D) {
                    Text("2D").tag(false)
                    Text("3D").tag(true)
                }.pickerStyle(.segmented).labelsHidden().frame(width: 110)
                if model.show3D {
                    Picker("Style", selection: $model.style3D) {
                        Text("Stick").tag("stick"); Text("Sphere").tag("sphere")
                        Text("Line").tag("line"); Text("Cartoon").tag("cartoon")
                    }.frame(width: 160)
                } else {
                    Toggle("Highlight SMARTS", isOn: $model.highlight)
                    Toggle("Hide H", isOn: $model.hideHydrogens)
                }
                Spacer()
                if model.selectedRecord?.isEdited == true {
                    Button("Revert") { model.revertEdits(model.selection) }
                }
                Button("Edit in Ketcher") { model.editSelected() }.disabled(model.selectedRecord == nil)
            }
            .onChange(of: model.show3D) { _ in model.refreshDisplay() }
            .onChange(of: model.style3D) { _ in model.refreshDisplay() }
            .onChange(of: model.highlight) { _ in model.refreshDisplay() }
            .onChange(of: model.hideHydrogens) { _ in model.refreshDisplay() }
            HTMLView(html: model.displayHTML)
                .border(Color(nsColor: .separatorColor))
            if let r = model.selectedRecord {
                Text("\(r.name) — record \(r.fileIndex) of \(r.source.lastPathComponent)" + (r.isEdited ? " (edited)" : ""))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).textSelection(.enabled)
            }
        }
    }

    private var editorSheet: some View {
        let record = model.records.first { $0.id == model.editingID }
        return VStack(alignment: .leading) {
            Text("Edit \(record?.name ?? "structure")" + (record.map { " — record \($0.fileIndex)" } ?? ""))
                .font(.headline)
            KetcherEditorView(controller: model.ketcher).frame(minWidth: 760, minHeight: 520)
                .overlay { if !model.ketcher.isReady { ProgressView("Loading editor…") } }
            HStack {
                Text("Copy SMILES to SMARTS puts the drawing in the filter field and leaves the record alone. Apply edit replaces the record's structure in this list (marked ✎); the file itself is not changed.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Apply edit to record") { model.applyEdit() }
                    .disabled(!model.ketcher.isReady)
                    .help("Replace this record's structure in the list with the drawing")
                Button("Cancel") { model.showEditor = false }.keyboardShortcut(.cancelAction)
                Button("Copy SMILES to SMARTS") { model.useEditorAsSmarts() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.ketcher.isReady)
                    .help("Put the drawing's SMILES in the SMARTS filter field (and on the clipboard)")
            }
        }
        .padding()
    }
}

final class ViewerTabController: SwiftUITabController {
    override func makeView() -> AnyView { AnyView(ViewerView()) }
}
