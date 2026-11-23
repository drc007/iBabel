//
//  PrefsViewController.swift
//  iBabel
//
//  Settings: where to find Open Babel.
//

import SwiftUI

@MainActor
final class SettingsModel: ObservableObject {
    @Published var path = OpenBabel.obabelURL?.path ?? OpenBabel.savedPath ?? ""
    @Published var version = ""
    @Published var message = ""
    @Published var toolsFound: [String] = []

    static let tools = ["obprop", "obrms", "obrotate", "obspectrophore", "obsym", "obtautomer", "obthermo", "obprobe"]

    /// Checks the path; saves it only when `save` is true (Choose, Detect, Done), not when the
    /// window merely opens.
    func check(save: Bool = true) async {
        await OpenBabel.clearCache()
        let p = path.trimmingCharacters(in: .whitespaces)
        guard FileManager.default.isExecutableFile(atPath: p) else {
            version = ""; toolsFound = []
            message = p.isEmpty ? "No path set." : "No executable at that path."
            return
        }
        if save { UserDefaults.standard.set(p, forKey: OpenBabel.pathDefaultsKey) }
        version = await OpenBabel.version() ?? "Could not run obabel -V"
        let dir = URL(fileURLWithPath: p).deletingLastPathComponent()
        toolsFound = Self.tools.filter { FileManager.default.isExecutableFile(atPath: dir.appendingPathComponent($0).path) }
        message = save ? "Saved." : ""
    }

    func detect() async {
        if let found = OpenBabel.detectPath() {
            path = found
            await check()
        } else {
            message = "obabel was not found in the usual places (conda, Homebrew, /usr/local)."
        }
    }
}

struct SettingsView: View {
    @StateObject private var model = SettingsModel()
    var close: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Open Babel").font(.headline)
            HStack {
                TextField("/path/to/obabel", text: $model.path).textFieldStyle(.roundedBorder)
                Button("Choose…") {
                    if let url = FilePanels.chooseFile(title: "Choose the obabel program") {
                        model.path = url.path
                        Task { await model.check() }
                    }
                }
                Button("Detect") { Task { await model.detect() } }
            }
            if !model.version.isEmpty {
                Label(model.version, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Text("Other programs found: " + (model.toolsFound.isEmpty ? "none" : model.toolsFound.joined(separator: ", ")))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(model.message).font(.caption).foregroundStyle(.secondary)
            Text("Install with `conda install -c conda-forge openbabel` or `brew install open-babel`. Type `which obabel` in Terminal to find the path.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Done") { Task { await model.check(); close() } }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
        .task { await model.check(save: false) }
    }
}

/// Storyboard scene for the Settings window.
final class PrefsViewController: NSViewController {
    override func loadView() {
        let hosting = NSHostingView(rootView: SettingsView(close: { [weak self] in self?.view.window?.close() }))
        hosting.frame = NSRect(x: 0, y: 0, width: 560, height: 280)
        view = hosting
    }
}
