//
//  seekerController.swift
//  iBabel
//
//  Created by Chris Swain on 18/02/2020.
//  Copyright © 2020 macinchem. All rights reserved.
//

import Cocoa
import WebKit

class seekerController: NSViewController {

   
    @IBOutlet weak var queryEngine: NSPopUpButton!
    @IBOutlet weak var molView: WKWebView!
    @IBOutlet weak var smilesString: NSTextField!
    @IBOutlet weak var inChiKeystring: NSTextField!
    @IBOutlet weak var queryString: NSTextField!
    var obabelPath = ""
    var obshellCommand = ""
    var temp2 = ""
   
 
    var searchEngine = "CIR"
    var escapedString = ""
    var escapedInchi = ""
    var myInchikey = ""
    var engineLink = "https://cactus.nci.nih.gov/chemical/structure/" //Default search engine
    var molRepresention = "/image" // Default value for CIR
    var molSMILES = "/smiles" // Default value for CIR
    var molInhikey = "/stdinchikey" // Default value for CIR
    var molCID = "/cids/TXT"
    var chemSpiderapikey = ""
    let temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
    
    fileprivate let searchEngines = ["PubChem", "CIR", "PDB"]
    
    override func viewDidLoad() {
        super.viewDidLoad()
  
        queryEngine.removeAllItems()
        queryEngine.addItems(withTitles: searchEngines)
        queryEngine.selectItem(at: 0)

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

    
    //switching search engine
    @IBAction func queryEngineChanged(_ sender: Any) {
        if (sender as AnyObject).selectedItem?.title == "CIR" {
            engineLink = "https://cactus.nci.nih.gov/chemical/structure/"
            molRepresention = "/image"
            molSMILES = "/smiles"
            molInhikey = "/stdinchikey"
            searchEngine = "CIR"
           }
        else if (sender as AnyObject).selectedItem?.title == "PubChem" {
          engineLink = "https://pubchem.ncbi.nlm.nih.gov/rest/pug/compound/name/"
            molRepresention = "/PNG"
            molSMILES = "/property/IsomericSMILES/TXT" // get SMILES
            molInhikey = "/property/InChIKey/TXT"
            molCID = "/cids/TXT"// to get cid
            searchEngine = "PUB"
           }
        else if (sender as AnyObject).selectedItem?.title == "PDB" {
//https://cdn.rcsb.org/images/structures/uh/4uhw/4uhw_assembly-1.jpeg
                engineLink = "https://cdn.rcsb.org/images/structures/"
                molRepresention = "_assembly-1.jpeg"
                searchEngine = "PDB"
               }
                   
    }
    
    @IBAction func cirSearch(_ sender: Any) {
        let cirQuery = queryString.stringValue
        // ensure url safe
               escapedString = cirQuery.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed)!
               //let engineLink = "http://cactus.nci.nih.gov/chemical/structure/"
              // let molRepresention = "/image"
        if cirQuery.isEmpty {
            print("No Query")// no query string
        } else {
            if searchEngine == "CIR" {
                //print(searchEngine)
        if let myURL = URL(string: engineLink + escapedString + molRepresention){
            let myRequest = URLRequest(url: myURL)
        molView.load(myRequest)
        }
                }
                else if searchEngine == "PUB" {
                       // print(searchEngine)
                    if let myURL = URL(string: engineLink + escapedString + molRepresention){
                              let myRequest = URLRequest(url: myURL)
                          molView.load(myRequest)
                }
                    }
            else if searchEngine == "PDB" {
                    print(searchEngine)
                //https://cdn.rcsb.org/images/rutgers/f8/2f8i/2f8i.pdb1-500.jpg (old version)
                //https://cdn.rcsb.org/images/structures/uh/4uhw/4uhw_assembly-1.jpeg
                //webstring format /uh/4uhw/4uhw
                var tempstring = escapedString
                tempstring.remove(at: tempstring.index(before: tempstring.endIndex))
                tempstring.remove(at: tempstring.startIndex)
                var webString = (tempstring + "/" + escapedString + "/" + escapedString)
                webString = webString.lowercased()// needs to be all lowercase
                   if let myURL = URL(string: engineLink + webString + molRepresention){
                    print(myURL)
                                        let myRequest = URLRequest(url: myURL)
                                       molView.load(myRequest)
                }
                               }
                }
    }
    @IBAction func getSMILES(_ sender: Any) {
        //Get SMILES
        let cirQuery = queryString.stringValue
        escapedString = cirQuery.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed)!
        self.smilesString.stringValue = ""
       self.inChiKeystring.stringValue = ""
        let smilesURL = URL(string: engineLink + escapedString + molSMILES)
        let inchikeyURL = URL(string: engineLink + escapedString + molInhikey)
        let smilesRequest = URLRequest(url: smilesURL!)
        let inchikeyRequest = URLRequest(url: inchikeyURL!)
        let config = URLSessionConfiguration.default
        let session = URLSession(configuration: config)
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
            let mySMILES = String(decoding: responseData, as: UTF8.self)
            //need to update on main thread
            DispatchQueue.main.async {
            self.smilesString.stringValue = mySMILES
            }
            
        }
        task1.resume()
        //Get InChiKey
        let task2 = session.dataTask(with: inchikeyRequest) {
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
            var myInchikey = String(decoding: responseData, as: UTF8.self)
            //ensure only the inchikey
            myInchikey = myInchikey.replacingOccurrences(of: "InChIKey=", with: "")
            //need to update on main thread
            DispatchQueue.main.async {
                self.inChiKeystring.stringValue = myInchikey
            }
            
        }
        task2.resume()
    }
    //search unichem
    @IBAction func searchUnichem(_ sender: Any) {
        let inchiQuery = inChiKeystring.stringValue
        let cirQuery = queryString.stringValue
        escapedString = cirQuery.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed)!
        escapedInchi = inchiQuery.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed)!
        NSWorkspace.shared.open(URL(string: "https://www.ebi.ac.uk/unichem/frontpage/results?queryText=" + escapedInchi + "&kind=InChIKey&sources=&incl=exclude")!)
    }
  
  
    
    
    @IBAction func loadTestImage(_ sender: Any) {
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
        let theSMILES = smilesString.stringValue
        
      // print(temporaryDirectory)
        let tempdir = temporaryDirectory.path // removes file:// prefix
        //print(tempdir)
        let tempURLasstring =  String(describing: temporaryDirectory) // convert URL to string
        
        ////Users/chrisswain/miniconda3/bin/obabel -:'c1ccccc1'    -opng    -O  /var/folders/_f/l8dgpgtx607_r4g96937ts7r0000gn/T/myjunk.png
        obshellCommand = obabelPath + " -:'" + theSMILES + "' -opng -O '" + tempdir +  "/myjunk.png'"
        //print(obshellCommand)
        shell(obshellCommand)
        
        if let myURL = URL(string: tempURLasstring + "/myjunk.png"){
                                     let myRequest = URLRequest(url: myURL)
                                    molView.load(myRequest)
        }
    }
    
    @IBAction func display3D(_ sender: Any) {
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
        //escapedString is the query string molecule name or PDBcode
        // The forst part uses RCSB to display proteins
        if searchEngine == "PDB"{
            
            let resourcePath = Bundle.main.resourcePath
            let subdir = URL(fileURLWithPath:resourcePath!).appendingPathComponent("forwebview")
            let subdirstring = subdir.absoluteString //convert URL to string to embed in the html for path to 3Dmol
            //download pdb file
        
           
                
//below loads PDB file from RSCB remotely and so won't work in Webview
           var thewebHtml = """
<html>
                <head>
         <title>"3D structure"</title>

 <script src="https://3Dmol.org/build/3Dmol-min.js" async></script>
         </head>
         <!-- molecule as SDF or PDB -->
<body>
  <div style="height: 700px; width: 700px; position: relative;" class='viewer_3Dmoljs' data-pdb='
"""
+ escapedString +
            
"""
' data-backgroundcolor='0xffffff' data-style='stick'></div>

</body>
</html>
"""

            
                   let tempdir = temporaryDirectory.path // removes file:// prefix
                   //print(tempdir)
                   let tempURLasstring =  String(describing: temporaryDirectory) // convert URL to string
             
            // let molurl = URL(string: tempURLasstring + "the3Dview.htm")// for iBabel
            let molurlweb = URL(string: tempURLasstring + "the3Dwebview.htm")// for Web Browser
             //for use in web browser
             do {
             
                 try thewebHtml.write(to: molurlweb!, atomically: true, encoding: String.Encoding.utf8)
             } catch {
                 // failed to write file – bad permissions, bad filename, missing permissions, or more likely it can't be converted to the encoding
             }
             
                  //let moldir = molurl.path // removes file:// prefix
                 //let molurlAsString = "3Dmol-min.js" //String(describing: moldir) // convert URL to string
             print("for webpage")
           
            //open web browser
           if let url = URL(string: tempURLasstring + "the3Dwebview.htm") { NSWorkspace.shared.open(url) }

             //try loading into webview
            // molView.loadFileURL(molurl!, allowingReadAccessTo: molurl!.deletingLastPathComponent())
        }
            // for small molecules !!!!
        else {
              let theSMILES = smilesString.stringValue
        //need to link to 3Dmol-min.js in the app resources
            let resourcePath = Bundle.main.resourcePath
            let subdir = URL(fileURLWithPath:resourcePath!).appendingPathComponent("forwebview")
            let subdirstring = subdir.absoluteString //convert URL to string to embed in the html
             obshellCommand = obabelPath + " -:'" + theSMILES + "' -osdf --gen3D"
         //print(obshellCommand)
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
        
        
             // print(temporaryDirectory)
       
              let tempdir = temporaryDirectory.path // removes file:// prefix
              //print(tempdir)
              let tempURLasstring =  String(describing: temporaryDirectory) // convert URL to string
        
             // let molurl = Bundle.main.url(forResource: "the3Dview", withExtension: "htm", subdirectory: "forwebview")! //link to 3Dmolwebpage
        
           
        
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
              
           
            //let fileURL = temporaryDirectory.appendingPathComponent(file)
     
             
              
              ////Users/chrisswain/miniconda3/bin/obabel -:'c1ccccc1'    -opng    -O  /var/folders/_f/l8dgpgtx607_r4g96937ts7r0000gn/T/myjunk.png
              obshellCommand = obabelPath + " -:'" + theSMILES + "' -osdf -O '" + tempdir +  "/myjunk.sdf' --gen3D"
              print(obshellCommand)
              shell(obshellCommand)
              
            //  if let myURL = URL(string: tempURLasstring + "the3Dview.htm")
             // if let myURL = URL(string: "file:///Users/chrisswain/Public/the3Dview.htm")
               
        }
    
              
    }
    
    
}
