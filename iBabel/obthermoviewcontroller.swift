//
//  obthermoviewcontroller.swift
//  iBabel
//
//  Created by Chris Swain on 14/03/2020.
//  Copyright © 2020 macinchem. All rights reserved.
//

import Cocoa

class obthermoviewcontroller: NSViewController {

    @IBOutlet weak var inputFilepath: NSTextField!
    
    
    @IBOutlet weak var outputunits: NSPopUpButton!
    
    @IBOutlet weak var symmetryNumber: NSTextField!
    
    @IBOutlet weak var numRotbonds: NSTextField!
    
    @IBOutlet weak var tempDeriv: NSTextField!
    
    @IBOutlet weak var obthermoText: NSScrollView!
    
    
    var iFilepath = ""
    var obunits = ""
    var symNum = ""
    var numRots = ""
    var tempDerivative = ""
    var obabelPath = ""
    var obshellCommand = ""
    var obshellResult = ""
    
    fileprivate let outputUnits = ["kcal/mol", "kJ/mol"]
    
    override func viewDidLoad() {
        super.viewDidLoad()
        // Do view setup here.
         outputunits.removeAllItems()
         outputunits.addItems(withTitles: outputUnits)
         outputunits.selectItem(at: 0)
        
    }
    //function for submitting obabel shell scripts
    func shell(_ command: String) -> String {
        let task = Process()
        task.launchPath = "/bin/bash"
        task.arguments = ["-c", command]

        let pipe = Pipe()
        task.standardOutput = pipe
        task.launch()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output: String = NSString(data: data, encoding: String.Encoding.utf8.rawValue)! as String

        return output
    }
    
    @IBAction func inputFilepath(_ sender: Any) {
        // get input file
        let dialog = NSOpenPanel();
           
           dialog.title                   = "Choose input file";
           dialog.showsResizeIndicator    = true;
           dialog.showsHiddenFiles        = false;
           dialog.canChooseDirectories    = true;
           dialog.canCreateDirectories    = true;
           dialog.allowsMultipleSelection = false;
          // dialog.allowedFileTypes        = ["cdx", "cdxml", "mdl", "mol", "mol2", "sd", "sdf", "smi", "smiles", "xyz"];

        if (dialog.runModal() == NSApplication.ModalResponse.OK) {
            let result = dialog.url // Pathname of the file
             let path = result!.path
             inputFilepath.stringValue = path
               }
            else {
               // User clicked on "Cancel"
               return
           }
    }
    


    
    
    @IBAction func runObthermo(_ sender: Any) {
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
          let fileUrl = URL(string: obabelPath)
                 let thebaseURL =  fileUrl?.deletingLastPathComponent
                 let obthermoPath = thebaseURL!().absoluteString + "obthermo"
        var iFilepath = "'" + inputFilepath.stringValue + "'"
      
        var theunits = outputunits.title
        
        
        
        if theunits == "kcal/mol"{
            obunits = ""
        }
        else if theunits == "kJ/mol" {
            obunits = " --kj "
        }
        
        if symmetryNumber.stringValue != ""{
            symNum = " --summ " + symmetryNumber.stringValue
        } else {
            symNum = ""
        }
        
        if numRotbonds.stringValue != "" {
            numRots = " --nrot " + numRotbonds.stringValue
        } else {
            numRots = ""
        }
        
        if tempDerivative != "" {
            tempDerivative = " --dbdT " + tempDeriv.stringValue
        } else {
            tempDerivative = ""
        }
        
       
        obshellCommand = obthermoPath + " " + iFilepath + obunits + " " + symNum + " " + numRots + " " + tempDerivative
        print(obshellCommand)
        
        obshellResult = shell(obshellCommand)
        
      
        self.obthermoText.documentView?.insertText(obshellResult)
    }
    
}
