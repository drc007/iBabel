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

    /// A 3Dmol close-up of one ligand copy: the ligand as thick sticks, every residue with an atom
    /// within 4 Å as thin sticks, polar contacts dashed, and the rest of the chain as a faint cartoon.
    static func bindingSite(_ data: String, format: String, ligand: String, chain: String, residue: Int) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8">
        <style>html,body{margin:0;height:100%;background:white;font:12px -apple-system}
        #v{width:100%;height:100%;position:relative}
        #o{position:absolute;left:8px;top:8px;z-index:10;background:rgba(255,255,255,.85);padding:4px 8px;border-radius:6px}
        #o label{margin-right:10px}</style>
        <script src="3Dmol-min.js"></script></head><body><div id="v"></div>
        <div id="o"><label><input type="checkbox" id="labels" checked> Residue names</label><label><input type="checkbox" id="contacts" checked> Polar contacts</label><label><input type="checkbox" id="cartoon" checked> Cartoon</label></div>
        <script>
          var viewer = $3Dmol.createViewer(document.getElementById('v'), {backgroundColor:'white'});
          viewer.addModel(\(jsString(data)), \(jsString(format)));
          var lig = {resn:\(jsString(ligand)), chain:\(jsString(chain)), resi:\(residue)};
          var ligAtoms = viewer.selectedAtoms(lig);
          var water = ['HOH','DOD','WAT'];
          var near = {and:[{within:{distance:4, sel:lig}, byres:true}, {not:lig}, {not:{resn:water}}]};
          var nearAtoms = viewer.selectedAtoms(near);
          var on = function (id) { return document.getElementById(id).checked; };
          var polar = function (a) { return a.elem === 'N' || a.elem === 'O'; };
          // Two atoms bound to the same metal (heme N and its histidine) are close but not in polar contact.
          var nonmetals = ['H','D','B','C','N','O','F','SI','P','S','CL','SE','BR','I'];
          var metals = ligAtoms.concat(nearAtoms).filter(function (a) { return nonmetals.indexOf(a.elem.toUpperCase()) < 0; });
          var dist = function (a, b) { return Math.hypot(a.x-b.x, a.y-b.y, a.z-b.z); };
          var shareMetal = function (a, b) { return metals.some(function (m) { return dist(a,m) < 2.8 && dist(b,m) < 2.8; }); };
          function draw() {
            viewer.removeAllLabels(); viewer.removeAllShapes();
            viewer.setStyle({}, {});
            if (on('cartoon')) viewer.setStyle({hetflag:false}, {cartoon:{color:'#b9c6d6', opacity:0.45}});
            viewer.addStyle(near, {stick:{radius:0.12, colorscheme:'whiteCarbon'}});
            // Single atoms (metals, ions) have no bonds to draw as sticks.
            nearAtoms.forEach(function (a) {
              if (a.hetflag && !a.bonds.length) viewer.addStyle({serial:a.serial}, {sphere:{scale:0.35}});
            });
            viewer.addStyle(lig, ligAtoms.length > 1 ? {stick:{radius:0.22, colorscheme:'greenCarbon'}} : {sphere:{scale:0.5}});
            if (on('contacts')) ligAtoms.filter(polar).forEach(function (a) {
              nearAtoms.filter(polar).forEach(function (b) {
                var d = dist(a, b);
                if (d > 2.2 && d <= 3.5 && !shareMetal(a, b)) viewer.addCylinder({start:{x:a.x,y:a.y,z:a.z}, end:{x:b.x,y:b.y,z:b.z},
                  radius:0.06, dashed:true, dashLength:0.2, gapLength:0.15, color:'#d98200', fromCap:1, toCap:1});
              });
            });
            if (on('labels')) {
              var seen = {};
              nearAtoms.forEach(function (a) {
                var key = a.chain + a.resi + (a.icode || '');
                if (!seen[key] || a.atom === 'CA') seen[key] = a;
              });
              Object.keys(seen).forEach(function (k) {
                var a = seen[k];
                viewer.addLabel(a.resn + ' ' + a.resi, {position:{x:a.x,y:a.y,z:a.z}, fontSize:11, fontColor:'#223',
                  backgroundColor:'white', backgroundOpacity:0.7, padding:1, inFront:true});
              });
            }
            viewer.render();
          }
          if (ligAtoms.length) {
            draw(); viewer.zoomTo(lig); viewer.zoom(ligAtoms.length > 1 ? 0.75 : 0.4); viewer.render();
            ['labels','contacts','cartoon'].forEach(function (id) { document.getElementById(id).onchange = draw; });
          } else {
            document.body.textContent = 'This ligand copy has no coordinates in the file.';
          }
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

    /// An SVG cropped to what is drawn in it, for drawings with wide margins. `small` keeps one
    /// with almost nothing in it (a single ion) from filling the pane.
    static func cropped(_ svg: String, small: Bool = false) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8">
        <style>html,body{margin:0;height:100%;background:white;display:flex;align-items:center;justify-content:center}
        svg{width:\(small ? "90px" : "92%");height:\(small ? "90px" : "92%")}</style></head>
        <body>\(svg)<script>
          var s = document.querySelector('svg');
          s.querySelectorAll('rect').forEach(function (r) { r.remove(); });      // the page background
          var b = s.getBBox(), m = 30;
          if (b.width && b.height) s.setAttribute('viewBox', [b.x-m, b.y-m, b.width+2*m, b.height+2*m].join(' '));
        </script></body></html>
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
