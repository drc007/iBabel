//
//  obrotateviewcontroller.swift
//  iBabel
//
//  Created by Chris Swain on 02/03/2020.
//  Copyright © 2020 macinchem. All rights reserved.
//

import Cocoa

class obrotateviewcontroller: NSViewController {

   
    @IBOutlet weak var inputFilepath: NSTextField!
       @IBOutlet weak var inputFiletype: NSPopUpButton!
       var iFilepath = ""
       var theinputFileType = ""
       var iFileType = ""

    
        @IBOutlet weak var outputFilepath: NSTextField!
      //  @IBOutlet weak var outputFiletype: NSPopUpButton!
       var oFilepath = ""
       var obshellCommand = ""
       var obabelPath = ""
    
    @IBOutlet weak var atomsDihedral: NSTextField!
    @IBOutlet weak var angleDihedral: NSTextField!
    @IBOutlet weak var smartsDihedral: NSTextField!
    
    fileprivate let iFileTypes = ["Choose", "mol -- MDL MOL format","mol2 -- Sybyl Mol2 format", "sd -- MDL MOL format","sdf -- MDL MOL format", "smi -- SMILES", "smiles -- SMILES"]
    
    override func viewDidLoad() {
        
        super.viewDidLoad()
        // Do view setup here.
        inputFiletype.removeAllItems()
        inputFiletype.addItems(withTitles: iFileTypes)
        inputFiletype.selectItem(at: 0)
        
        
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
                                outputFilepath.stringValue = outputfolder!.path + "/obrotate.sdf" //automatically populate outputfile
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
                          //dialog.allowedFileTypes        = ["sdf"];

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
    @IBAction func runObroate(_ sender: Any) {
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
        let fileUrl = URL(string: obabelPath)
               let thebaseURL =  fileUrl?.deletingLastPathComponent
               let obrotatePath = thebaseURL!().absoluteString + "obrotate"
               var iFilepath = "'" + inputFilepath.stringValue + "'"
               var oFilepath = "'" + outputFilepath.stringValue + "'"
               let theinputFileType = inputFiletype.title
               var atomsdihedral = atomsDihedral.stringValue
               var angledihedral = angleDihedral.stringValue
               var smartsdihedral = smartsDihedral.stringValue
        
                obshellCommand = obrotatePath + " '" + smartsdihedral + "' " + iFileType + " " + iFilepath + " " + atomsdihedral + " " + angledihedral + " > " + oFilepath
        
        print(obshellCommand)
        shell(obshellCommand)
        //obrotate 'c1ccnccCCC' pyridines.sdf 8 7 6 5 90
    }
}
