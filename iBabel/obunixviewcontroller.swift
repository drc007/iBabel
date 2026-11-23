//
//  obunixviewcontroller.swift
//  iBabel
//
//  Created by Chris Swain on 24/10/2020.
//  Copyright © 2020 macinchem. All rights reserved.
//


//

import Cocoa


class obunixviewcontroller: NSViewController {

    @IBOutlet weak var inputFilepath: NSTextField!
 
          var iFilepath = ""
          var theinputFileType = ""
          var iFileType = ""

    @IBOutlet weak var obunixResult: NSTextField!
    @IBOutlet weak var numLines: NSTextField!

    @IBOutlet weak var numMols: NSTextField!
    
    
    @IBOutlet weak var outputFilepath: NSTextField!
         //  @IBOutlet weak var outputFiletype: NSPopUpButton!
        var oFilepath = ""
        var obshellCommand = ""
        var obabelPath = ""
        var obshellResult = ""
        var numberLines = ""
        var numberMols = ""
    
    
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
                        outputFilepath.stringValue = outputfolder!.path + "/output" //automatically populate outputfile
                      }
                  } else {
                      // User clicked on "Cancel"
                      return
                  }
    }
    
    @IBAction func outputFileSelect(_ sender: Any) {
        //choose output file
        let dialog = NSOpenPanel();
           
           dialog.title                   = "Choose output file";
           dialog.showsResizeIndicator    = true;
           dialog.showsHiddenFiles        = false;
           dialog.canChooseDirectories    = true;
           dialog.canCreateDirectories    = true;
           dialog.allowsMultipleSelection = false;
           dialog.allowedFileTypes        = ["sd", "sdf", "smi", "smiles"];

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
    
        
    @IBAction func countSmiles(_ sender: Any) {
        //wc -l /Users/Chris/Desktop/pubchem_2015_03_via_mol2img.smi
        var iFilepath = "'" + inputFilepath.stringValue + "'"
        obshellCommand = "wc -l " + iFilepath
        obshellResult = shell(obshellCommand)
        
        self.obunixResult.stringValue = obshellResult
        
    }
    @IBAction func countSDF(_ sender: Any) {
       //Number of molecules in sdf grep -c '$$$$' /Users/Chris/Desktop/chembl_22.sdf
        var iFilepath = "'" + inputFilepath.stringValue + "'"
        obshellCommand = "grep -c '$$$$' " + iFilepath
        
        
        obshellResult = shell(obshellCommand)
        
        self.obunixResult.stringValue = obshellResult
        
        
    }
    
    @IBAction func viewLines(_ sender: Any) {
      //head -50 /Users/Chris/Desktop/chembl_22.sdf
        var iFilepath = "'" + inputFilepath.stringValue + "'"
        var numberLines = numLines.stringValue
        obshellCommand = "head -" + numberLines + " " + iFilepath
        
        obshellResult = shell(obshellCommand)
        
        self.obunixResult.stringValue = obshellResult
    }
    
    
    @IBAction func listTags(_ sender: Any) {
        var iFilepath = inputFilepath.stringValue
       
        var mylist: Set<String>  = []
        let fileReader = StreamingFileReader(path: iFilepath)
        while let line = fileReader.readLine() {
            if line.contains("> <") {
                var newline1 = line.replacingOccurrences(of: "> <", with: "", options: .literal, range: nil)
                var newline2 = newline1.replacingOccurrences(of: ">", with: "", options: .literal, range: nil)

                mylist.insert(newline2)
            }
            else if line.contains(">  <") {
                var newline1 = line.replacingOccurrences(of: ">  <", with: "", options: .literal, range: nil)
                var newline2 = newline1.replacingOccurrences(of: ">", with: "", options: .literal, range: nil)
                mylist.insert(newline2)
            }
           
        }
        let mystring = mylist.sorted().joined(separator: "\n")
        //print(mystring)
        self.obunixResult.stringValue = mystring
    }
    
    
    @IBAction func splitSMILESfile(_ sender: Any) {
        var iFilepath = "'" + inputFilepath.stringValue + "'"
        var oFilepath = "'" + outputFilepath.stringValue + "'"
        var numberMols = numMols.stringValue
        
        //split -l 100 /Users/Chris/Desktop/UnixLargeFiles/test.txt /Users/Chris/Desktop/UnixLargeFiles/splitfile
        
        obshellCommand = "split -l " + numberMols + " " + iFilepath + " " + oFilepath + ";for f in " + oFilepath + "*" + "; do mv \"$f\" \"$f.smi\"; done"
        
        //self.obunixResult.stringValue = obshellCommand
        
        shell(obshellCommand)
        
        // add .smi suffix to all files, now incorporated into obshellCommand
       // var addsuffix = "for f in " + oFilepath + "*" + "; do mv \"$f\" \"$f.smi\"; done"
       // shell(addsuffix)
        
    }
    
    
    
    
    
    //  print(obshellCommand)
      //  shell(obshellCommand)
    }
    

