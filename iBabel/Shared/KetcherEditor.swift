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

    fileprivate func editorDidInitialise() {
        isReady = true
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
        controller.webView = webView
        webView.load(URLRequest(url: URL(string: "\(BundleSchemeHandler.scheme)://app/ketcher/index.html")!))
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKScriptMessageHandler {
        let controller: KetcherController
        init(controller: KetcherController) { self.controller = controller }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            Task { @MainActor in
                if !controller.isReady { controller.editorDidInitialise() }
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
