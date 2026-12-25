//
//  SeekerView.swift
//  iBabel
//
//  The Seeker tab: look compounds up in PubChem, CIR, ChEMBL and UniChem, and search the
//  Protein Data Bank, with structure images and an in-app 3D viewer.
//

import SwiftUI

enum SeekerService: String, CaseIterable, Identifiable {
    case pubchem = "PubChem", cir = "CIR", chembl = "ChEMBL", unichem = "UniChem", pdb = "PDB"
    var id: String { rawValue }
    var hint: String {
        switch self {
        case .pubchem: return "Name, SMILES, InChIKey or CID"
        case .cir: return "Name, CAS number, SMILES, InChI or InChIKey"
        case .chembl: return "Depends on the search type"
        case .unichem: return "InChIKey, InChI, or a SMILES / name (converted to an InChIKey first)"
        case .pdb: return "Keyword, PDB ID, or SMILES/InChI of a ligand"
        }
    }
}

/// What the right-hand pane shows for a PDB entry.
enum PDBView: String, CaseIterable, Identifiable {
    case image = "Image", structure3D = "3D", ligand2D = "Ligand 2D", site = "Binding site"
    var id: String { rawValue }
    var needsLigand: Bool { self == .ligand2D || self == .site }
}

struct InfoRow: Identifiable, Hashable {
    let id = UUID(); let label: String; let value: String

    /// Rows for the non-empty values, in order.
    static func rows(_ pairs: [(String, String?)]) -> [InfoRow] {
        pairs.compactMap { pair -> InfoRow? in
            guard let v = pair.1, !v.isEmpty else { return nil }
            return InfoRow(label: pair.0, value: v)
        }
    }
}

@MainActor
final class SeekerViewModel: TaskViewModel {
    @Published var query = ""
    @Published var service = SeekerService.pubchem {
        didSet { if service != oldValue { serviceChanged() } }
    }
    @Published var chemblMode = ChEMBL.Mode.name
    @Published var chemblSimilarity = 70.0
    @Published var pdbMode = RCSB.Mode.keyword
    @Published var pdbMatchType = "graph-relaxed"

    @Published var info: [InfoRow] = []
    @Published var names: [String] = []
    @Published var imageHTML = MoleculeHTML.message("Search to see a structure")
    @Published var viewer3DHTML: String?
    @Published var pageURL: URL?
    @Published var currentSmiles = ""

    @Published var chemblResults: [ChEMBL.Molecule] = []
    @Published var chemblSelection: ChEMBL.Molecule.ID?
    @Published var chemblActivities: [ChEMBL.Activity] = []
    @Published var unichemSources: [UniChem.Source] = []
    @Published var pdbEntries: [RCSB.Entry] = []
    @Published var pdbSelection: RCSB.Entry.ID?
    @Published var pdbTotal = 0
    @Published var pdbView = PDBView.image
    /// Ligands of the selected entry; nil until they have loaded.
    @Published var pdbLigands: [RCSB.Ligand]?
    @Published var pdbLigandID = ""
    @Published var pdbCopyID = ""
    private var ligandTask: Task<Void, Never>?
    private var pdbViewTask: Task<Void, Never>?
    /// Coordinates of the last entry viewed in 3D, so switching views doesn't download them again.
    private var pdbCoordinates: (id: String, data: RCSB.Coordinates)?

    var pdbLigand: RCSB.Ligand? { pdbLigands?.first { $0.id == pdbLigandID } }

    func clear() {
        info = []; names = []; viewer3DHTML = nil; pageURL = nil; currentSmiles = ""
        chemblResults = []; chemblSelection = nil; chemblActivities = []
        unichemSources = []; pdbEntries = []; pdbSelection = nil; pdbTotal = 0
        ligandTask?.cancel(); pdbViewTask?.cancel()
        pdbLigands = nil; pdbLigandID = ""; pdbCopyID = ""
        imageHTML = MoleculeHTML.message("Searching…")
    }

    /// Each service starts with an empty page; a search still running for the last one is dropped.
    private func serviceChanged() {
        abandon()
        clear()
        imageHTML = MoleculeHTML.message("Search to see a structure")
    }

    func search() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { status = "Enter something to search for."; return }
        clear()
        let service = service
        perform("Searching \(service.rawValue)") {
            do {
                switch service {
                case .pubchem: try await self.searchPubChem(q)
                case .cir: try await self.searchCIR(q)
                case .chembl: try await self.searchChEMBL(q)
                case .unichem: try await self.searchUniChem(q)
                case .pdb: try await self.searchPDB(q)
                }
            } catch {
                if Task.isCancelled { throw error }          // its page has gone
                self.imageHTML = MoleculeHTML.message(error is CancellationError ? "Cancelled" : "No result")
                throw error
            }
            try Task.checkCancellation()
            if self.status.hasSuffix("…") { self.status = "" }
        }
    }

    // MARK: PubChem

    /// Guesses how PubChem should read the query.
    nonisolated static func pubchemNamespace(_ q: String) -> String {
        if Int(q) != nil { return "cid" }
        if LocalIdentifiers.looksLikeInChIKey(q) { return "inchikey" }
        if q.hasPrefix("InChI=") { return "inchi" }
        let smilesLike = !q.contains(" ") &&
            (q.contains(where: { "=#()[]@\\/".contains($0) }) ||
             q.range(of: #"[A-Za-z][0-9]"#, options: .regularExpression) != nil && q.range(of: #"^[0-9]+-[0-9]+-[0-9]$"#, options: .regularExpression) == nil ||
             q.range(of: #"^[CNOSPFIBrcnosp]+$"#, options: .regularExpression) != nil && q.count <= 3)
        return smilesLike ? "smiles" : "name"
    }

    private func searchPubChem(_ q: String) async throws {
        let ns = Self.pubchemNamespace(q)
        let props = try await PubChem.properties(namespace: ns, identifier: q,
                                                 ["Title", "IUPACName", "MolecularFormula", "MolecularWeight",
                                                  "SMILES", "InChI", "InChIKey", "XLogP", "TPSA"])
        try Task.checkCancellation()
        guard let p = props.first else { throw WebServiceError.notFound }
        let cid = p["CID"]?.stringValue ?? ""
        currentSmiles = p["SMILES"]?.stringValue ?? ""
        let pairs: [(String, String?)] = [
            ("CID", cid), ("Title", p["Title"]?.stringValue), ("IUPAC name", p["IUPACName"]?.stringValue),
            ("Formula", p["MolecularFormula"]?.stringValue), ("MW", p["MolecularWeight"]?.stringValue),
            ("XLogP", p["XLogP"]?.stringValue), ("TPSA", p["TPSA"]?.stringValue),
            ("SMILES", currentSmiles), ("InChIKey", p["InChIKey"]?.stringValue), ("InChI", p["InChI"]?.stringValue)]
        info = InfoRow.rows(pairs)
        if props.count > 1 { appendLog("PubChem returned \(props.count) compounds; showing the first.") }
        if let url = PubChem.imageURL(namespace: "cid", identifier: cid) { imageHTML = MoleculeHTML.image(url: url) }
        pageURL = Int(cid).flatMap(PubChem.compoundPage)
        status = "Found CID \(cid)"
    }

    // MARK: CIR

    private func searchCIR(_ q: String) async throws {
        let s = try await CIR.summary(q)
        try Task.checkCancellation()
        currentSmiles = s.smiles
        let pairs: [(String, String?)] = [
            ("SMILES", s.smiles), ("Formula", s.formula), ("MW", s.mw),
            ("Standard InChIKey", s.stdinchikey), ("Standard InChI", s.stdinchi)]
        info = InfoRow.rows(pairs)
        names = Array(s.names.prefix(200))
        if let url = CIR.imageURL(q) { imageHTML = MoleculeHTML.image(url: url) }
        pageURL = try? CIR.url(q, "names")
        status = "\(s.names.count) names"
    }

    // MARK: ChEMBL

    private func searchChEMBL(_ q: String) async throws {
        var query = q
        var mode = chemblMode
        if mode == .name && LocalIdentifiers.looksLikeInChIKey(q) {
            mode = .inchikey                       // an InChIKey typed as a "name"
        } else if mode == .name && q.uppercased().hasPrefix("CHEMBL") && Int(q.dropFirst(6)) != nil {
            mode = .chemblID
        }
        if mode == .inchikey && !LocalIdentifiers.looksLikeInChIKey(q) {
            query = try await LocalIdentifiers.inchiKey(fromSmiles: q)
            appendLog("Converted to InChIKey \(query)")
        }
        let found = try await ChEMBL.search(query, mode: mode, similarity: Int(chemblSimilarity))
        try Task.checkCancellation()
        chemblResults = found
        chemblSelection = chemblResults.first?.id
        status = "\(chemblResults.count) molecule\(chemblResults.count == 1 ? "" : "s")"
        showChEMBLSelection()
    }

    func showChEMBLSelection() {
        guard let id = chemblSelection, let m = chemblResults.first(where: { $0.id == id }) else { return }
        currentSmiles = m.smiles
        pageURL = m.pageURL
        let p = m.molecule_properties
        let hbaHbd: String? = p.map { props -> String in
            let a = props.hba.map(String.init) ?? "–"
            let d = props.hbd.map(String.init) ?? "–"
            return a + " / " + d
        }
        let ro5: String? = p?.num_ro5_violations.map(String.init)
        let pairs: [(String, String?)] = [
            ("ChEMBL ID", m.id), ("Name", m.name), ("Max phase", m.phase), ("Formula", p?.full_molformula),
            ("MW", p?.full_mwt), ("ALogP", p?.alogp), ("PSA", p?.psa), ("HBA / HBD", hbaHbd),
            ("Ro5 violations", ro5), ("QED", p?.qed_weighted),
            ("SMILES", m.smiles), ("InChIKey", m.molecule_structures?.standard_inchi_key)]
        info = InfoRow.rows(pairs)
        showDepiction(smiles: m.smiles, fallback: ChEMBL.imageURL(m.id))
        chemblActivities = []
        Task {
            do {
                let activities = try await ChEMBL.activities(m.id)
                if chemblSelection == id { chemblActivities = activities }
            } catch { appendLog("ChEMBL activities: \(error.localizedDescription)") }
        }
    }

    // MARK: UniChem

    private func searchUniChem(_ q: String) async throws {
        var type = "inchikey"
        var compound = q
        if q.hasPrefix("InChI=") {
            type = "inchi"
        } else if !LocalIdentifiers.looksLikeInChIKey(q) {
            // A SMILES string, or a name resolved through PubChem.
            if let key = try? await LocalIdentifiers.inchiKey(fromSmiles: q) {
                compound = key
            } else {
                let props = try await PubChem.properties(namespace: "name", identifier: q, ["InChIKey"])
                guard let key = props.first?["InChIKey"]?.stringValue else { throw WebServiceError.notFound }
                compound = key
                appendLog("Resolved \(q) to InChIKey \(key) via PubChem")
            }
        }
        let sources = try await UniChem.sources(type: type, compound: compound)
        try Task.checkCancellation()
        unichemSources = sources
        info = [InfoRow(label: type == "inchi" ? "InChI" : "InChIKey", value: compound)]
        if type == "inchikey", let url = PubChem.imageURL(namespace: "inchikey", identifier: compound) {
            imageHTML = MoleculeHTML.image(url: url)
        }
        let databases = Set(unichemSources.map(\.shortName)).count
        status = "\(unichemSources.count) compound IDs in \(databases) databases"
    }

    // MARK: PDB

    private func searchPDB(_ q: String) async throws {
        let (ids, total) = try await RCSB.search(q, mode: pdbMode, matchType: pdbMatchType)
        try Task.checkCancellation()
        pdbTotal = total
        status = "Loading \(ids.count) entries…"
        let entries = await RCSB.entries(ids)
        try Task.checkCancellation()
        pdbEntries = entries
        if pdbEntries.isEmpty { throw WebServiceError.notFound }
        pdbSelection = pdbEntries.first?.id
        status = total > ids.count ? "\(total.formatted()) entries; showing the top \(ids.count)" : "\(total) entr\(total == 1 ? "y" : "ies")"
        showPDBSelection()
    }

    func showPDBSelection() {
        guard let id = pdbSelection, let e = pdbEntries.first(where: { $0.id == id }) else { return }
        pageURL = e.pageURL
        pdbLigands = nil; pdbLigandID = ""; pdbCopyID = ""
        showPDBView()
        ligandTask?.cancel()
        ligandTask = Task {
            do {
                let ligands = try await RCSB.ligands(id)
                guard !Task.isCancelled, pdbSelection == id else { return }
                pdbLigands = ligands
                pdbLigandID = ligands.first?.id ?? ""
                pdbCopyID = ligands.first?.copies.first?.id ?? ""
                showPDBView(ligandsArrived: true)
            } catch {
                guard !Task.isCancelled, pdbSelection == id else { return }
                appendLog("Ligands of \(id): \(error.localizedDescription)")
                pdbLigands = []
                showPDBView(ligandsArrived: true)
            }
        }
    }

    func ligandChosen() {
        pdbCopyID = pdbLigand?.copies.first?.id ?? ""
        showPDBView()
    }

    /// Fills the details table and the right-hand pane for the selected entry, ligand and view.
    /// With `ligandsArrived`, a view that doesn't show a ligand is left as it is.
    func showPDBView(ligandsArrived: Bool = false) {
        guard let id = pdbSelection, let e = pdbEntries.first(where: { $0.id == id }) else { return }
        let ligand = pdbLigand
        currentSmiles = ligand?.smiles ?? ""
        info = InfoRow.rows([
            ("PDB ID", e.id), ("Title", e.title), ("Method", e.method), ("Resolution", e.resolution), ("Released", e.released),
            ("Ligands", pdbLigands.map { $0.isEmpty ? "none" : $0.map(\.id).joined(separator: ", ") }),
            ("Ligand", ligand?.id), ("Ligand name", ligand?.name), ("Formula", ligand?.formula),
            ("MW", ligand?.weight.map { String(format: "%.2f", $0) }),
            ("SMILES", ligand?.smiles), ("InChIKey", ligand?.inchiKey)])

        if ligandsArrived && !pdbView.needsLigand { return }
        pdbViewTask?.cancel()
        if pdbView == .image { imageHTML = MoleculeHTML.image(urls: RCSB.imageURLs(id)); return }
        if pdbView.needsLigand {
            guard pdbLigands != nil else { imageHTML = MoleculeHTML.message("Loading ligands…"); return }
            guard let ligand else { imageHTML = MoleculeHTML.message("\(id) has no ligands"); return }
            if pdbView == .ligand2D {
                imageHTML = MoleculeHTML.message("Loading drawing…")
                pdbViewTask = Task {
                    // RCSB's drawing, or Open Babel's if it isn't available.
                    var svg = try? await RCSB.ligandDrawing(ligand)
                    if svg == nil, !Task.isCancelled, !ligand.smiles.isEmpty { svg = try? await Depiction.svg(smiles: ligand.smiles) }
                    guard !Task.isCancelled else { return }
                    imageHTML = svg.map { MoleculeHTML.cropped($0, small: ligand.kind == .ion) }
                        ?? MoleculeHTML.message("No drawing of \(ligand.id) available")
                }
                return
            }
        }
        let copy = ligand.flatMap { l in l.copies.first { $0.id == pdbCopyID } ?? l.copies.first }
        if pdbView == .site && copy == nil { imageHTML = MoleculeHTML.message("No coordinates for this ligand"); return }
        imageHTML = MoleculeHTML.message("Loading 3D structure…")
        let view = pdbView
        pdbViewTask = Task {
            do {
                let data: RCSB.Coordinates
                if let cached = pdbCoordinates, cached.id == id { data = cached.data }
                else { data = try await RCSB.coordinates(id) }
                guard !Task.isCancelled else { return }
                pdbCoordinates = (id, data)
                if view == .site, let ligand, let copy {
                    imageHTML = MoleculeHTML.bindingSite(data.text, format: data.format, ligand: ligand.id,
                                                         chain: copy.chain, residue: copy.residue)
                } else {
                    imageHTML = MoleculeHTML.viewer3D(data.text, format: data.format, style: "cartoon")
                }
            } catch {
                guard !Task.isCancelled else { return }
                appendLog("3D structure of \(id): \(error.localizedDescription)")
                imageHTML = MoleculeHTML.message("Could not load the 3D structure")
            }
        }
    }

    // MARK: Actions

    private func showDepiction(smiles: String, fallback: URL?) {
        guard !smiles.isEmpty else {
            if let fallback { imageHTML = MoleculeHTML.image(url: fallback) }
            return
        }
        Task {
            let svg = try? await Depiction.svg(smiles: smiles)
            guard currentSmiles == smiles else { return }       // something else is shown by now
            if let svg { imageHTML = MoleculeHTML.fitted(svg) }
            else if let fallback { imageHTML = MoleculeHTML.image(url: fallback) }
        }
    }

    func show3D() {
        perform("Getting 3D structure") {
            switch self.service {
            case .cir:
                let sdf = try await CIR.sdf3D(self.query.trimmingCharacters(in: .whitespaces))
                try Task.checkCancellation()
                self.viewer3DHTML = MoleculeHTML.viewer3D(sdf, format: "sdf")
            default:
                guard !self.currentSmiles.isEmpty else { throw WebServiceError.notFound }
                let sdf = try await Depiction.sdf3D(smiles: self.currentSmiles)
                try Task.checkCancellation()
                self.viewer3DHTML = MoleculeHTML.viewer3D(sdf, format: "sdf")
            }
            self.status = ""
        }
    }

    func downloadPDB(format: String) {
        guard let id = pdbSelection, let url = RCSB.fileURL(id, format: format),
              let dest = FilePanels.saveFile(title: "Save \(id)", suggestedName: "\(id).\(format)") else { return }
        perform("Downloading \(id)") {
            let data = try await WebService.getData(url)
            try data.write(to: dest)
            self.status = "Saved \(dest.lastPathComponent)"
        }
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        status = "Copied"
    }
}

struct SeekerView: View {
    @StateObject private var model = SeekerViewModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $model.service) {
                ForEach(SeekerService.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 520)

            HStack {
                TextField(model.service.hint, text: $model.query)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { model.search() }
                Button("Search") { model.search() }.keyboardShortcut(.defaultAction).disabled(model.isRunning)
                if model.isRunning { ProgressView().controlSize(.small) }
            }
            serviceOptions
            Text(model.status).foregroundStyle(.secondary).font(.callout)

            HSplitView {
                VStack(alignment: .leading, spacing: 8) {
                    resultsList
                    infoTable
                }
                .frame(minWidth: 460)
                VStack(spacing: 8) {
                    if model.service == .pdb && model.pdbSelection != nil { pdbViewControls }
                    if let html = model.viewer3DHTML {
                        HTMLView(html: html).border(Color(nsColor: .separatorColor))
                        Button("Back to 2D") { model.viewer3DHTML = nil }
                    } else {
                        HTMLView(html: model.imageHTML).border(Color(nsColor: .separatorColor))
                    }
                    HStack {
                        if model.service != .pdb {
                            Button("View in 3D") { model.show3D() }
                                .disabled(model.service == .cir ? model.info.isEmpty : model.currentSmiles.isEmpty)
                        } else {
                            Button("Save PDB") { model.downloadPDB(format: "pdb") }.disabled(model.pdbSelection == nil)
                            Button("Save mmCIF") { model.downloadPDB(format: "cif") }.disabled(model.pdbSelection == nil)
                        }
                        Button("Copy SMILES") { model.copy(model.currentSmiles) }.disabled(model.currentSmiles.isEmpty)
                        Button("Open web page") { if let u = model.pageURL { NSWorkspace.shared.open(u) } }
                            .disabled(model.pageURL == nil)
                    }
                }
                .frame(minWidth: 340)
            }
            LogView(text: model.log).frame(minHeight: 30, idealHeight: 60, maxHeight: 90)
        }
        .padding()
        .pinnedToTop()
        #if DEBUG
        .task {
            // IBABEL_SEEKER="PDB|crambin|3d" searches at launch (for snapshot checks).
            let parts = (ProcessInfo.processInfo.environment["IBABEL_SEEKER"] ?? "").components(separatedBy: "|")
            guard parts.count >= 2, let svc = SeekerService(rawValue: parts[0]) else { return }
            model.service = svc
            model.query = parts[1]
            try? await Task.sleep(nanoseconds: 200_000_000)
            model.search()
            while model.isRunning { try? await Task.sleep(nanoseconds: 100_000_000) }
            guard parts.count > 2 else { return }
            if svc != .pdb { if parts[2] == "3d" { model.show3D() }; return }
            // PDB: "3d", "ligand" or "site", with an optional ligand ID as the fourth part.
            while model.pdbLigands == nil && model.pdbSelection != nil { try? await Task.sleep(nanoseconds: 100_000_000) }
            if parts.count > 3 { model.pdbLigandID = parts[3]; model.ligandChosen() }
            model.pdbView = ["3d": .structure3D, "ligand": .ligand2D, "site": .site][parts[2]] ?? .image
        }
        #endif
    }

    /// View switcher for a PDB entry, with ligand and copy pickers for the ligand views.
    @ViewBuilder private var pdbViewControls: some View {
        Picker("", selection: $model.pdbView) {
            ForEach(PDBView.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 400)
        .onChange(of: model.pdbView) { _ in model.showPDBView() }
        if model.pdbView.needsLigand, let ligands = model.pdbLigands, !ligands.isEmpty {
            HStack {
                Picker("Ligand", selection: Binding(get: { model.pdbLigandID },
                                                    set: { model.pdbLigandID = $0; model.ligandChosen() })) {
                    ForEach(ligands) { Text($0.label).tag($0.id) }
                }
                .frame(maxWidth: 200)
                if model.pdbView == .site, let copies = model.pdbLigand?.copies, copies.count > 1 {
                    Picker("Copy", selection: Binding(get: { model.pdbCopyID },
                                                      set: { model.pdbCopyID = $0; model.showPDBView() })) {
                        ForEach(copies) { Text($0.label).tag($0.id) }
                    }
                    .frame(maxWidth: 240)
                }
            }
        }
    }

    @ViewBuilder private var serviceOptions: some View {
        switch model.service {
        case .chembl:
            HStack {
                Picker("Search by", selection: $model.chemblMode) {
                    ForEach(ChEMBL.Mode.allCases) { Text($0.rawValue).tag($0) }
                }.frame(width: 300)
                if model.chemblMode == .similarity {
                    Slider(value: $model.chemblSimilarity, in: 40...100, step: 5) { Text("Similarity") }
                        .frame(width: 220)
                    Text("\(Int(model.chemblSimilarity))%").monospacedDigit()
                }
            }
        case .pdb:
            HStack {
                Picker("Search by", selection: $model.pdbMode) {
                    ForEach(RCSB.Mode.allCases) { Text($0.rawValue).tag($0) }
                }.frame(width: 320)
                if model.pdbMode == .chemical {
                    Picker("Match", selection: $model.pdbMatchType) {
                        ForEach(RCSB.matchTypes, id: \.self) { Text($0).tag($0) }
                    }.frame(width: 320)
                }
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var resultsList: some View {
        switch model.service {
        case .chembl where !model.chemblResults.isEmpty:
            Table(model.chemblResults, selection: $model.chemblSelection) {
                TableColumn("ChEMBL ID", value: \.id).width(110)
                TableColumn("Name", value: \.name)
                TableColumn("Sim.") { Text($0.similarity.map { String($0.prefix(5)) } ?? "") }.width(50)
                TableColumn("MW") { Text($0.molecule_properties?.full_mwt ?? "") }.width(70)
                TableColumn("Phase", value: \.phase).width(44)
                TableColumn("SMILES") { SmilesCell(smiles: $0.smiles) }.width(min: 300, ideal: 700)
            }
            .horizontalScrollBar()
            .frame(minHeight: 80)
            .onChange(of: model.chemblSelection) { _ in model.showChEMBLSelection() }
            if !model.chemblActivities.isEmpty {
                Text("Bioactivities (highest pChEMBL first)").font(.headline)
                Table(model.chemblActivities) {
                    TableColumn("Target") { a in
                        Text(a.target_pref_name ?? "").textSelection(.enabled).help(a.target_pref_name ?? "")
                    }.width(min: 220, ideal: 320)
                    TableColumn("Organism") { Text($0.target_organism ?? "").help($0.target_organism ?? "") }
                        .width(min: 120, ideal: 170)
                    TableColumn("Type") { Text($0.standard_type ?? "") }.width(min: 60, ideal: 80)
                    TableColumn("Value") {
                        Text([$0.standard_relation, $0.standard_value, $0.standard_units].compactMap { $0 }.joined(separator: " "))
                            .monospacedDigit()
                    }.width(min: 100, ideal: 140)
                    TableColumn("pChEMBL") { Text($0.pchembl_value ?? "").monospacedDigit() }.width(min: 60, ideal: 70)
                }
                .horizontalScrollBar()
                .frame(minHeight: 80)
            }
        case .unichem where !model.unichemSources.isEmpty:
            Table(model.unichemSources) {
                TableColumn("Source") { Text($0.longName ?? $0.shortName) }
                TableColumn("Compound ID") { s in
                    if let link = s.url, let url = URL(string: link) {
                        Link(s.compoundId, destination: url)
                    } else {
                        Text(s.compoundId).textSelection(.enabled)
                    }
                }
            }
            .frame(minHeight: 100)
        case .pdb where !model.pdbEntries.isEmpty:
            Table(model.pdbEntries, selection: $model.pdbSelection) {
                TableColumn("ID", value: \.id).width(50)
                TableColumn("Title", value: \.title)
                TableColumn("Method", value: \.method).width(110)
                TableColumn("Resolution", value: \.resolution).width(80)
                TableColumn("Released", value: \.released).width(85)
            }
            .frame(minHeight: 100)
            .onChange(of: model.pdbSelection) { _ in model.showPDBSelection() }
        case .cir where !model.names.isEmpty:
            Text("Names and identifiers").font(.headline)
            List(model.names, id: \.self) { Text($0).textSelection(.enabled) }.frame(minHeight: 120)
        default:
            EmptyView()
        }
    }

    private var infoTable: some View {
        Table(model.info) {
            TableColumn("Property", value: \.label).width(110)
            TableColumn("Value") { row in Text(row.value).textSelection(.enabled).lineLimit(3) }
        }
        .frame(minHeight: 80)
        .contextMenu(forSelectionType: InfoRow.ID.self) { ids in
            if let id = ids.first, let row = model.info.first(where: { $0.id == id }) {
                Button("Copy \(row.label)") { model.copy(row.value) }
            }
        }
    }
}

final class SeekerTabController: SwiftUITabController {
    override func makeView() -> AnyView { AnyView(SeekerView()) }
}
