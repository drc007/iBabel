//
//  PrefsViewController.swift
//  iBabel
//
//  Created by Chris Swain on 19/02/2020.
//  Copyright © 2020 macinchem. All rights reserved.
//

import Cocoa

class PrefsViewController: NSViewController {

    @IBOutlet weak var pathToobabel: NSTextField!
    var readobabelPath = ""
    
    override func viewDidLoad() {
        super.viewDidLoad()
        // Do view setup here.
    
    let readobabelPath = UserDefaults.standard.string(forKey: "pathToobabel")
          //print(pathToobabel)
         //Fill in text field in preferences, "Need Key" if api key nil
           pathToobabel.stringValue = readobabelPath ?? "Need Path"
    }
    
    @IBAction func cancelButtonClicked(_ sender: Any) {
         view.window?.close()
    }
    
    
    @IBAction func okButtonClicked(_ sender: Any) {
        UserDefaults.standard.setValue(pathToobabel.stringValue, forKey: "pathToobabel")
        view.window?.close()
    }
}
