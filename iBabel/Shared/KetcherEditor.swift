//
//  KetcherEditor.swift
//  iBabel
//
//  Hosts the bundled Ketcher structure editor in a WKWebView and bridges it to Swift.
//  Files are served through a custom URL scheme so the editor's chunks, worker and
//  WebAssembly load exactly as they would from a web server.
//

import SwiftUI
import WebKit
import UniformTypeIdentifiers

/// Talks to a Ketcher instance. Owned by a view model; the view registers its web view here.
@MainActor
final class KetcherController: ObservableObject {
    @Published private(set) var isReady = false
    fileprivate weak var webView: WKWebView?
    private var pendingMolecule: String?

    /// Called when a new editor web view starts loading; structures sent before it is
    /// ready are queued and applied once it initialises.
    fileprivate func editorWillLoad(_ webView: WKWebView) {
        self.webView = webView
        if isReady { isReady = false }
    }

    fileprivate func editorDidInitialise() {
        isReady = true
        #if DEBUG
        if ProcessInfo.processInfo.environment["IBABEL_TEST_KETCHER"] == "1" {
            Task {
                do {
                    try await setMolecule("CC(=O)Oc1ccccc1C(=O)O")
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    let smi = try await smiles()
                    let sma = try await smarts()
                    let mol = try await molfile()
                    NSLog("[KetcherTest] smiles=%@ smarts=%@ molfileLines=%d", smi, sma, mol.components(separatedBy: "\n").count)
                } catch { NSLog("[KetcherTest] error %@", String(describing: error)) }
            }
        }
        #endif
        if let pending = pendingMolecule {
            pendingMolecule = nil
            Task { try? await setMolecule(pending) }
        }
    }

    private func call(_ js: String) async throws -> String {
        guard let webView, isReady else { throw KetcherError.notReady }
        let result = try await webView.callAsyncJavaScript(js, arguments: [:], contentWorld: .page)
        return (result as? String) ?? ""
    }

    func smiles() async throws -> String { try await call("return await window.ketcher.getSmiles();") }
    func smarts() async throws -> String { try await call("return await window.ketcher.getSmarts();") }
    func molfile() async throws -> String { try await call("return await window.ketcher.getMolfile();") }

    /// Loads SMILES, a molfile or any format Ketcher understands. Queued until the editor is ready.
    func setMolecule(_ structure: String) async throws {
        guard isReady, let webView else { pendingMolecule = structure; return }
        _ = try await webView.callAsyncJavaScript("await window.ketcher.setMolecule(s); return '';",
                                                  arguments: ["s": structure], contentWorld: .page)
    }

    func clear() async throws { try await setMolecule("") }
}

enum KetcherError: LocalizedError {
    case notReady
    var errorDescription: String? { "The structure editor is still loading." }
}

/// SwiftUI view showing the editor.
struct KetcherEditorView: NSViewRepresentable {
    @ObservedObject var controller: KetcherController

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(BundleSchemeHandler(), forURLScheme: BundleSchemeHandler.scheme)
        let content = WKUserContentController()
        content.add(context.coordinator, name: "ketcherReady")
        #if DEBUG
        content.add(context.coordinator, name: "jsLog")
        content.addUserScript(WKUserScript(source: """
            window.addEventListener('error', function (e) { window.webkit.messageHandlers.jsLog.postMessage('error: ' + e.message + ' @ ' + e.filename + ':' + e.lineno); });
            window.addEventListener('unhandledrejection', function (e) { window.webkit.messageHandlers.jsLog.postMessage('rejection: ' + e.reason); });
            setInterval(function(){ window.webkit.messageHandlers.jsLog.postMessage('poll ketcher=' + (typeof window.ketcher)); }, 2000);
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        #endif
        // Ketcher posts {eventType: 'init'} once window.ketcher exists; poll as a fallback.
        let script = """
        (function () {
          function ready() { window.webkit.messageHandlers.ketcherReady.postMessage('init'); }
          window.addEventListener('message', function (e) {
            if (e.data && e.data.eventType === 'init') { ready(); }
          });
          var tries = 0;
          var timer = setInterval(function () {
            tries++;
            if (window.ketcher) { clearInterval(timer); ready(); }
            if (tries > 600) { clearInterval(timer); }
          }, 100);
        })();
        """
        content.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController = content
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        #if DEBUG
        if #available(macOS 13.3, *) { webView.isInspectable = true }
        #endif
        controller.editorWillLoad(webView)
        webView.load(URLRequest(url: URL(string: "\(BundleSchemeHandler.scheme)://app/ketcher/index.html")!))
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKScriptMessageHandler {
        let controller: KetcherController
        init(controller: KetcherController) { self.controller = controller }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            #if DEBUG
            if message.name == "jsLog" { NSLog("[Ketcher] %@", String(describing: message.body)); return }
            #endif
            Task { @MainActor in
                guard !controller.isReady, message.webView === controller.webView else { return }
                controller.editorDidInitialise()
            }
        }
    }
}

/// Serves files from the app bundle's Web folder at `ibabel://app/<path>`.
final class BundleSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "ibabel"

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              let resources = Bundle.main.resourceURL?.appendingPathComponent("Web", isDirectory: true) else {
            urlSchemeTask.didFailWithError(URLError(.badURL)); return
        }
        let relative = url.path.hasPrefix("/") ? String(url.path.dropFirst()) : url.path
        let fileURL = resources.appendingPathComponent(relative).standardizedFileURL
        // Never serve anything outside the bundle's Web folder.
        guard fileURL.path.hasPrefix(resources.standardizedFileURL.path),
              let data = try? Data(contentsOf: fileURL) else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist)); return
        }
        let mime = UTType(filenameExtension: fileURL.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": mime,
                                                      "Content-Length": "\(data.count)",
                                                      "Access-Control-Allow-Origin": "*"])!
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
}
