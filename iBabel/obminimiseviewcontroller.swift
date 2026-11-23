//
//  obminimiseviewcontroller.swift
//  iBabel
//
//  Created by Chris Swain on 02/03/2020.
//  Copyright © 2020 macinchem. All rights reserved.
//

import Cocoa

class obminimiseviewcontroller: NSViewController {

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
    
    @IBOutlet weak var forceField: NSPopUpButton!
    @IBOutlet weak var algorithm: NSPopUpButton!
    @IBOutlet weak var steps: NSTextField!
    @IBOutlet weak var convergence: NSTextField!
    @IBOutlet weak var vdwCutoff: NSTextField!
    @IBOutlet weak var electrostaticCutoff: NSTextField!
    @IBOutlet weak var nonBondedupdatefreq: NSTextField!
    var numSteps = "2500"
    var convergenceCriterion = "1e-6"
    var vdwcutoff = "6"
    var electrostaticcutoff = "10.0"
    var nonbondedupdatefreq = "10"
    
    
    fileprivate let iFileTypes = ["Choose", "mol -- MDL MOL format","mol2 -- Sybyl Mol2 format", "sd -- MDL MOL format","sdf -- MDL MOL format", "smi -- SMILES", "smiles -- SMILES"]
     fileprivate let forcefield = ["GAFF", "Ghemical", "MMFF94", "MMFF94s", "UFF"]
    fileprivate let Algorithm = ["--cg", "--sd", "--newton"]
    
    override func viewDidLoad() {
        super.viewDidLoad()
        // Do view setup here.
        inputFiletype.removeAllItems()
        inputFiletype.addItems(withTitles: iFileTypes)
        inputFiletype.selectItem(at: 0)
        forceField.removeAllItems()
        forceField.addItems(withTitles: forcefield)
        forceField.selectItem(at: 2)
        algorithm.removeAllItems()
        algorithm.addItems(withTitles: Algorithm)
        algorithm.selectItem(at: 0)
        steps.stringValue = numSteps
        convergence.stringValue = convergenceCriterion
        vdwCutoff.stringValue = vdwcutoff
        electrostaticCutoff.stringValue = electrostaticcutoff
        nonBondedupdatefreq.stringValue = nonbondedupdatefreq
        
        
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
                           outputFilepath.stringValue = outputfolder!.path + "/obminimise.sdf" //automatically populate outputfile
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
                     //dialog.allowedFileTypes        = [""];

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
    
    
    @IBAction func runObminimise(_ sender: Any) {
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
        var iFilepath = "'" + inputFilepath.stringValue + "'"
        var oFilepath = "'" + outputFilepath.stringValue + "'"
        let theinputFileType = inputFiletype.title
        var theforcefield = forceField.title
        var theAlgorithm = algorithm.title
        var theSteps = steps.stringValue
        var theConvergence = convergence.stringValue
        var theVdwcutoff = vdwCutoff.stringValue
        var theelectrostatic = electrostaticCutoff.stringValue
        var nonBondedfreq = nonBondedupdatefreq.stringValue
        
         obshellCommand = obabelPath + " " + iFileType + " " + iFilepath + " -O " + oFilepath + " --minimize " + " --steps " + theSteps + " " + theAlgorithm + " " + theforcefield + " --crit " + theConvergence + " --rvdw " + theVdwcutoff + " --rele " + theelectrostatic + " --freq " + nonBondedfreq
        
        print(obshellCommand)
        shell(obshellCommand)
    }
    
}
