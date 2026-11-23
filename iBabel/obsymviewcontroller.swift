//
//  obsymviewcontroller.swift
//  iBabel
//
//  Created by Chris Swain on 03/03/2020.
//  Copyright © 2020 macinchem. All rights reserved.
//

import Cocoa

class obsymviewcontroller: NSViewController {

    @IBOutlet weak var inputFilepath: NSTextField!
   
       var iFilepath = ""
       var theinputFileType = ""
       var iFileType = ""

    
        @IBOutlet weak var outputFilepath: NSTextField!
      //  @IBOutlet weak var outputFiletype: NSPopUpButton!
       var oFilepath = ""
       var obshellCommand = ""
       var obabelPath = ""
    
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
                  dialog.allowedFileTypes        = ["cif"];

               if (dialog.runModal() == NSApplication.ModalResponse.OK) {
                   let result = dialog.url // Pathname of the file
                    let outputfolder = result?.deletingLastPathComponent()
                      if (result != nil) {
                       let path = result!.path
                          inputFilepath.stringValue = path
                        outputFilepath.stringValue = outputfolder!.path + "/obsym.cif" //automatically populate outputfile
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
                  dialog.allowedFileTypes        = ["cif"];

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
    
    @IBAction func runObsym(_ sender: Any) {
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
        let fileUrl = URL(string: obabelPath)
               let thebaseURL =  fileUrl?.deletingLastPathComponent
               let obsymPath = thebaseURL!().absoluteString + "obsym"
               var iFilepath = "'" + inputFilepath.stringValue + "'"
               var oFilepath = "'" + outputFilepath.stringValue + "'"
        
        obshellCommand = obsymPath + " " + iFilepath + " > " + oFilepath
        
        print(obshellCommand)
        shell(obshellCommand)
        
        
    }  //obsym molecule1.cif > molecule2.cif
    
    
}
