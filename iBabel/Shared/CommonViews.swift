//
//  CommonViews.swift
//  iBabel
//
//  Small SwiftUI building blocks shared by the tabs.
//

import SwiftUI

/// Running state and a log, shared by every tab's view model.
@MainActor
class TaskViewModel: ObservableObject {
    @Published var log = ""
    @Published var isRunning = false
    @Published var status = ""
    private var currentTask: Task<Void, Never>?
    /// Goes up when work is abandoned, so what it still reports is ignored.
    private var generation = 0

    func appendLog(_ text: String) {
        log += text.hasSuffix("\n") ? text : text + "\n"
    }

    /// Runs `work`, showing a spinner, logging errors and allowing cancellation.
    func perform(_ label: String, _ work: @escaping () async throws -> Void) {
        guard !isRunning else { return }
        isRunning = true
        status = label + "…"
        let started = generation
        currentTask = Task {
            do {
                try await work()
                guard started == generation else { return }
                if status == label + "…" { status = "" }
            } catch is CancellationError {
                guard started == generation else { return }
                status = "Cancelled"
            } catch {
                guard started == generation else { return }
                status = "Failed"
                appendLog("Error: " + error.localizedDescription)
            }
            isRunning = false
        }
    }

    func cancel() { currentTask?.cancel() }

    /// Cancels the work and forgets it, for when the page it belongs to has gone.
    func abandon() {
        currentTask?.cancel()
        currentTask = nil
        generation += 1
        isRunning = false
        status = ""
    }

    /// Runs obabel (or a sibling tool), logging the command line and any messages.
    @discardableResult
    /// With `tolerateFailure`, a non-zero exit that still produced output is logged as a warning
    /// (some Open Babel programs exit non-zero when only part of the input could be processed).
    func runLogged(_ args: [String], tool: String = "obabel", stdoutFile: URL? = nil,
                   stdin: Data? = nil, tolerateFailure: Bool = false) async throws -> ProcessResult {
        appendLog("$ " + OpenBabel.commandLine(args, tool: tool) + (stdoutFile.map { " > " + ShellQuoting.quote($0.path) } ?? ""))
        let result = try await OpenBabel.run(args, tool: tool, stdin: stdin, stdoutFile: stdoutFile)
        try Task.checkCancellation()
        let messages = result.errorOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !messages.isEmpty { appendLog(messages) }
        if result.crashed { throw ProcessRunnerError.crashed(command: tool, signal: result.status) }
        if !result.succeeded {
            let produced = !result.stdout.isEmpty ||
                (stdoutFile.flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } ?? 0) > 0
            if tolerateFailure && produced {
                appendLog("Warning: \(tool) exited with status \(result.status); the output may be incomplete.")
            } else {
                throw ProcessRunnerError.failed(command: tool, status: result.status, stderr: "")
            }
        }
        return result
    }
}

/// A labelled path field with a Choose… button.
struct FileField: View {
    let label: String
    @Binding var path: String
    var save = false
    var types: [String] = []
    var allowFolders = false
    var onChoose: ((URL) -> Void)? = nil

    var body: some View {
        HStack {
            Text(label).frame(width: 90, alignment: .trailing)
            TextField(save ? "Output file" : "Input file", text: $path)
                .textFieldStyle(.roundedBorder)
            Button("Choose…") {
                let url: URL?
                if save {
                    let current = URL(fileURLWithPath: path)
                    url = FilePanels.saveFile(suggestedName: path.isEmpty ? "" : current.lastPathComponent,
                                              directory: path.isEmpty ? nil : current.deletingLastPathComponent())
                } else {
                    url = FilePanels.chooseFile(types: types, allowFolders: allowFolders)
                }
                if let url { path = url.path; onChoose?(url) }
            }
        }
    }
}

/// Format popup built from the catalog ("" = autodetect).
struct FormatPicker: View {
    let label: String
    @Binding var code: String
    let input: Bool
    var available: Set<String>? = nil

    var body: some View {
        Picker(label, selection: $code) {
            Text(FormatCatalog.autodetectTitle).tag("")
            Divider()
            ForEach(input ? FormatCatalog.inputFormats : FormatCatalog.outputFormats, id: \.code) { f in
                let missing = available.map { !$0.isEmpty && !$0.contains(f.code) } ?? false
                Text(f.title + (missing ? "  (not in installed obabel)" : "")).tag(f.code)
            }
        }
    }
}

/// Monospaced, selectable log output.
struct LogView: View {
    let text: String

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(text.isEmpty ? " " : text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                    .id("log")
            }
            .background(Color(nsColor: .textBackgroundColor))
            .border(Color(nsColor: .separatorColor))
            .onChange(of: text) { _ in proxy.scrollTo("log", anchor: .bottom) }
        }
    }
}

/// Run / Cancel buttons with a spinner and status text.
struct RunBar: View {
    @ObservedObject var model: TaskViewModel
    var title = "Run"
    var showCommand: (() -> Void)? = nil
    /// False when the view shows its own Cancel button.
    var showsCancel = true
    /// Shown instead of the model's own status.
    var status: String? = nil
    let action: () -> Void

    var body: some View {
        HStack {
            if let showCommand { Button("Show command", action: showCommand) }
            Spacer()
            if model.isRunning { ProgressView().controlSize(.small) }
            Text(status ?? model.status).foregroundStyle(.secondary).lineLimit(1)
            if model.isRunning && showsCancel {
                Button("Cancel") { model.cancel() }
            }
            Button(title, action: action)
                .keyboardShortcut(.defaultAction)
                .disabled(model.isRunning)
        }
    }
}

/// Section header style used in option panes.
struct GroupHeader: View {
    let title: String
    var body: some View { Text(title).font(.headline).padding(.top, 4) }
}

/// Base class for the storyboard tab controllers: each subclass returns its SwiftUI view.
class SwiftUITabController: NSViewController {
    func makeView() -> AnyView { AnyView(EmptyView()) }
    override func loadView() {
        let hosting = NSHostingView(rootView: makeView())
        hosting.frame = NSRect(x: 0, y: 0, width: 1100, height: 760)
        view = hosting
    }
}

// MARK: - Table horizontal scrolling

/// Finds the NSTableView behind a SwiftUI `Table` and gives it an always-visible horizontal
/// scroll bar; columns keep their widths instead of being squeezed to fit the pane.
private struct TableScrollConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { ProbeView() }
    func updateNSView(_ nsView: NSView, context: Context) { (nsView as? ProbeView)?.configureSoon() }

    final class ProbeView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            configureSoon()
        }

        func configureSoon() {
            DispatchQueue.main.async { [weak self] in self?.configure() }
        }

        private func configure() {
            // The probe sits (zero-sized) at the centre of the table it is attached to, so pick
            // the table whose scroll view contains the probe — not just any table nearby.
            guard let window, let root = window.contentView else { return }
            let probePoint = convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil)
            let candidates = Self.allTables(in: root).compactMap { t -> (NSTableView, NSScrollView)? in
                guard let scroll = t.enclosingScrollView, !scroll.isHiddenOrHasHiddenAncestor else { return nil }
                return scroll.convert(scroll.bounds, to: nil).insetBy(dx: -2, dy: -2).contains(probePoint) ? (t, scroll) : nil
            }
            // Innermost (smallest) match wins.
            guard let (table, scroll) = candidates.min(by: {
                $0.1.frame.width * $0.1.frame.height < $1.1.frame.width * $1.1.frame.height
            }) else { return }
            table.columnAutoresizingStyle = .noColumnAutoresizing
            scroll.hasHorizontalScroller = true
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = false
            scroll.scrollerStyle = .legacy
            #if DEBUG
            let docWidth = scroll.documentView?.frame.width ?? 0
            NSLog("[TableScroll] columns=%@ contentWidth=%.0f visibleWidth=%.0f horizontalScroller=%@",
                  table.tableColumns.map(\.title).joined(separator: ","), docWidth,
                  scroll.contentView.bounds.width, scroll.horizontalScroller?.isHidden == false ? "visible" : "hidden")
            if ProcessInfo.processInfo.environment["IBABEL_SCROLL_RIGHT"] == "1" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    let smilesX = table.tableColumns.firstIndex { $0.title == "SMILES" }.map { table.rect(ofColumn: $0).minX } ?? 0
                    let x = min(max(0, smilesX - 20), max(0, docWidth - scroll.contentView.bounds.width))
                    scroll.contentView.scroll(to: NSPoint(x: x, y: scroll.contentView.bounds.origin.y))
                    scroll.reflectScrolledClipView(scroll.contentView)
                }
            }
            #endif
        }

        static func allTables(in view: NSView) -> [NSTableView] {
            var out: [NSTableView] = []
            if let t = view as? NSTableView { out.append(t) }
            for sub in view.subviews { out += allTables(in: sub) }
            return out
        }

        static func findTable(in view: NSView) -> NSTableView? {
            if let t = view as? NSTableView { return t }
            for sub in view.subviews { if let t = findTable(in: sub) { return t } }
            return nil
        }
    }
}

extension View {
    /// Fills the page from the top: content too tall for the window is cut off at the bottom
    /// instead of pushing its title out of sight at the top.
    func pinnedToTop() -> some View {
        frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Shows a horizontal scroll bar on a `Table` so wide columns (e.g. SMILES) can be scrolled into view.
    func horizontalScrollBar() -> some View {
        background(TableScrollConfigurator().frame(width: 0, height: 0))
    }
}

/// A selectable SMILES cell whose tooltip shows the whole string.
struct SmilesCell: View {
    let smiles: String
    var body: some View {
        Text(smiles)
            .font(.system(.body, design: .monospaced))
            .lineLimit(1)
            .textSelection(.enabled)
            .help(smiles)
    }
}

/// Passes on a progress value at most every `interval` seconds, from any thread.
final class Throttle: @unchecked Sendable {
    private let lock = NSLock()
    private var last = Date.distantPast
    private let interval: TimeInterval
    private let body: @Sendable (Double) -> Void

    init(every interval: TimeInterval = 0.2, _ body: @escaping @Sendable (Double) -> Void) {
        self.interval = interval
        self.body = body
    }

    func report(_ value: Double) {
        lock.lock()
        let now = Date()
        let due = now.timeIntervalSince(last) >= interval || value >= 1
        if due { last = now }
        lock.unlock()
        if due { body(value) }
    }
}
