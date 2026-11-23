//
//  obspectrophoreviewcontroller.swift
//  iBabel
//
//  Created by Chris Swain on 17/03/2020.
//  Copyright © 2020 macinchem. All rights reserved.
//

import Cocoa

class obspectrophoreviewcontroller: NSViewController {

    @IBOutlet weak var inputFilepath: NSTextField!
    
    @IBOutlet weak var spectrophoreFilepath: NSTextField!
    
    @IBOutlet weak var queryMolpath: NSTextField!
    
    @IBOutlet weak var searchResultspath: NSTextField!
    
    
  var obabelPath = ""
  var obshellCommand = ""
  var obshellResult = ""
    var queryMoltitle = ""
    var mol1array:[String] = []
    var mol1Doubles: [Double] = []
    var mainMoltitle = ""
    var mainMolarray:[String] = []
    var molRecord:[String] = []
    var molDouble:[Double] = []
    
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
    
    
    
    @IBAction func inputFile(_ sender: Any) {
        // get input file
        let dialog = NSOpenPanel();
           
           dialog.title                   = "Choose input file";
           dialog.showsResizeIndicator    = true;
           dialog.showsHiddenFiles        = false;
           dialog.canChooseDirectories    = true;
           dialog.canCreateDirectories    = true;
           dialog.allowsMultipleSelection = false;
           dialog.allowedFileTypes        = ["sdf"];

        if (dialog.runModal() == NSApplication.ModalResponse.OK) {
            let result = dialog.url // Pathname of the file
             let outputfile = result?.deletingPathExtension()
               if (result != nil) {
                let path = result!.path
                   inputFilepath.stringValue = path
                 spectrophoreFilepath.stringValue = outputfile!.path + ".spectrophore" //automatically populate outputfile
               }
           } else {
               // User clicked on "Cancel"
               return
           }
        
    }
    
    @IBAction func chooseSpectrophorefile(_ sender: Any) {
        // get spectrophore file
        let dialog = NSOpenPanel();
           
           dialog.title                   = "Choose input file";
           dialog.showsResizeIndicator    = true;
           dialog.showsHiddenFiles        = false;
           dialog.canChooseDirectories    = true;
           dialog.canCreateDirectories    = true;
           dialog.allowsMultipleSelection = false;
           dialog.allowedFileTypes        = ["spectrophore"];

        if (dialog.runModal() == NSApplication.ModalResponse.OK) {
            let result = dialog.url // Pathname of the file
            
               if (result != nil) {
                let path = result!.path
                   spectrophoreFilepath.stringValue = path
                
               }
           } else {
               // User clicked on "Cancel"
               return
           }
    }
    
    @IBAction func generateObspectrophore(_ sender: Any) {
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
        let fileUrl = URL(string: obabelPath)
               let thebaseURL =  fileUrl?.deletingLastPathComponent
               let obspectrophorePath = thebaseURL!().absoluteString + "obspectrophore"
               var iFilepath = "'" + inputFilepath.stringValue + "'"
              
               var oFilepath = "'" + spectrophoreFilepath.stringValue + "'"
        
        obshellCommand = obspectrophorePath + " -i " + iFilepath + " > " + oFilepath
        shell(obshellCommand)
        
    }
    
    @IBAction func chooseQueryfile(_ sender: Any) {
        // get query file
        let dialog = NSOpenPanel();
           
           dialog.title                   = "Choose input file";
           dialog.showsResizeIndicator    = true;
           dialog.showsHiddenFiles        = false;
           dialog.canChooseDirectories    = true;
           dialog.canCreateDirectories    = true;
           dialog.allowsMultipleSelection = false;
           dialog.allowedFileTypes        = ["sdf"];

        if (dialog.runModal() == NSApplication.ModalResponse.OK) {
            let result = dialog.url // Pathname of the file
             let outputfile = result?.deletingPathExtension()
               if (result != nil) {
                let path = result!.path
                   queryMolpath.stringValue = path
                 searchResultspath.stringValue = outputfile!.path + ".txt" //automatically populate outputfile
               }
           } else {
               // User clicked on "Cancel"
               return
           }
    }
    
   //MARK: query spectrophore
    @IBAction func runobspectrophoreSearch(_ sender: Any) {
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
        let fileUrl = URL(string: obabelPath)
               let thebaseURL =  fileUrl?.deletingLastPathComponent
               let obspectrophorePath = thebaseURL!().absoluteString + "obspectrophore"
               var iFilepath = "'" + queryMolpath.stringValue + "'"
                var oFilepath = "'" + searchResultspath.stringValue + "'"
                var mainFilePath = "'" + spectrophoreFilepath.stringValue + "'"
        
        obshellCommand = obspectrophorePath + " -i " + iFilepath
        let theText = shell(obshellCommand)
        
        let index = theText.range(of: "Angstrom\n\n")
        var thend = index?.upperBound
        let forArray = theText[(thend!)..<theText.endIndex]
        
        mol1array = forArray.components(separatedBy: "\t")  //might need to be \t or 4 spaces
        queryMoltitle = mol1array.first!
        mol1array.removeFirst(1)
        mol1array.removeLast(1) // need to check if command returns ended with /n
        mol1Doubles = mol1array.map { (value) -> Double in return Double(value)! } //this is used to compare with dataset

       let themainText = try! String(contentsOfFile: mainFilePath, encoding: String.Encoding.utf8)
        let mainIndex = themainText.range(of: "Angstrom\n\n")
        var themainend = mainIndex?.upperBound
        let textForarray = themainText[(themainend!)..<themainText.endIndex]
        let forMainArray = textForarray.components(separatedBy: "\n") as [String]
        let thelength = (forMainArray.count)
        print(thelength) // file created by obspectrophore contains final carriage return
        
        for n in 1...(thelength - 1) {
            var sum = 0.0
            var result = 0.0
            molRecord = forMainArray[n - 1].components(separatedBy: "\t") as [String]
            mainMoltitle = molRecord.first!
            molRecord.removeFirst(1) // remove moltitle
            molRecord.removeLast(1)  // remove trailing tab
            molDouble = molRecord.map { (value) -> Double in return Double(value)! }
            //mol1Doubles is query molecule
            for i in 0..<mol1Doubles.count
            {
              let temp =  ((mol1Doubles[i] - molDouble[i])*(mol1Doubles[i] - molDouble[i]))
                sum = sum + temp
                result = Double(sqrt(sum))

            }
            let theResult = mainMoltitle + "\t" + String(format: "%0.2f", arguments:[result])
         //print(mainMoltitle, result)

            
            let myshellcommand = "echo " + theResult + " >> " + oFilepath
            shell(myshellcommand)

        }

        
        
        
    }
    
    
    
}
