//
//  AppDelegate.swift
//  iBabel
//
//  Created by Chris Swain on 17/02/2020.
//

import Cocoa

@main
class AppDelegate: NSObject, NSApplicationDelegate {

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        DebugSnapshots.runIfRequested()
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    @IBAction func openHelpURL(_ sender: Any?) {
        if let url = URL(string: "https://www.macinchem.org/ibabel/") {
            NSWorkspace.shared.open(url)
        }
    }
}
