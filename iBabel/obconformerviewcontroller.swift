//
//  obconformerviewcontroller.swift
//  iBabel
//
//  Created by Chris Swain on 01/03/2020.
//  Copyright © 2020 macinchem. All rights reserved.
//

import Cocoa

class obconformerviewcontroller: NSViewController {
    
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
       var oFileTypeOption = ""
       var gamethod = true // default method GA method
    
    @IBOutlet weak var numConformations: NSTextField!
    
    @IBOutlet weak var confGenMethod: NSPopUpButton!
    
    @IBOutlet weak var forceField: NSPopUpButton!
    //ga options
    @IBOutlet weak var gachildren: NSTextField!
    @IBOutlet weak var gaconvergence: NSTextField!
    @IBOutlet weak var gamutability: NSTextField!
    
    @IBOutlet weak var oaScore: NSPopUpButton!
    
    
    var numConfs = "25"
    var numChildren = "5"
    var numMutability = "5"
    var numConvergence = ""
    var obabelPath = ""
    var obshellCommand = ""
    
    fileprivate let iFileTypes = ["Choose", "mol -- MDL MOL format","mol2 -- Sybyl Mol2 format", "sd -- MDL MOL format","sdf -- MDL MOL format", "smi -- SMILES", "smiles -- SMILES"]
    // forcefield methods
    fileprivate let confMethod = ["Choose", "--systematic", "--random", "--weighted", "--fast"]
    fileprivate let forcefield = ["GAFF", "Ghemical", "MMFF94", "MMFF94s", "UFF"]
    fileprivate let oascoringfunction = ["rmsd", "energy"]
    
    override func viewDidLoad() {
        super.viewDidLoad()
        // Do view setup here.
        inputFiletype.removeAllItems()
        inputFiletype.addItems(withTitles: iFileTypes)
        inputFiletype.selectItem(at: 0)
        confGenMethod.removeAllItems()
        confGenMethod.addItems(withTitles: confMethod)
        confGenMethod.selectItem(at: 0)
        oaScore.removeAllItems()
        oaScore.addItems(withTitles: oascoringfunction)
        oaScore.selectItem(at: 0)
        
        numConformations.stringValue = numConfs
        gachildren.stringValue = numChildren
        gamutability.stringValue = numMutability
        gaconvergence.stringValue = numConvergence
        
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
                       outputFilepath.stringValue = outputfolder!.path + "/obconformer.sdf" //automatically populate outputfile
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
    //  fileprivate let confMethod = ["Choose", "--systematic", "--random", "--weighted", "--children", "--mutability", "--converge", "--score energy", "--score rmsd"]
    
    //set up forcefield method
    @IBAction func cinfGenchosen(_ sender: Any) {
            if (sender as AnyObject).selectedItem?.title == "--systematic" {
               forceField.removeAllItems()
               forceField.addItems(withTitles: forcefield)
               forceField.selectItem(at: 0)
               gamethod = false
               }
        else if (sender as AnyObject).selectedItem?.title == "--random" {
              forceField.removeAllItems()
              forceField.addItems(withTitles: forcefield)
              forceField.selectItem(at: 0)
              gamethod = false
              }
        else if (sender as AnyObject).selectedItem?.title == "--weighted" {
                forceField.removeAllItems()
                forceField.addItems(withTitles: forcefield)
                forceField.selectItem(at: 0)
                gamethod = false
                }
        else if (sender as AnyObject).selectedItem?.title == "--fast" {
                forceField.removeAllItems()
                forceField.addItems(withTitles: forcefield)
                forceField.selectItem(at: 0)
                gamethod = false
                }
        else if (sender as AnyObject).selectedItem?.title == "Choose" {
                forceField.removeAllItems()
                gamethod = false
                }
        }
        
        
        
    @IBAction func runObconformer(_ sender: Any) {
        //do the obabel stuff
            obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
             var iFilepath = "'" + inputFilepath.stringValue + "'"
             var oFilepath = "'" + outputFilepath.stringValue + "'"
             let theinputFileType = inputFiletype.title
             var theConfmethod = confGenMethod.title
             let theForcefield = forceField.title
             let theNumconfs = numConformations.stringValue
             let theScore = oaScore.title
        
             let thegaChildren =  gachildren.stringValue
             let thegamutability =  gamutability.stringValue
             let thegaconvergence = gaconvergence.stringValue
        
        
        //forcefield method
        if gamethod == false {
            obshellCommand = obabelPath + " " + iFileType + " " + iFilepath + " -O " + oFilepath + " --gen3D --conformer " + " -nconfs " + theNumconfs  + " " + theConfmethod + " --ff " + theForcefield
        }
        //GA method
        else if gamethod == true {
            obshellCommand = obabelPath + " " + iFileType + " " + iFilepath + " -O " + oFilepath + " --gen3D --conformer " + " -nconfs " + theNumconfs + " " + theConfmethod + " " + thegaChildren + " " + thegamutability + " " + thegaconvergence
        }
           
       
        
            print(obshellCommand)
            shell(obshellCommand)
        
    }
    
    
    // /usr/local/bin/obconformer 250 100 '/Users/chrisswain/Desktop/SampleFiles/emend copy.sdf' > '/Users/chrisswain/Desktop/obconformer.sdf'

}
