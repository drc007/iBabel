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
        guard let content = window.contentView else { return }
        let bounds = content.bounds
        guard let rep = content.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        content.cacheDisplay(in: bounds, to: rep)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(rep)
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

    static func allWebViews(in view: NSView) -> [WKWebView] {
        var result: [WKWebView] = []
        for sub in view.subviews {
            if let w = sub as? WKWebView { result.append(w) } else { result += allWebViews(in: sub) }
        }
        return result
    }
}
#endif
