//
//  obprobeviewcontroller.swift
//  iBabel
//
//  Created by Chris Swain on 02/03/2020.
//  Copyright © 2020 macinchem. All rights reserved.
//

import Cocoa

class obprobeviewcontroller: NSViewController {

     @IBOutlet weak var inputFilepath: NSTextField!
           @IBOutlet weak var inputFiletype: NSPopUpButton!
           var iFilepath = ""
           var theinputFileType = ""
           var iFileType = ""

        
           var obshellCommand = ""
           var obabelPath = ""
     
    @IBOutlet weak var mmffAtomtypes: NSPopUpButton!
    @IBOutlet weak var steps: NSTextField!
       @IBOutlet var padding: NSTextField!
       @IBOutlet var atomType: NSTextField!
       @IBOutlet var partialCharge: NSTextField!
    
    var theStepsOption = ""
    var thepaddingOption = ""
    
    fileprivate let iFileTypes = ["Choose", "mol -- MDL MOL format","mol2 -- Sybyl Mol2 format", "sd -- MDL MOL format","sdf -- MDL MOL format"]

    fileprivate let MMFFatypes = ["AType    pchg    Description","1    0.00    alkyl hydrogen","7    -0.57    carbonyl oxygen (HBA)","6    -0.68    hydroxyl oxygen (HBA)","21    0.40    hydroxyl hydrogen (HBD)","28    0.37    hydrogen on amide nitrogen","31    0.43    water hydrogen","32    -0.9    oxygen of carboxylate","36    0.45    hydrogen on protonated amine","37    0.00    phenyl hydrogen (hydrophobic)","38    -0.62    pyridine nitrogen","70    -0.86    water oxygen"]
    override func viewDidLoad() {
        super.viewDidLoad()
        // Do view setup here.
        inputFiletype.removeAllItems()
        inputFiletype.addItems(withTitles: iFileTypes)
        inputFiletype.selectItem(at: 0)
        mmffAtomtypes.removeAllItems()
        mmffAtomtypes.addItems(withTitles: MMFFatypes)
        mmffAtomtypes.selectItem(at: 0)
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
                    
                      }
                  } else {
                      // User clicked on "Cancel"
                      return
                  }
    }
 
    
    @IBAction func runObprobe(_ sender: Any) {
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
        let fileUrl = URL(string: obabelPath)
        let thebaseURL =  fileUrl?.deletingLastPathComponent
        let obprobePath = thebaseURL!().absoluteString + "obprobe"
        //print(obprobePath)
        
       var iFilepath = "'" + inputFilepath.stringValue + "'"
       
        let theinputFileType = inputFiletype.title
        var theSteps = steps.stringValue
        var thepadding = padding.stringValue
        var theatomType = atomType.stringValue
        var thepartialCharge = partialCharge.stringValue
   
        if thepadding != ""{
            var thepaddingOption = " -p " + thepadding
        }
        if theSteps != ""{
            var theStepsOption = " -s " + theSteps
        }
        
        
        
        obshellCommand = obprobePath + " " + theatomType + " " + thepartialCharge + " " + iFilepath + " " + theStepsOption + "  " + thepaddingOption
        
        
         print(obshellCommand)
         shell(obshellCommand)
        ///Users/chrisswain/miniconda3/bin/obprobe 7 -0.57 /Users/chrisswain/Desktop/SampleFiles/emend3D.sdf
    }
    
    @IBAction func linkToMMFF(_ sender: Any) {
        NSWorkspace.shared.open(URL(string: "ftp://ftp.wiley.com/public/journals/jcc/suppmat/17/490")!)
    }
    
    
}
