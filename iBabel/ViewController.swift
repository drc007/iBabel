//
//  ViewController.swift
//  iBabel
//
//  Main window: hosts the tab view controller and checks Open Babel is available.
//

import Cocoa

class ViewController: NSViewController {

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.minSize = NSSize(width: 980, height: 700)
        if !OpenBabel.isConfigured {
            Alerts.show("Open Babel was not found",
                        info: "iBabel needs the obabel command-line program. Install it (for example `conda install -c conda-forge openbabel` or `brew install open-babel`), then set its path in iBabel ▸ Settings.")
        }
    }
}
