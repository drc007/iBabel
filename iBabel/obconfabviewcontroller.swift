//
//  obconfabviewcontroller.swift
//  iBabel
//
//  Created by Chris Swain on 01/03/2020.
//  Copyright © 2020 macinchem. All rights reserved.
//

import Cocoa

class obconfabviewcontroller: NSViewController {
    
    @IBOutlet weak var inputFilepath: NSTextField!
       @IBOutlet weak var inputFiletype: NSPopUpButton!
       var iFilepath = ""
       var theinputFileType = ""
       var iFileType = ""

    
        @IBOutlet weak var outputFilepath: NSTextField!
      //  @IBOutlet weak var outputFiletype: NSPopUpButton!
       var oFilepath = ""
       var theoutputFileType = ""
       var oFileType = ""
       var obabelPath = ""
       var obshellCommand = ""
       var numConfs = "100000000"
       var rCuttoff = "0.5"
       var eCutoff = "50"
       var includeInputStructure = ""
      
    @IBOutlet weak var rcutoff: NSTextField!
    @IBOutlet weak var ecutoff: NSTextField!
    @IBOutlet weak var numconfs: NSTextField!
    @IBOutlet weak var incInputstructure: NSButton!
    
    
      fileprivate let iFileTypes = ["Choose", "mol -- MDL MOL format","mol2 -- Sybyl Mol2 format", "sd -- MDL MOL format","sdf -- MDL MOL format", "smi -- SMILES", "smiles -- SMILES"]
      
     
    
    override func viewDidLoad() {
        super.viewDidLoad()
        // Do view setup here.
        // Do view setup here.
        inputFiletype.removeAllItems()
        inputFiletype.addItems(withTitles: iFileTypes)
        inputFiletype.selectItem(at: 0)
        rcutoff.stringValue = rCuttoff
        ecutoff.stringValue = eCutoff
        numconfs.stringValue = numConfs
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
     @IBAction func inputFileSelect(_ sender: Any) {
         // get input file
                let dialog = NSOpenPanel();
                   
                   dialog.title                   = "Choose input file";
                   dialog.showsResizeIndicator    = true;
                   dialog.showsHiddenFiles        = false;
                   dialog.canChooseDirectories    = true;
                   dialog.canCreateDirectories    = true;
                   dialog.allowsMultipleSelection = false;
                   dialog.allowedFileTypes        = ["mol", "mol2", "sd", "sdf", "smi", "smiles"];

                if (dialog.runModal() == NSApplication.ModalResponse.OK) {
                    let result = dialog.url // Pathname of the file
                     let outputfolder = result?.deletingLastPathComponent()
                       if (result != nil) {
                        let path = result!.path
                           inputFilepath.stringValue = path
                         outputFilepath.stringValue = outputfolder!.path + "/obconfab.sdf" //automatically populate outputfile
                       }
                   } else {
                       // User clicked on "Cancel"
                       return
                   }
     }
     
     @IBAction func outputFileSelect(_ sender: Any) {
         // get output file
                let dialog = NSOpenPanel();
                   
                   dialog.title                   = "Choose output file";
                   dialog.showsResizeIndicator    = true;
                   dialog.showsHiddenFiles        = false;
                   dialog.canChooseDirectories    = true;
                   dialog.canCreateDirectories    = true;
                   dialog.allowsMultipleSelection = false;
                   dialog.allowedFileTypes        = ["sd", "sdf"];

                if (dialog.runModal() == NSApplication.ModalResponse.OK) {
                    let result = dialog.url // Pathname of the file
                       
                       if (result != nil) {
                        let path = result!.path
                           outputFilepath.stringValue = path
                       }
                   } else {
                       // User clicked on "Cancel"
                       return
                   }
     }
    
    @IBAction func runobConfab(_ sender: Any) {
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
                    var iFilepath = "'" + inputFilepath.stringValue + "'"
                    var oFilepath = "'" + outputFilepath.stringValue + "'"
                    let theinputFileType = inputFiletype.title
                    let numConfs = numconfs.stringValue
                    var rCuttoff = rcutoff.stringValue
                    var eCutoff = ecutoff.stringValue
                if incInputstructure.state == NSControl.StateValue.on {
                includeInputStructure = " --original  "
                }
        
        obshellCommand = obabelPath + " " + iFileType + " " + iFilepath + " -O " + oFilepath + " --gen3D --confab" + " --conf " + numConfs + " --rcutoff " + rCuttoff + " --ecutoff " + eCutoff + " " + includeInputStructure
        print(obshellCommand)
        shell(obshellCommand)
        
    }
    
}
