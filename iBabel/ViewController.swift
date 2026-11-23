////
//  ViewController.swift
//  MolSeeker
//
//  Created by Chris Swain on 09/02/2020.
//  Copyright © 2020 Chris Swain. All rights reserved.
//

import Cocoa
import WebKit

class ViewController: NSViewController {

    
    var obabelPath = ""
    
    
    override func viewDidLoad() {
        super.viewDidLoad()

        func dialogOKCancel(question: String, text: String) -> Bool
               {
                   let alert = NSAlert()
                   alert.messageText = "You must add path to Openbabel in the preferences"
                    alert.informativeText = "You can find the path by typing which obabel in a Terminal window"
                alert.alertStyle = NSAlert.Style.warning
                   alert.addButton(withTitle: "OK")
                   alert.addButton(withTitle: "Cancel")
                return alert.runModal() == NSApplication.ModalResponse.alertFirstButtonReturn
               }
        
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
               print(obabelPath)
        if obabelPath == ""{
        let answer = dialogOKCancel(question: "Ok?", text: "Choose your answer.")
             }
        // Do any additional setup after loading the view.
    }

    override var representedObject: Any? {
        didSet {
        // Update the view, if already loaded.
           
        }
    }
    
    //open help
    @IBAction func openHelpURL(_ sender: AnyObject) {
        let url = URL(string: "https://www.macinchem.org/ibabel/version4/iBabel4_0.php")
        NSWorkspace.shared.open(url!)
    }
    
    //quit app
    @IBAction func quitApp(_ sender: Any) {
        NSApplication.shared.terminate(self)
    }
    
}
