//
//  UIHelpers.swift
//  iBabel
//
//  Shared open/save panels, alerts and small AppKit conveniences.
//

import Cocoa
import UniformTypeIdentifiers

@MainActor
enum FilePanels {

    /// Asks for an existing file. `types` are file extensions; empty means any file.
    static func chooseFile(title: String = "Choose input file", types: [String] = [],
                           allowFolders: Bool = false) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = true
        panel.canChooseDirectories = allowFolders
        panel.allowsMultipleSelection = false
        let utis = types.compactMap { UTType(filenameExtension: $0) }
        if !utis.isEmpty { panel.allowedContentTypes = utis }
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Asks where to save a file, suggesting `suggestedName` in `directory`.
    static func saveFile(title: String = "Choose output file", suggestedName: String = "",
                         directory: URL? = nil) -> URL? {
        let panel = NSSavePanel()
        panel.title = title
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = suggestedName
        if let directory { panel.directoryURL = directory }
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func chooseFolder(title: String = "Choose folder") -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }
}

@MainActor
enum Alerts {
    static func show(_ message: String, info: String = "", style: NSAlert.Style = .warning) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = info
        alert.alertStyle = style
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    /// Asks a question with `button` and Cancel; returns true for `button`.
    static func confirm(_ message: String, info: String = "", button: String = "OK") -> Bool {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = info
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    static func show(error: Error) {
        show("Something went wrong", info: error.localizedDescription)
    }

    /// Warns when obabel can't be found; returns true if it is available.
    @discardableResult
    static func requireObabel() -> Bool {
        if OpenBabel.isConfigured { return true }
        show("Open Babel was not found",
             info: "Set the path to obabel in iBabel ▸ Preferences. You can find it by typing `which obabel` in Terminal.")
        return false
    }
}

extension NSPopUpButton {
    /// Replaces the items, keeping the current selection if it is still present.
    func setItems(_ titles: [String], select: String? = nil) {
        let previous = select ?? titleOfSelectedItem
        removeAllItems()
        addItems(withTitles: titles)
        if let previous, itemTitles.contains(previous) { selectItem(withTitle: previous) } else { selectItem(at: 0) }
    }
}

extension NSButton {
    var isOn: Bool {
        get { state == .on }
        set { state = newValue ? .on : .off }
    }
}

extension NSTextField {
    var trimmed: String { stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension NSTextView {
    /// Appends text and scrolls to the end.
    func appendLog(_ text: String) {
        let line = text.hasSuffix("\n") ? text : text + "\n"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular),
            .foregroundColor: NSColor.textColor,
        ]
        textStorage?.append(NSAttributedString(string: line, attributes: attrs))
        scrollToEndOfDocument(nil)
    }

    func setLog(_ text: String) {
        string = ""
        appendLog(text)
    }
}

extension URL {
    /// Replaces or adds a path extension (on the file name only, not folders).
    func withExtension(_ ext: String) -> URL {
        deletingPathExtension().appendingPathExtension(ext)
    }
}

/// Temporary working files for depictions, editor pages and so on.
enum TempFiles {
    static let folder: URL = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("iBabel", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    static func url(_ name: String) -> URL { folder.appendingPathComponent(name) }
}
