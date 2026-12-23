//
//  RecordTable.swift
//  iBabel
//
//  The Viewer's record table and the sheet for choosing SD data fields. The table is an
//  NSTableView because SwiftUI's Table can't have columns chosen at run time, or columns
//  that can be dragged into a new order, on macOS 13.
//

import SwiftUI

/// A column of the record table: a built-in one, or an SD data field.
enum RecordColumn: Hashable {
    case edited, number, name, smiles, file
    case field(String)

    static let builtIn: [RecordColumn] = [.edited, .number, .name, .smiles, .file]

    var title: String {
        switch self {
        case .edited: return "✎"
        case .number: return "#"
        case .name: return "Name"
        case .smiles: return "SMILES"
        case .file: return "File"
        case .field(let name):
            // Tell a data field called "Name" or "SMILES" apart from the built-in column.
            return Self.builtIn.contains { $0.title == name } ? name + " (field)" : name
        }
    }

    var fieldName: String? { if case .field(let n) = self { return n } else { return nil } }

    /// Identifier for AppKit; the prefix keeps a data field called "Name" apart from Name.
    var key: String { fieldName.map { "field:" + $0 } ?? title }

    init?(key: String) {
        if key.hasPrefix("field:") { self = .field(String(key.dropFirst(6))) }
        else if let c = Self.builtIn.first(where: { $0.title == key }) { self = c }
        else { return nil }
    }

    /// `order` with exactly `fields` as its data columns. Columns already there stay where the
    /// user put them; new ones go after the last data column, or after Name if there are none.
    static func order(_ order: [RecordColumn], showing fields: [String]) -> [RecordColumn] {
        var out = order.filter { $0.fieldName.map(fields.contains) ?? true }
        let new = fields.map(RecordColumn.field).filter { !out.contains($0) }
        let after = out.lastIndex { $0.fieldName != nil } ?? out.firstIndex(of: .name) ?? out.count - 1
        out.insert(contentsOf: new, at: after + 1)
        return out
    }
}

struct RecordSort: Equatable {
    var column: RecordColumn
    var ascending: Bool
}

struct RecordTable: NSViewRepresentable {
    @ObservedObject var model: ViewerViewModel

    func makeCoordinator() -> Coordinator { Coordinator(model) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = NSTableView()
        table.style = .fullWidth
        table.rowHeight = 24
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = true
        table.allowsColumnReordering = true
        table.allowsColumnResizing = true
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.setAccessibilityLabel("Records")
        let c = context.coordinator
        table.dataSource = c
        table.delegate = c
        table.target = c
        table.doubleAction = #selector(Coordinator.doubleClicked(_:))
        let menu = NSMenu()
        menu.delegate = c
        menu.autoenablesItems = false
        table.menu = menu
        c.table = table

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasHorizontalScroller = true
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = false
        scroll.scrollerStyle = .legacy
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) { context.coordinator.sync() }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        let model: ViewerViewModel
        weak var table: NSTableView?
        private var rows: [MoleculeRecord] = []
        private var version = -1
        private var selection = Set<MoleculeRecord.ID>()
        private var isSyncing = false

        init(_ model: ViewerViewModel) { self.model = model }

        /// Brings the table in line with the model, touching only what changed.
        func sync() {
            guard let table, !isSyncing else { return }
            isSyncing = true
            defer { isSyncing = false }
            // AppKit puts back the system's overlay style, which covers the last row.
            if let scroll = table.enclosingScrollView, scroll.scrollerStyle != .legacy { scroll.scrollerStyle = .legacy }
            syncColumns(table)
            let descriptors = model.sort.map { [NSSortDescriptor(key: $0.column.key, ascending: $0.ascending)] } ?? []
            if table.sortDescriptors != descriptors { table.sortDescriptors = descriptors }
            let reload = version != model.shownVersion
            if reload {
                rows = model.shown
                version = model.shownVersion
                table.reloadData()
            }
            if reload || selection != model.selection {
                let moved = selection != model.selection
                selection = model.selection
                var indexes = IndexSet()
                if !selection.isEmpty {
                    for (i, r) in rows.enumerated() where selection.contains(r.id) { indexes.insert(i) }
                }
                table.selectRowIndexes(indexes, byExtendingSelection: false)
                if moved, let first = indexes.first { table.scrollRowToVisible(first) }
            }
        }

        private func syncColumns(_ table: NSTableView) {
            let wanted = model.columns
            guard table.tableColumns.map(\.identifier.rawValue) != wanted.map(\.key) else { return }
            let keys = Set(wanted.map(\.key))
            for c in table.tableColumns where !keys.contains(c.identifier.rawValue) { table.removeTableColumn(c) }
            for (i, column) in wanted.enumerated() {
                let id = NSUserInterfaceItemIdentifier(column.key)
                if table.column(withIdentifier: id) < 0 { table.addTableColumn(makeColumn(column, id)) }
                let at = table.column(withIdentifier: id)
                if at != i { table.moveColumn(at, toColumn: i) }
            }
        }

        private func makeColumn(_ column: RecordColumn, _ id: NSUserInterfaceItemIdentifier) -> NSTableColumn {
            let c = NSTableColumn(identifier: id)
            c.title = column.title
            c.sortDescriptorPrototype = NSSortDescriptor(key: column.key, ascending: true)
            c.headerToolTip = "\(column == .edited ? "Edited in Ketcher" : column.title)\nClick to sort, drag to move"
            c.minWidth = 40
            switch column {
            case .edited: c.minWidth = 24; c.width = 28
            case .number: c.width = 60
            case .name: c.width = 140
            case .smiles: c.width = 700
            case .file: c.width = 120
            case .field(let name):
                // Wide enough for the name and the first values, within reason.
                let longest = model.records.prefix(50).map { model.value(name, of: $0).count }.max() ?? 0
                c.width = CGFloat(min(240, max(70, max(longest * 8, column.title.count * 8 + 24))))
            }
            return c
        }

        // MARK: Rows

        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

        private func text(_ column: RecordColumn, _ r: MoleculeRecord) -> String {
            switch column {
            case .edited: return r.editMark
            case .number: return String(r.fileIndex)
            case .name: return r.name
            case .smiles: return r.smiles
            case .file: return r.source.lastPathComponent
            case .field(let name): return model.value(name, of: r)
            }
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let tableColumn, rows.indices.contains(row),
                  let column = RecordColumn(key: tableColumn.identifier.rawValue) else { return nil }
            let cell = tableView.makeView(withIdentifier: tableColumn.identifier, owner: nil) as? NSTableCellView
                ?? makeCell(column, tableColumn.identifier)
            let value = text(column, rows[row])
            cell.textField?.stringValue = value.contains("\n") ? value.replacingOccurrences(of: "\n", with: " ") : value
            cell.toolTip = column == .edited ? (value.isEmpty ? nil : "Edited in Ketcher") : (value.isEmpty ? nil : value)
            return cell
        }

        private func makeCell(_ column: RecordColumn, _ id: NSUserInterfaceItemIdentifier) -> NSTableCellView {
            let cell = NSTableCellView()
            cell.identifier = id
            let label = NSTextField(labelWithString: "")
            label.lineBreakMode = .byTruncatingTail
            label.maximumNumberOfLines = 1
            let size = NSFont.systemFontSize
            switch column {
            case .smiles: label.font = .monospacedSystemFont(ofSize: size, weight: .regular)
            case .edited: label.textColor = .systemOrange
            default: label.font = .monospacedDigitSystemFont(ofSize: size, weight: .regular)
            }
            label.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(label)
            cell.textField = label
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            return cell
        }

        // MARK: User actions

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isSyncing, let table else { return }
            selection = Set(table.selectedRowIndexes.compactMap { rows.indices.contains($0) ? rows[$0].id : nil })
            model.selection = selection
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard !isSyncing, let d = tableView.sortDescriptors.first,
                  let column = d.key.flatMap(RecordColumn.init(key:)) else { return }
            model.sort = RecordSort(column: column, ascending: d.ascending)
        }

        func tableViewColumnDidMove(_ notification: Notification) {
            guard !isSyncing, let table else { return }
            model.columns = table.tableColumns.compactMap { RecordColumn(key: $0.identifier.rawValue) }
        }

        @objc func doubleClicked(_ sender: NSTableView) {
            guard rows.indices.contains(sender.clickedRow) else { return }   // not the header
            model.edit(rows[sender.clickedRow].id)
        }

        // MARK: Context menu

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let table, rows.indices.contains(table.clickedRow) else { return }
            let clicked = rows[table.clickedRow]
            // As in the Finder: a click inside the selection acts on all of it.
            let ids = selection.contains(clicked.id) ? selection : [clicked.id]
            func add(_ title: String, enabled: Bool = true, _ action: @escaping () -> Void) {
                let item = NSMenuItem(title: title, action: #selector(runMenuItem(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = action
                item.isEnabled = enabled
                menu.addItem(item)
            }
            let model = self.model
            add("Edit in Ketcher", enabled: ids.count == 1) { model.edit(ids.first) }
            add("Revert to original", enabled: model.records.contains { ids.contains($0.id) && $0.isEdited }) {
                model.revertEdits(ids)
            }
            if table.clickedColumn >= 0, let column = RecordColumn(key: table.tableColumns[table.clickedColumn].identifier.rawValue),
               column != .edited {
                let value = text(column, clicked)
                add("Copy \(column.title)", enabled: !value.isEmpty) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(value, forType: .string)
                }
            }
            menu.addItem(.separator())
            add("Remove from list") { model.selection = ids; model.removeSelected() }
        }

        @objc private func runMenuItem(_ item: NSMenuItem) { (item.representedObject as? () -> Void)?() }
    }
}

/// The checkbox list of an SD file's data fields.
struct FieldPickerView: View {
    let title: String
    let fields: [SDFieldSummary]
    let recordCount: Int
    let current: [String]                      // fields that are columns now
    let apply: ([String]) -> Void
    let cancel: () -> Void
    @State private var chosen: Set<String>
    @State private var search = ""

    init(title: String, fields: [SDFieldSummary], recordCount: Int, current: [String],
         apply: @escaping ([String]) -> Void, cancel: @escaping () -> Void) {
        self.title = title
        self.fields = fields
        self.recordCount = recordCount
        self.current = current
        self.apply = apply
        self.cancel = cancel
        _chosen = State(initialValue: Set(current))
    }

    private var listed: [SDFieldSummary] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? fields : fields.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            Text("Tick the data fields to show as columns in the table. Drag a column's name to move it.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Select all") { chosen.formUnion(listed.map(\.name)) }
                Button("Select none") { chosen.subtract(listed.map(\.name)) }
                Spacer()
                TextField("Search fields", text: $search).textFieldStyle(.roundedBorder).frame(width: 180)
            }
            List(listed) { f in
                Toggle(isOn: Binding(get: { chosen.contains(f.name) },
                                     set: { if $0 { chosen.insert(f.name) } else { chosen.remove(f.name) } })) {
                    HStack {
                        Text(f.name).lineLimit(1).frame(width: 190, alignment: .leading)
                        Text(f.example.replacingOccurrences(of: "\n", with: " "))
                            .foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(f.filled == recordCount ? "all records" : "\(f.filled.formatted()) record\(f.filled == 1 ? "" : "s")")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .contentShape(Rectangle())
                }
                .toggleStyle(.checkbox)
                .help(f.example.isEmpty ? f.name : "\(f.name), for example: \(f.example.prefix(300))")
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            HStack {
                Text("\(chosen.count) of \(fields.count) selected").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(current.isEmpty ? "Don't import" : "Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button(current.isEmpty ? "Import" : "Update columns") {
                    apply(fields.map(\.name).filter(chosen.contains))
                }
                .keyboardShortcut(.defaultAction)
                .disabled(chosen == Set(current))
            }
        }
        .padding()
        .frame(width: 600, height: 460)
    }
}
