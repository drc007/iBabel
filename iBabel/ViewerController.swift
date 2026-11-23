//
//  ViewerController.swift
//  iBabel
//
//  Created by Chris Swain on 19/02/2020.
//  Copyright © 2020 macinchem. All rights reserved.
//

import Cocoa
import WebKit
import Foundation

@ objc class molecule: NSObject {
    @objc dynamic var molNumber: Int
    @objc dynamic var molName: String
    @objc dynamic var tag: Int
    @objc dynamic var filePath: String
    
    init(molNumber: Int, molName: String, tag: Int, filePath: String){
        self.molNumber = molNumber
        self.molName = molName
        self.tag = tag
        self.filePath = filePath
    }
}

class ViewerController: NSViewController {
    
    @IBOutlet var chemdataArraycontroller: NSArrayController!
    //@IBOutlet var chemdataAC: NSArrayController!
    dynamic var chemdataArray = [molecule]()
    @IBOutlet weak var molView: WKWebView!
    @IBOutlet weak var tableView: NSTableView!
    
    @IBOutlet weak var selectedCount: NSTextField!// number selected in table
    @IBOutlet weak var inputFilepath: NSTextField!
    @IBOutlet weak var inputFiletype: NSPopUpButton!
    @IBOutlet weak var outputFilepath: NSTextField!
    @IBOutlet weak var smartsString: NSTextField!
    @IBOutlet weak var matchOrnot: NSPopUpButton!
    
    
    @IBOutlet weak var display2D: NSButton!
    @IBOutlet weak var display3D: NSButton!
    
    
    
  var iFilepath = ""
  var oFilepath = ""
  var theinputFileType = ""
  var iFileType = ""
  var iFileTypeOption = ""
  var istringOpt = ""
  var obabelPath = ""
  var countobshellCommand = ""
  var countmols = ""
  var obshellCommand = ""
  var obshellresult = ""
  var obshellcountCommand = ""
  var obshelljoinCommand = ""
  var obshellcount = ""
  var tempoutputfileString = ""
  var selrow = ""
  var id = 0
  var obabelSel = ""
        var themols = [""]
        var molName = ""
        var numMols = 0
    var path = ""
    var theText = ""
    var themolsForPubchem = [""]
    var thelength: Int = 0
    var escapedString = ""
    var mySMILES = ""
    var allSMILES = ""
    var myshellcommand = ""
    var searchText = ""
    var searchResults = ""
    var smartsQuery = ""
    var osmartsConvert = ""
    var addSMARTScol = ""
    var the2dflag = 1
    let temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
    
    @IBOutlet weak var tmpTextbox: NSTextField!
    fileprivate let iFileTypes = ["autodetect from extension", "mol -- MDL MOL format","mol2 -- Sybyl Mol2 format", "sd -- MDL MOL format","sdf -- MDL MOL format", "smi -- SMILES", "smiles -- SMILES"]
    fileprivate let matchOrnotchoice = ["matching", "not_matching"]


    
     

    override func viewDidLoad() {
        super.viewDidLoad()
        // Do view setup here.
        inputFiletype.removeAllItems()
        inputFiletype.addItems(withTitles: iFileTypes)
        inputFiletype.selectItem(at: 0)
        matchOrnot.removeAllItems()
        matchOrnot.addItems(withTitles: matchOrnotchoice)
        matchOrnot.selectItem(at: 0)
        display2D.state = NSControl.StateValue.on
        
       tableView.target = self
        
        //MARK: test data set
        // self.chemDataAC.addObject(mol) // Array used for testing
        
//         chemdataArray.append(molecule(molNumber: 2, molName: "mol2", tag: 0, filePath: "/cs/ww/ert"))
//         chemdataArray.append(molecule(molNumber: 3, molName: "mol3", tag: 0, filePath: "/cs/ww/ert"))
//         chemdataArray.append(molecule(molNumber: 4, molName: "mol4", tag: 0, filePath: "/cs/ww/ert"))
//         chemdataArray.append(molecule(molNumber: 5, molName: "mol5", tag: 0, filePath: "/cs/ww/ert"))
//         chemdataArray.append(molecule(molNumber: 6, molName: "mol6", tag: 0, filePath: "/cs/ww/ert"))
//         chemdataArray.append(molecule(molNumber: 7, molName: "mol7", tag: 0, filePath: "/cs/ww/ert"))
//         chemdataArray.append(molecule(molNumber: 8, molName: "mol8", tag: 0, filePath: "/cs/ww/ert"))
//         chemdataArray.append(molecule(molNumber: 9, molName: "mol9", tag: 0, filePath: "/cs/ww/ert"))
//         chemdataArray.append(molecule(molNumber: 10, molName: "mol10", tag: 0, filePath: "/cs/ww/ert"))
//         chemdataArray.append(molecule(molNumber: 11, molName: "mol11", tag: 0, filePath: "/cs/ww/ert"))
//         chemdataArray.append(molecule(molNumber: 12, molName: "mol12", tag: 0, filePath: "/cs/ww/ert"))
//
//        self.chemdataAC.add(contentsOf: chemdataArray)
//
   let desktop = URL(fileURLWithPath: "/Users/")
        do {
            let temporaryDirectory = try FileManager.default.url(
                for: .itemReplacementDirectory,
                in: .userDomainMask,
                appropriateFor: desktop,
                create: true
            )
            
           // print(temporaryDirectory)
        } catch {
            // Handle the error.
        }
    }
   override func viewWillAppear() {
       super.viewWillAppear()
       
   }
    
    
    //MARK: function for submitting obabel shell scripts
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
    
    @IBAction func displayradioButtonChanged(_ sender: AnyObject) {
        
    }
    //MARK: Selecting the input file
    @IBAction func inputFileSelect(_ sender: Any) {
           // get input file
                  let dialog = NSOpenPanel();
                     
                     dialog.title                   = "Choose input file";
                     dialog.showsResizeIndicator    = true;
                     dialog.showsHiddenFiles        = false;
                     dialog.canChooseDirectories    = true;
                     dialog.canCreateDirectories    = true;
                     dialog.allowsMultipleSelection = false;
                    // dialog.allowedFileTypes        = ["cdx", "cdxml", "mdl", "mol", "mol2", "sd", "sdf", "smi", "smiles", "xyz"];

                  if (dialog.runModal() == NSApplication.ModalResponse.OK) {
                      let result = dialog.url // Pathname of the file
                       let path = result!.path
                       inputFilepath.stringValue = path
                         }
                      else {
                         // User clicked on "Cancel"
                         return
                     }
       }
    
    //MARK: Selecting output file
    
    @IBAction func outputFileSeelct(_ sender: Any) {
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
    
    //MARK: Code for displaying the clicked molecule
    @IBAction func tableClicked(_ sender: NSTableView) {
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
         smartsQuery = smartsString.stringValue
        // let iFilepath = inputFilepath.stringValue // need to get filepath from table
         //let theinputFileType = inputFiletype.title
        //print(temporaryDirectory)
        let tempdir = temporaryDirectory.path // removes file:// prefix
            //print(tempdir)
        let tempURLasstring =  String(describing: temporaryDirectory) // convert URL to string
        // 2D or 3D
        if display2D.state == NSControl.StateValue.on {

        selectedCount.stringValue = String(tableView.numberOfSelectedRows) //update number selected
        let selectedRow: Int = tableView.selectedRow
        if selectedRow != -1 {//ignore click on column headers
        let row = tableView.rowView(atRow: tableView.clickedRow, makeIfNecessary: false)
        let cellView = row?.view(atColumn: 0) as? NSTableCellView
        let id = cellView?.textField?.integerValue
        let pathView = row?.view(atColumn: 3) as? NSTableCellView
        let myPath = pathView?.textField?.stringValue
        var iFilepath = String(myPath!)
        if smartsQuery != "" {
               print(smartsQuery)
            self.addSMARTScol = " --highlight '" + smartsQuery + "' red"  // colours the SMARTS selection
           }

       var molid = String(id!)// string to include in command line
        obabelSel = " -f " + molid + " -l " + molid  //this selects the molecule
        oFilepath = " -opng -O " + tempdir +  "/myjunk.png  --Gen2D "
        
            obshellCommand = obabelPath + " " + iFilepath + obabelSel + oFilepath + addSMARTScol
        
    }
    print(obshellCommand)
    shell(obshellCommand)
    
    if let myURL = URL(string: tempURLasstring + "/myjunk.png"){
                        let myRequest = URLRequest(url: myURL)
                                  molView.load(myRequest)
    }
        }
        
        else {
            //3D dsplay
                selectedCount.stringValue = String(tableView.numberOfSelectedRows) //update number selected
                let selectedRow: Int = tableView.selectedRow
                if selectedRow != -1 {//ignore click on column headers
                let row = tableView.rowView(atRow: tableView.clickedRow, makeIfNecessary: false)
                let cellView = row?.view(atColumn: 0) as? NSTableCellView
                let id = cellView?.textField?.integerValue
                let pathView = row?.view(atColumn: 3) as? NSTableCellView
                let myPath = pathView?.textField?.stringValue
                var iFilepath = String(myPath!)
               
               let tempdir = temporaryDirectory.path // removes file:// prefix
               //print(tempdir)
               let tempURLasstring =  String(describing: temporaryDirectory) // convert URL to string
               let resourcePath = Bundle.main.resourcePath
               let subdir = URL(fileURLWithPath:resourcePath!).appendingPathComponent("forwebview")
               let subdirstring = subdir.absoluteString //convert URL to string to embed in the html

               var molid = String(id!)// string to include in command line
                obabelSel = " -f " + molid + " -l " + molid  //this selects the molecule
                oFilepath = " -osdf -O " + tempdir +  "/myjunk.sdf  "
                
                    obshellCommand = obabelPath + " " + iFilepath + obabelSel + " -osdf "
                
            
            print(obshellCommand)
            //coordinates for the web page
            let sdfText = shell(obshellCommand)
            
            //print(sdfText)
                    var theHtml = """
            <html>
                            <head>
                     <title>"3D structure"</title>
                     <script type="text/javascript"src="
            """
            + subdirstring +
            """
            3Dmol-min.js"></script>
                     </head>
                     <!-- molecule as SDF or PDB -->




                     <body>
                     <div style="height: 380px; width: 380px;"
                     class='viewer_3Dmoljs'
                     data-element='moldata_sdf'
                     data-datatype='sdf'
                     data-backgroundcolor='0xffffff'
                     data-style1='stick'></div>
                
            <textarea style="display: none;" id="moldata_sdf">v:U4C5Cr:4
            """
            + sdfText +
            """
            </textarea>
                     </body>
                     </html>
            """
                    
             print(theHtml)
                    
                    //let molurl = URL(string: "file:///Users/chrisswain/Public/forwebview/the3Dview.htm")
                    
                    let molurl = URL(string: tempURLasstring + "the3Dview.htm")
                    
                    do {
                        try theHtml.write(to: molurl!, atomically: true, encoding: String.Encoding.utf8)
                    
                    } catch {
                        // failed to write file – bad permissions, bad filename, missing permissions, or more likely it can't be converted to the encoding
                    }
                    
                    print("for webpage")
                    //print(molurl)
                                    
                    molView.loadFileURL(molurl!, allowingReadAccessTo: molurl!.deletingLastPathComponent())
                    
                                                           // molView.load(myRequest)
        }
        }
    }
    
    //MARK: Importing data
    @IBAction func importData(_ sender: Any) {
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
              var iFilepath = "'" + inputFilepath.stringValue + "'"
              
        
        //Get count of mols in file
                let oFileType = " -onul -v \'FFFFF\' 2>&1 |cut -d  \" \" -f1"
            obshellcountCommand = obabelPath + " " + iFilepath + " " + oFileType
            obshellcount = shell(obshellcountCommand)
        print(obshellcountCommand)
        print(obshellcount)
        numMols = (obshellcount as NSString).integerValue
        if numMols != 0 {
        print(numMols)
        //get names of mols
             obshellCommand = obabelPath +  " " + iFilepath + "  -osmi  -xt"
              print(obshellCommand)
              obshellresult = shell(obshellCommand)
              print(obshellresult)
        // chemdataArray.append(molecule(molNumber: 10, molName: "mol10", tag: 0, filePath: "/cs/ww/ert"))
        
        themols = obshellresult.components(separatedBy: "\n")
        print(themols)
        chemdataArray = [molecule]()// clear array to allow additional input files
        for n in 1...numMols {
          molName = themols[n - 1]
            // check if molecules have name
         if molName == "" {
              molName = "mol" + String(n)
              chemdataArray.append(molecule(molNumber: n, molName: molName, tag: 0, filePath: iFilepath))
          }
          else{
         chemdataArray.append(molecule(molNumber: n, molName: molName, tag: 0, filePath: iFilepath))
          }
          
        }
        self.chemdataArraycontroller.add(contentsOf: chemdataArray)
        }
    }
    // MARK: Using Pubchem for identifiers
    @IBAction func getPubchemlist(_ sender: Any) {
 
        
        guard let url = URL(string: inputFilepath.stringValue) else { return }
        // create filepath to save SMILES results from PubChem
        let thePath = url.deletingPathExtension()
        let theFullpath = thePath.path
        let theFullpathString = theFullpath + "pubchem.smi"
        
        do{
            let theText = try String( contentsOfFile: inputFilepath.stringValue, encoding: String.Encoding.utf8)
            print(url)
            print(theText)
                            themolsForPubchem = theText.components(separatedBy: "\n")
                            let thelength = (themolsForPubchem.count)
                            // loop through identifiers and get SMILES strings from PubChem
                            for n in 1...thelength {
                           var molName = themolsForPubchem[n - 1]
                            //print(molName)
                            escapedString = molName.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed)!
                            
                            let smilesURL = URL(string: "https://pubchem.ncbi.nlm.nih.gov/rest/pug/compound/name/" + escapedString + "/property/IsomericSMILES/TXT")
                            let smilesRequest = URLRequest(url: smilesURL!)
                            let config = URLSessionConfiguration.default
                            let session = URLSession(configuration: config)
                            //print(smilesRequest)
                            let task1 = session.dataTask(with: smilesRequest) {
                            (data, response, error) in
                                // check for any errors
                                guard error == nil else {
                                  print("error calling GET")
                                  print(error!)
                                  return
                                }
                                // make sure we got data
                                guard let responseData = data else {
                                  print("Error: did not receive data")
                                  return
                                }
                               // no data
                                let theData = String(decoding: responseData, as: UTF8.self)
                                if theData.contains("PUGREST") {
                                        print("no smiles")
                                }
                                else {
                                    let mySMILES = String(decoding: responseData, as: UTF8.self)
                                    //print(mySMILES) //remove line feed
                                    let replaced = mySMILES.replacingOccurrences(of: "\n", with: "\t")
                                    let replaced2 = molName.replacingOccurrences(of: "\n", with: "")
                                    var recordDetail  = (replaced + replaced2)
                                    //Save SMILES and identifier to outputfile
                                   let myshellcommand = "echo '" + recordDetail + "' >> " + theFullpathString
                                    self.shell(myshellcommand)
                                    //print(myshellcommand)
                                    }
                                
                                }
                            task1.resume()
                            }
            
        }
                   catch {/* error handling here */}
        //reset input file to the file containing the SMILES
        inputFilepath.stringValue = theFullpathString
    }
//MARK: export selection
    
    @IBAction func exportSelected(_ sender: Any) {
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
        let url = URL(string: inputFilepath.stringValue)
        let thePath = url?.deletingPathExtension()
        let theFullpath = thePath?.path
        let theFullpathString = theFullpath! + "export.sdf"
        outputFilepath.stringValue = theFullpathString //file results will be exported to
        let tempoutputfileString = theFullpath! + "temp.sdf" // file used for each individual export
        
        
         tableView.selectedRowIndexes.forEach { (selrow: Int) in print("Row: \(selrow)")
        let selectedRow = tableView.view(atColumn: 0, row: selrow, makeIfNecessary: true)
          let selectedRowTextField = selectedRow as? NSTableCellView
          let id = selectedRowTextField?.textField?.integerValue
         let selectedRowFile = tableView.view(atColumn: 3, row: selrow, makeIfNecessary: true)
         let selectedRowFileTextField = selectedRowFile as? NSTableCellView
         let iFile = selectedRowFileTextField?.textField?.stringValue
        // print(id!)
         var molid = String(id!)
         
             let obabelSel = " -f " + molid + " -l " + molid + " "
                 
             obshellCommand = obabelPath + " " + iFile! + obabelSel  + " -O " + tempoutputfileString
             print(obshellCommand)
          shell(obshellCommand)
         obshelljoinCommand = obabelPath + " " + tempoutputfileString + " " + theFullpathString + " -O " + theFullpathString
             shell(obshelljoinCommand)
             
             
            
             //obabel mymols.sdf -O myjoined.sdf -h -j
             //obabelPath + " " + iFile + " -f " + id! + " -l " + id! + " " + tempoutputfile.sdf
         }
    }
    //MARK: SMARTS filter
    
    @IBAction func smartsFilter(_ sender: Any) {
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
        var iFilepath = "'" + inputFilepath.stringValue + "'"
        
        let theinputFileType = inputFiletype.title
        smartsQuery = smartsString.stringValue
        let smartsMatch = matchOrnot.title
        searchText = ""// ensure string is empty for repeat searching
        
        if smartsMatch == "matching" {
            osmartsConvert = " -s '" + smartsQuery + "' "
        }
        else if smartsMatch == "not_matching" {
            osmartsConvert = " -v '" + smartsQuery + "' "
        }
        
        if theinputFileType == "autodetect from extension" {
        iFileType = ""
        }
        obshellCommand = obabelPath + " " + iFilepath + " " + iFileType + "  -osmi  -xt " + osmartsConvert
        
        searchResults = shell(obshellCommand)
       
        let themols = searchResults.components(separatedBy: "\n")
        numMols = (themols.count - 1)
        if numMols > 0 { // ensure there are some results
        print(numMols)
        for n in 1...numMols {
          molName = themols[n - 1]
            if n < numMols {
            searchText = searchText + " molName = '" + molName + "' OR "
            }
            else {
             searchText = searchText + " molName = '" + molName + "'"
            }
        }
        //print(searchText)
        let predicate = NSPredicate(format: searchText)
             //let predicate = NSPredicate(format: "molName CONTAINS[C] %@", searchText)
        self.chemdataArraycontroller.filterPredicate = predicate
        }
    }
    @IBAction func undoFilter(_ sender: Any) {
        self.chemdataArraycontroller.filterPredicate = nil
    }
    //MARK: Load editor
        @IBAction func loadEditor(_ sender: Any) {
            let tempdir = temporaryDirectory.path // removes file:// prefix
            //print(tempdir)
            let tempURLasstring =  String(describing: temporaryDirectory) // convert URL to string
            let resourcePath = Bundle.main.resourcePath
            let subdir = URL(fileURLWithPath:resourcePath!).appendingPathComponent("forwebview")
            let subdirstring = subdir.absoluteString //convert URL to string to embed in the html
            //set webPath to POSIX path of (rPath & "/jsme/jsme.nocache.js" as POSIX file)
            
            
            
            var theHtml = """
    <html>
    <head>
    <script type=\"text/javascript\" language=\"javascript\" src="
    """
    + subdirstring +
    """
    /jsme/jsme.nocache.js"></script>
    <script>
    //this function will be called after the JavaScriptApplet code has been loaded.
    function jsmeOnLoad() {
    jsmeApplet = new JSApplet.JSME(\"jsme_container\", \"380px\", \"340px\");
    }
    </script>
    </head>
    <body>
    <div id=\"jsme_container\"></div>
    </body>
    </html>
    """
    let molurl = URL(string: tempURLasstring + "theEditor.htm")
            
            do {
                try theHtml.write(to: molurl!, atomically: true, encoding: String.Encoding.utf8)
            
            } catch {
                // failed to write file – bad permissions, bad filename, missing permissions, or more likely it can't be converted to the encoding
            }
            
            print("for webpage")
            print(molurl)
            molView.loadFileURL(molurl!, allowingReadAccessTo: molurl!.deletingLastPathComponent())
    }
    //MARK: Delete all
    
    @IBAction func deleteAll(_ sender: Any) {
        chemdataArraycontroller.content = nil
             tableView.reloadData()
         }
    
}

