//
//  MoleculeViews.swift
//  iBabel
//
//  Web-based molecule display: 3D (bundled 3Dmol.js) and 2D (SVG from obabel).
//

import SwiftUI
import WebKit

/// Shows an HTML string; relative URLs resolve against the bundle's Resources (ibabel://app/).
struct HTMLView: NSViewRepresentable {
    var html: String

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(BundleSchemeHandler(), forURLScheme: BundleSchemeHandler.scheme)
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastHTML != html {
            context.coordinator.lastHTML = html
            webView.loadHTMLString(html, baseURL: URL(string: "\(BundleSchemeHandler.scheme)://app/"))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var lastHTML = "" }
}

enum MoleculeHTML {

    private static func jsString(_ s: String) -> String {
        let data = try? JSONSerialization.data(withJSONObject: [s])
        let json = data.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
        return String(json.dropFirst().dropLast())     // strip the array brackets
    }

    /// A 3Dmol page for `data` in `format` (sdf, mol2, pdb, cif, xyz...).
    static func viewer3D(_ data: String, format: String, style: String = "stick") -> String {
        let styleJS: String
        switch style {
        case "cartoon": styleJS = "{cartoon:{color:'spectrum'}, stick:{radius:0.15}}"
        case "sphere": styleJS = "{sphere:{}}"
        case "line": styleJS = "{line:{}}"
        default: styleJS = "{stick:{}}"
        }
        return """
        <!doctype html><html><head><meta charset="utf-8">
        <style>html,body{margin:0;height:100%;background:transparent}#v{width:100%;height:100%;position:relative}</style>
        <script src="3Dmol-min.js"></script></head><body><div id="v"></div>
        <script>
          var viewer = $3Dmol.createViewer(document.getElementById('v'), {backgroundColor:'white'});
          viewer.addModel(\(jsString(data)), \(jsString(format)));
          viewer.setStyle({}, \(styleJS));
          viewer.zoomTo(); viewer.render();
        </script></body></html>
        """
    }

    /// Wraps an SVG (or any HTML fragment) so it scales to fit.
    static func fitted(_ fragment: String) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8">
        <style>html,body{margin:0;height:100%;background:white;display:flex;align-items:center;justify-content:center}
        svg,img{max-width:100%;max-height:100%;width:100%;height:100%}</style></head>
        <body>\(fragment)</body></html>
        """
    }

    static func image(url: URL) -> String { image(urls: [url]) }

    /// An image that falls back to the next URL if one fails to load, and finally to a message
    /// instead of a broken-image box.
    static func image(urls: [URL]) -> String {
        guard let first = urls.first else { return message("No image available") }
        let rest = urls.dropFirst().map { "\"\($0.absoluteString)\"" }.joined(separator: ",")
        return """
        <!doctype html><html><head><meta charset="utf-8">
        <style>html,body{margin:0;height:100%;background:white;display:flex;align-items:center;justify-content:center}
        img{max-width:100%;max-height:100%;width:100%;height:100%;object-fit:contain}
        p{font:13px -apple-system;color:#888}</style></head>
        <body><img id="i" src="\(first.absoluteString)">
        <script>
          var next = [\(rest)];
          document.getElementById('i').onerror = function () {
            if (next.length) { this.src = next.shift(); }
            else { document.body.innerHTML = '<p>No image available</p>'; }
          };
        </script></body></html>
        """
    }

    static func message(_ text: String) -> String {
        fitted("<p style=\"font:13px -apple-system;color:#888\">\(text.replacingOccurrences(of: "<", with: "&lt;"))</p>")
    }
}

/// Depiction helpers backed by obabel.
enum Depiction {
    /// SVG for a SMILES string (optionally highlighting a SMARTS match).
    static func svg(smiles: String, highlight: String? = nil) async throws -> String {
        var args = ["-:" + smiles, "-osvg", "-xC", "-xd"]
        if let highlight, !highlight.isEmpty { args += ["--highlight", "\(highlight) red"] }
        return try await OpenBabel.runChecked(args).output
    }

    /// SVG for record `index` (1-based) of a file.
    static func svg(file: URL, index: Int, inputFormat: String? = nil, highlight: String? = nil) async throws -> String {
        var args: [String] = []
        if let inputFormat { args.append("-i" + inputFormat) }
        args += [file.path, "-f", "\(index)", "-l", "\(index)", "-osvg", "-xC"]
        if let highlight, !highlight.isEmpty { args += ["--highlight", "\(highlight) red"] }
        return try await OpenBabel.runChecked(args).output
    }

    /// SD text with 3D coordinates for record `index` of a file (generating them if needed).
    static func sdf3D(file: URL, index: Int, inputFormat: String? = nil, generate: Bool) async throws -> String {
        var args: [String] = []
        if let inputFormat { args.append("-i" + inputFormat) }
        args += [file.path, "-f", "\(index)", "-l", "\(index)", "-osdf"]
        if generate { args += ["-h", "--gen3d"] }
        return try await OpenBabel.runChecked(args).output
    }

    static func sdf3D(smiles: String) async throws -> String {
        try await OpenBabel.runChecked(["-:" + smiles, "-osdf", "-h", "--gen3d"]).output
    }

    /// True when an SD/MOL block has any non-zero z coordinate.
    static func has3DCoordinates(_ sdf: String) -> Bool {
        let lines = sdf.components(separatedBy: "\n")
        guard lines.count > 4 else { return false }
        let counts = lines[3]
        let atomCount = Int(counts.prefix(3).trimmingCharacters(in: .whitespaces)) ?? 0
        for line in lines.dropFirst(4).prefix(atomCount) {
            let fields = line.split(separator: " ")
            if fields.count > 2, let z = Double(fields[2]), abs(z) > 0.0001 { return true }
        }
        return false
    }
}
