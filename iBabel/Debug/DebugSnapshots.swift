//
//  DebugSnapshots.swift
//  iBabel
//
//  DEBUG builds only: when launched with the environment variable IBABEL_SNAPSHOT_DIR,
//  saves a PNG of the main window for each tab (and its web views) into that folder,
//  so layouts can be checked from the command line. Optional IBABEL_SNAPSHOT_TABS="0,2".
//

#if DEBUG
import Cocoa
import SwiftUI
import WebKit

@MainActor
enum DebugSnapshots {
    static func runIfRequested() {
        guard let dir = ProcessInfo.processInfo.environment["IBABEL_SNAPSHOT_DIR"] else { return }
        let tabs = ProcessInfo.processInfo.environment["IBABEL_SNAPSHOT_TABS"]?
            .split(separator: ",").compactMap { Int($0) } ?? [0, 1, 2, 3, 4]
        let delay = Double(ProcessInfo.processInfo.environment["IBABEL_SNAPSHOT_DELAY"] ?? "3") ?? 3
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if ProcessInfo.processInfo.environment["IBABEL_SNAPSHOT_SETTINGS"] == "1" {
                // Capture the Settings window on its own.
                let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 560, height: 280),
                                      styleMask: [.titled, .closable], backing: .buffered, defer: false)
                window.title = "Settings"
                window.contentView = NSHostingView(rootView: SettingsView())
                window.makeKeyAndOrderFront(nil)
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                await save(window: window, to: URL(fileURLWithPath: dir).appendingPathComponent("settings.png"))
                if ProcessInfo.processInfo.environment["IBABEL_SNAPSHOT_QUIT"] == "1" { NSApp.terminate(nil) }
                return
            }
            // IBABEL_SNAPSHOT_SIZE="1150x700" sets the size of the window's content.
            let size = (ProcessInfo.processInfo.environment["IBABEL_SNAPSHOT_SIZE"] ?? "").split(separator: "x").compactMap { Double($0) }
            if size.count == 2 {
                NSApp.windows.first { $0.identifier?.rawValue == "iBabelwindow" }?.setContentSize(NSSize(width: size[0], height: size[1]))
            }
            for tab in tabs {
                guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "iBabelwindow" }),
                      let tabVC = findTabController(window.contentViewController) else { continue }
                if tab < tabVC.tabViewItems.count { tabVC.selectedTabViewItemIndex = tab }
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                await save(window: window, to: URL(fileURLWithPath: dir).appendingPathComponent("tab\(tab).png"))
            }
            if ProcessInfo.processInfo.environment["IBABEL_SNAPSHOT_QUIT"] == "1" { NSApp.terminate(nil) }
        }
    }

    static func findTabController(_ vc: NSViewController?) -> NSTabViewController? {
        guard let vc else { return nil }
        if let t = vc as? NSTabViewController { return t }
        for child in vc.children { if let t = findTabController(child) { return t } }
        return nil
    }

    static func save(window: NSWindow, to url: URL) async {
        // Inactive windows draw sidebar selections in plain grey, which cacheDisplay captures
        // (the active, emphasised selection material comes out black).
        if ProcessInfo.processInfo.environment["IBABEL_SNAPSHOT_INACTIVE"] == "1" {
            NSApp.deactivate()
            window.resignKey()
            try? await Task.sleep(nanoseconds: 600_000_000)
            window.contentView?.needsDisplay = true
            window.displayIfNeeded()
        }
        guard let content = window.contentView else { return }
        let bounds = content.bounds
        let image: NSImage
        // Draw through the layer tree when possible: it renders selection highlights and
        // other visual-effect views that cacheDisplay leaves black. Fall back to cacheDisplay.
        if let layer = content.superview?.layer ?? content.layer,
           let rendered = Self.renderLayer(layer, size: (content.superview ?? content).bounds.size,
                                           scale: window.backingScaleFactor) {
            image = rendered
        } else {
            guard let rep = content.bitmapImageRepForCachingDisplay(in: bounds) else { return }
            content.cacheDisplay(in: bounds, to: rep)
            image = NSImage(size: bounds.size)
            image.addRepresentation(rep)
        }
        // Web views don't draw via cacheDisplay; paste in their own snapshots.
        image.lockFocus()
        for web in allWebViews(in: content) where !web.isHiddenOrHasHiddenAncestor {
            if let snap = try? await web.takeSnapshot(configuration: nil) {
                let r = web.convert(web.bounds, to: content)
                snap.draw(in: r)
            }
        }
        image.unlockFocus()
        if let tiff = image.tiffRepresentation, let bmp = NSBitmapImageRep(data: tiff),
           let png = bmp.representation(using: .png, properties: [:]) {
            try? png.write(to: url)
        }
    }

    static func renderLayer(_ layer: CALayer, size: NSSize, scale: CGFloat) -> NSImage? {
        guard ProcessInfo.processInfo.environment["IBABEL_SNAPSHOT_LAYER"] == "1" else { return nil }
        let w = Int(size.width * scale), h = Int(size.height * scale)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        if !layer.isGeometryFlipped { ctx.translateBy(x: 0, y: size.height); ctx.scaleBy(x: 1, y: -1) }
        layer.render(in: ctx)
        guard let cg = ctx.makeImage() else { return nil }
        return NSImage(cgImage: cg, size: size)
    }

    static func allWebViews(in view: NSView) -> [WKWebView] {
        var result: [WKWebView] = []
        for sub in view.subviews {
            if let w = sub as? WKWebView { result.append(w) } else { result += allWebViews(in: sub) }
        }
        return result
    }
}
#endif
