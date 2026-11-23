//
//  obrmsdviewcontroller.swift
//  iBabel
//
//  Created by Chris Swain on 14/03/2020.
//  Copyright © 2020 macinchem. All rights reserved.
//

import Cocoa

class obrmsdviewcontroller: NSViewController {

    @IBOutlet weak var referenceFile: NSTextField!
    @IBOutlet weak var testFile: NSTextField!
    @IBOutlet weak var chooseFirstonly: NSButton!
    
    @IBOutlet weak var obrmsResult: NSTextField!
    
    var chooseFirst = ""
    var obabelPath = ""
    var obshellCommand = ""
    var obshellResult = ""
    
    override func viewDidLoad() {
        super.viewDidLoad()
        // Do view setup here.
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
    @IBAction func inputReferenceFile(_ sender: Any) {
            // get input file
                   let dialog = NSOpenPanel();
                      
                      dialog.title                   = "Choose reference file";
                      dialog.showsResizeIndicator    = true;
                      dialog.showsHiddenFiles        = false;
                      dialog.canChooseDirectories    = true;
                      dialog.canCreateDirectories    = true;
                      dialog.allowsMultipleSelection = false;
                     // dialog.allowedFileTypes        = ["cdx", "cdxml", "mdl", "mol", "mol2", "sd", "sdf", "smi", "smiles", "xyz"];

                   if (dialog.runModal() == NSApplication.ModalResponse.OK) {
                       let result = dialog.url // Pathname of the file
                        let path = result!.path
                        referenceFile.stringValue = path
                          }
                       else {
                          // User clicked on "Cancel"
                          return
                      }
        }
    
    
    @IBAction func inputTestfFile(_ sender: Any) {
        // get input file
               let dialog = NSOpenPanel();
                  
                  dialog.title                   = "Choose test file";
                  dialog.showsResizeIndicator    = true;
                  dialog.showsHiddenFiles        = false;
                  dialog.canChooseDirectories    = true;
                  dialog.canCreateDirectories    = true;
                  dialog.allowsMultipleSelection = false;
                 // dialog.allowedFileTypes        = ["cdx", "cdxml", "mdl", "mol", "mol2", "sd", "sdf", "smi", "smiles", "xyz"];

               if (dialog.runModal() == NSApplication.ModalResponse.OK) {
                   let result = dialog.url // Pathname of the file
                    let path = result!.path
                    testFile.stringValue = path
                      }
                   else {
                      // User clicked on "Cancel"
                      return
                  }
    }
    
    @IBAction func runOpbrmsd(_ sender: Any) {
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
        let fileUrl = URL(string: obabelPath)
               let thebaseURL =  fileUrl?.deletingLastPathComponent
               let obrmsdPath = thebaseURL!().absoluteString + "obrms"
      var refFilepath = "'" + referenceFile.stringValue + "'"
        var testFilepath = "'" + testFile.stringValue + "'"
        if chooseFirstonly.state == NSControl.StateValue.on {
                   chooseFirst = " --firstonly"
            }
        obshellCommand = obrmsdPath + " " + chooseFirst + " " + refFilepath + " " + testFilepath
        obshellResult = shell(obshellCommand)
        
        self.obrmsResult.stringValue = obshellResult
        
        
    //obrms ref.sdf test.sdf
}
}
