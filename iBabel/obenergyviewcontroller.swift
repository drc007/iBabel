//
//  obenergyviewcontroller.swift
//  iBabel
//
//  Created by Chris Swain on 01/03/2020.
//  Copyright © 2020 macinchem. All rights reserved.
//

import Cocoa

class obenergyviewcontroller: NSViewController {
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
       var ofirstWord = "" // if need to add file etension
       var obabelPath = ""
       var obshellCommand = ""
       var obEnergyresult = ""
    
    @IBOutlet weak var obEnergyText: NSTextField!
    
    @IBOutlet weak var forceField: NSPopUpButton!
    fileprivate let forcefield = ["GAFF", "Ghemical", "MMFF94", "MMFF94s", "UFF"]
    fileprivate let iFileTypes = ["Choose", "mol -- MDL MOL format","mol2 -- Sybyl Mol2 format", "sd -- MDL MOL format","sdf -- MDL MOL format"]
    
    override func viewDidLoad() {
        super.viewDidLoad()
        // Do view setup here.
        inputFiletype.removeAllItems()
        inputFiletype.addItems(withTitles: iFileTypes)
        inputFiletype.selectItem(at: 0)
        forceField.removeAllItems()
        forceField.addItems(withTitles: forcefield)
        forceField.selectItem(at: 2) //select MMFF94 as default
        
        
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
                        outputFilepath.stringValue = outputfolder!.path + "/obenergy.txt" //automatically populate outputfile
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
    
    
    @IBAction func runObenergy(_ sender: Any) {
        //get path to obabel
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
        var iFilepath = "'" + inputFilepath.stringValue + "'"
        var oFilepath = "'" + outputFilepath.stringValue + "'"
        let theinputFileType = inputFiletype.title
        let theForcefield = forceField.title
      
        obshellCommand = obabelPath + " " + iFileType + " " + iFilepath + " -otxt --energy --append \"Energy\"" + " --ff " + theForcefield
            
        print(obshellCommand)
        obEnergyresult = shell(obshellCommand)
        
            // Just report energy in form
        self.obEnergyText.stringValue = obEnergyresult
        
        
        
    }
    
    @IBAction func saveEnergy(_ sender: Any) {
        //get path to obabel
          obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
          var iFilepath = "'" + inputFilepath.stringValue + "'"
          var oFilepath = "'" + outputFilepath.stringValue + "'"
          let theinputFileType = inputFiletype.title
          let theForcefield = forceField.title
        
          obshellCommand = obabelPath + " " + iFileType + " " + iFilepath + " -otxt --energy --append \"Energy\"" + " -O " + oFilepath + " --ff " + theForcefield
              
        
          shell(obshellCommand)
        
    }
}
///Users/chrisswain/miniconda3/bin/obabel  -isdf /Users/chrisswain/Desktop/SampleFiles/emend.sdf -otxt --energy --append "Energy"
