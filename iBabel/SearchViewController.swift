//
//  SearchViewController.swift
//  iBabel
//
//  Created by Chris Swain on 28/02/2020.
//  Copyright © 2020 macinchem. All rights reserved.
//

import Cocoa
import WebKit
import Foundation


class SearchViewController: NSViewController {
       @IBOutlet weak var inputFilepath: NSTextField!
       @IBOutlet weak var inputFiletype: NSPopUpButton!
       @IBOutlet weak var inputFileoptions: NSPopUpButton!
       var iFilepath = ""
       var theinputFileType = ""
       var iFileType = ""
       var iFileTypeOption = ""
       var istringOpt = ""
    
        @IBOutlet weak var outputFilepath: NSTextField!
        @IBOutlet weak var outputFiletype: NSPopUpButton!
        @IBOutlet weak var outputFileoptions: NSPopUpButton!
       var oFilepath = ""
       var theoutputFileType = ""
       var oFileType = ""
       var ofirstWord = "" // if need to add file etension
       var oFileTypeOption = ""
       var ostringOpt = ""
    
    @IBOutlet weak var obabelCommand: NSTextField!
    
    let temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
      @IBOutlet weak var molView: WKWebView!
    
    @IBOutlet weak var smartsSearch: NSTextField!
    @IBOutlet weak var smartsSearchoptions: NSPopUpButton!
    //@IBOutlet weak var queryFile: NSTextField!//not used
    @IBOutlet weak var similarityScore: NSTextField!
    var syntaxSimscore = ""
    
    //Fast Search Items
    
    @IBOutlet weak var fssearchPath: NSTextField!
    var ofssearchFilepath = ""
    
    var osmartsConvert = ""
    var obabelPath = ""
    var obshellCommand = ""
    
    @IBOutlet weak var obabelText: NSTextField!
    //path to desktop
   
    fileprivate let iFileTypes = ["autodetect from extension","abinit -- ABINIT Output Format","acesout -- ACES output format","acr -- ACR format","adfband -- ADF Band output format","adfdftb -- ADF DFTB output format","adfout -- ADF output format","alc -- Alchemy format","aoforce -- Turbomole AOFORCE output format","arc -- Accelrys/MSI Biosym/Insight II CAR format","axsf -- XCrySDen Structure Format","bgf -- MSI BGF format","box -- Dock 3.5 Box format","bs -- Ball and Stick format","c09out -- Crystal 09 output format","c3d1 -- Chem3D Cartesian 1 format","c3d2 -- Chem3D Cartesian 2 format","caccrt -- Cacao Cartesian format","can -- Canonical SMILES format","car -- Accelrys/MSI Biosym/Insight II CAR format","castep -- CASTEP format","ccc -- CCC format","cdjson -- ChemDoodle JSON","cdx -- ChemDraw binary format","cdxml -- ChemDraw CDXML format]","cif -- Crystallographic Information File","ck -- ChemKin format","cml -- Chemical Markup Language","cmlr -- CML Reaction format","cof -- Culgi object file format","CONFIG -- DL-POLY CONFIG","CONTCAR -- VASP format","CONTFF -- MDFF format","crk2d -- Chemical Resource Kit diagram(2D)","crk3d -- Chemical Resource Kit 3D format","ct -- ChemDraw Connection Table format","cub -- Gaussian cube format","cube -- Gaussian cube format","dallog -- DALTON output format","dalmol -- DALTON input format","dat -- Generic Output file format","dmol -- DMol3 coordinates format","dx -- OpenDX cube format for APBS","ent -- Protein Data Bank format","exyz -- Extended XYZ cartesian coordinates format","fa -- FASTA format","fasta -- FASTA format","fch -- Gaussian formatted checkpoint file format","fchk -- Gaussian formatted checkpoint file format","fck -- Gaussian formatted checkpoint file format","feat -- Feature format","fhiaims -- FHIaims XYZ format","fract -- Free Form Fractional format","fs -- Fastsearch format","fsa -- FASTA format","g03 -- Gaussian Output","g09 -- Gaussian Output","g16 -- Gaussian Output","g92 -- Gaussian Output","g94 -- Gaussian Output","g98 -- Gaussian Output","gal -- Gaussian Output","gam -- GAMESS Output","gamess -- GAMESS Output","gamin -- GAMESS Input","gamout -- GAMESS Output","got -- GULP format","gpr -- Ghemical format","gro -- GRO format","gukin -- GAMESS-UK Input","gukout -- GAMESS-UK Output","gzmat -- Gaussian Z-Matrix Input","hin -- HyperChem HIN format","HISTORY -- DL-POLY HISTORY","inchi -- InChI format","inp -- GAMESS Input","ins -- ShelX format","jin -- Jaguar input format","jout -- Jaguar output format","log -- Generic Output file format","lpmd -- LPMD format","mcdl -- MCDL format","mcif -- Macromolecular Crystallographic Info","MDFF -- MDFF format","mdl -- MDL MOL format","ml2 -- Sybyl Mol2 format","mmcif -- Macromolecular Crystallographic Info","mmd -- MacroModel format","mmod -- MacroModel format","mol -- MDL MOL format","mol2 -- Sybyl Mol2 format","mold -- Molden format","molden -- Molden format","molf -- Molden format","moo -- MOPAC Output format","mop -- MOPAC Cartesian format","mopcrt -- MOPAC Cartesian format","mopin -- MOPAC Internal","mopout -- MOPAC Output format","mpc -- MOPAC Cartesian format","mpo -- Molpro output format","mpqc -- MPQC output format","mrv -- Chemical Markup Language","msi -- Accelrys/MSI Cerius II MSI format","nwo -- NWChem output format","orca -- ORCA output format","out -- Generic Output file format","outmol -- DMol3 coordinates format","output -- Generic Output file format","pc -- PubChem format","pcjson -- PubChem JSON","pcm -- PCModel Format","pdb -- Protein Data Bank format","pdbqt -- AutoDock PDBQT format","png -- PNG 2D depiction","pos -- POS cartesian coordinates format","POSCAR -- VASP format","POSFF -- MDFF format","pqr -- PQR format","pqs -- Parallel Quantum Solutions format","prep -- Amber Prep format","pwscf -- PWscf format","qcout -- Q-Chem output format","res -- ShelX format","rsmi -- Reaction SMILES format","rxn -- MDL RXN format","sd -- MDL MOL format","sdf -- MDL MOL format","siesta -- SIESTA format","smi -- SMILES format","smiles -- SMILES format","smy -- SMILES format using Smiley parser","sy2 -- Sybyl Mol2 format","t41 -- ADF TAPE41 format","tdd -- Thermo format","text -- Read and write raw text","therm -- Thermo format","tmol -- TurboMole Coordinate format","txt -- Title format","txyz -- Tinker XYZ format","unixyz -- UniChem XYZ format","VASP -- VASP format","vmol -- ViewMol format","xml -- General XML format","xsf -- XCrySDen Structure Format","xyz -- XYZ cartesian coordinates format","yob -- YASARA.org YOB format"]
    //output file types
    fileprivate let oFileTypes = ["autodetect from extension","acesin -- ACES input format","adf -- ADF cartesian input format","alc -- Alchemy format","ascii -- ASCII format","bgf -- MSI BGF format","box -- Dock 3.5 Box format","bs -- Ball and Stick format","c3d1 -- Chem3D Cartesian 1 format","c3d2 -- Chem3D Cartesian 2 format","cac -- CAChe MolStruct format","caccrt -- Cacao Cartesian format","cache -- CAChe MolStruct format","cacint -- Cacao Internal format","can -- Canonical SMILES format","cdjson -- ChemDoodle JSON","cdxml -- ChemDraw CDXML format","cht -- Chemtool format","cif -- Crystallographic Information File","ck -- ChemKin format","cml -- Chemical Markup Language","cmlr -- CML Reaction format","cof -- Culgi object file format","com -- Gaussian Input","confabreport -- Confab report format","CONFIG -- DL-POLY CONFIG","CONTCAR -- VASP format","CONTFF -- MDFF format","copy -- Copy raw text","crk2d -- Chemical Resource Kit diagram(2D)","crk3d -- Chemical Resource Kit 3D format","csr -- Accelrys/MSI Quanta CSR format","cssr -- CSD CSSR format","ct -- ChemDraw Connection Table format","cub -- Gaussian cube format","cube -- Gaussian cube format","dalmol -- DALTON input format","dmol -- DMol3 coordinates format","dx -- OpenDX cube format for APBS","ent -- Protein Data Bank format","exyz -- Extended XYZ cartesian coordinates format","fa -- FASTA format","fasta -- FASTA format","feat -- Feature format","fh -- Fenske-Hall Z-Matrix format","fhiaims -- FHIaims XYZ format","fix -- SMILES FIX format","fps -- FPS text fingerprint format (Dalke)","fpt -- Fingerprint format","fract -- Free Form Fractional format","fs -- Fastsearch format","fsa -- FASTA format","gamin -- GAMESS Input","gau -- Gaussian Input","gjc -- Gaussian Input","gjf -- Gaussian Input","gpr -- Ghemical format","gr96 -- GROMOS96 format","gro -- GRO format","gukin -- GAMESS-UK Input","gukout -- GAMESS-UK Output","gzmat -- Gaussian Z-Matrix Input","hin -- HyperChem HIN format","inchi -- InChI format","inchikey -- InChIKey","inp -- GAMESS Input","jin -- Jaguar input format","k -- Compare molecules using InChI","lmpdat -- The LAMMPS data format]","lpmd -- LPMD format","mcdl -- MCDL format","mcif -- Macromolecular Crystallographic Info","MDFF -- MDFF format","mdl -- MDL MOL format","ml2 -- Sybyl Mol2 format","mmcif -- Macromolecular Crystallographic Info","mmd -- MacroModel format","mmod -- MacroModel format","mna -- Multilevel Neighborhoods of Atoms (MNA)","mol -- MDL MOL format","mol2 -- Sybyl Mol2 format","mold -- Molden format","molden -- Molden format","molf -- Molden format","molreport -- Open Babel molecule report","mop -- MOPAC Cartesian format","mopcrt -- MOPAC Cartesian format","mopin -- MOPAC Internal","mp -- Molpro input format","mpc -- MOPAC Cartesian format","mpd -- MolPrint2D format","mpqcin -- MPQC simplified input format","mrv -- Chemical Markup Language","msms -- M.F. Sanner's MSMS input format","nul -- Outputs nothing","nw -- NWChem input format","orcainp -- ORCA input format","outmol -- DMol3 coordinates format","paint -- Painter format","pcjson -- PubChem JSON","pcm -- PCModel Format","pdb -- Protein Data Bank format","pdbqt -- AutoDock PDBQT format","png -- PNG 2D depiction","pointcloud -- Point cloud on VDW surface","POSCAR -- VASP format","POSFF -- MDFF format","pov -- POV-Ray input format","pqr -- PQR format","pqs -- Parallel Quantum Solutions format","qcin -- Q-Chem input format","report -- Open Babel report format","rinchi -- RInChI","rsmi -- Reaction SMILES format","rxn -- MDL RXN format","sd -- MDL MOL format","sdf -- MDL MOL format","smi -- SMILES format","smiles -- SMILES format","stl -- STL 3D-printing format","svg -- SVG 2D depiction","sy2 -- Sybyl Mol2 format","tdd -- Thermo format","text -- Read and write raw text","therm -- Thermo format","tmol -- TurboMole Coordinate format","txt -- Title format","txyz -- Tinker XYZ format","unixyz -- UniChem XYZ format","VASP -- VASP format","vmol -- ViewMol format","xed -- XED format","xyz -- XYZ cartesian coordinates format","yob -- YASARA.org YOB format","zin -- ZINDO input format"]
    
    // File input/output type options
       fileprivate let inputMenuRead = ["Options", "-as  Output single bonds only", "-ab  Disable bonding entirely"]
       fileprivate let inputMenuCif = ["Options", "-as  Output single bonds only", "-ab  Disable bonding entirely", "-vs verbose", "-aB use bonds in file"]
       fileprivate let inputMenuMdl = ["Options", "-as determine chirality ", "-aS do not read stereochemistry from 0D MOL files", "-aT  title only", "-aP title and properties only"]
       fileprivate let inputMenuInchi = ["Options", "-an molecule name follows InChi", "-at add molecule name after InChI", "-aM include bonds to metal", "-au output only unique molecules"]
       fileprivate let inputMenuSmiles = ["Options", "-aa Preserve aromaticity present in the SMILES","aS Clean stereochemistry"]
    fileprivate let inputMenuMol2 = ["-ac Read UCSF Dock scores saved in comments preceding molecules"]
    
       fileprivate let outputMenuCml = ["Options", "-x1 write CML1", "-xa write array", "-xA not kekule", "-xm write metadata", "-xx omit XML", "-xc no format", "-xp write properties"]
       fileprivate let outputMenuCmlreact = ["Options", "xx omit XML declaration", "xl molecules in list"]
       fileprivate let outputMenuFasta = ["Options", "-xn omit title and comments"]
       fileprivate let outputMenuFpt = ["Options", "-xFP2", "-xFP3", "-xFP4"]
       fileprivate let outputMenuMop = ["Options", "-xk keywords", "-xf read file", "-xu write unit cell"]
       fileprivate let outputMenuMdl = ["Options",  "-x3  output V3000 (used for >999 atoms/bonds)", "-ax    write atomclass if available", "-xm Write no properties", "-xw  recalculate wedge and hash bonds", "-xv    always specify the valence in the valence field", "-xA  output in Alias form", "-xS    do not store cis/trans stereochemistry in 0D MOL files", "-xE    add an ASCII depiction of the molecule as a property", "-xH    use HYD extension (always on if mol contains zero-order bonds)"]
       fileprivate let outputMenuMpd = ["Options", "-xn prefix molecule names with name of file", "-xc use XML style separators", "-xii use IDX atom types of babel internal"]
       fileprivate let outputMenuSmi = ["Options", "-xc Canonical form", "-xn No molecule name", "-xt Only molecule name", "-xa Output atomclass", "-xh Explicit hydrogens", "-xi Exclude chirality", "-xr Radicals lower case", "-xU Universal SMILES", "-xI Inchified SMILES", "-xk Create Kekule SMILES instead of aromatic", "-xR Do not reuse bond closure symbols"]
       fileprivate let outputMenuCan = ["Options", "-xn No molecule name", "-xt Only molecule name", "-xi Includes isotopic and chiral markings"]
       fileprivate let outputMenuPov = ["Options", "-xc add checkerboard", "-xf add mirror sphere", "-xs add sky", "-xt transparent"]
       fileprivate let outputMenuPubchem = ["Options", "-xm    minified output", "-xw    use bond styles from input instead of perceived stereochemistry"]
       fileprivate let outputMenuChemDo = ["Options", "-xm    minified output", "-xv    verbose output", "-xw    use wedge/hash bonds from input instead of perceived stereochemistry"]
       fileprivate let outputMenuSybmol2 = ["Options", "-xl    Output ignores residue information ", "-xc    Write UCSF Dock scores saved in comments preceding molecules", "-xu    Do not write formal charge information in UNITY records"]
       fileprivate let outputMenuPdb = ["Options", "-xn    Do not write duplicate CONECT records to indicate bond order", "-xo    Write origin in space group label (CRYST1 section)"]
       fileprivate let outputMenuPng = ["Options", "-xC do not draw terminal C (and attached H) explicitly", "-xu no element-specific atom coloring", "-xd    do not display molecule name", "-xm do not add margins to the image", "-xA display aliases, if present"]
       fileprivate let outputMenuInchi = ["Options", "-xK    output InChIKey only", "-xt    add molecule name after InChI", "-xw    ignore less important warnings", "-xa    output auxiliary information", "-xl    display InChI log", "-xr    recalculate InChI", "-xs    recalculate wedge and hash bonds(2D structures only)", "-xu    output only unique molecules", "-xU    output only unique molecules and sort them", "-xe compare first molecule to others", "-xF    include fixed hydrogen layer", "-xM    include bonds to metal"]
    
    fileprivate let smartSearchmenuoptions = ["Choose", "matching", "not_matching"]
    
    
    override func viewDidLoad() {
        super.viewDidLoad()
        // Do view setup here.
        // Setup the pop up button with file types etc.
        inputFiletype.removeAllItems()
        inputFiletype.addItems(withTitles: iFileTypes)
        inputFiletype.selectItem(at: 0)
        outputFiletype.removeAllItems()
        outputFiletype.addItems(withTitles: oFileTypes)
        outputFiletype.selectItem(at: 0)
        smartsSearchoptions.removeAllItems()
        smartsSearchoptions.addItems(withTitles: smartSearchmenuoptions)
        smartsSearchoptions.selectItem(at: 0)
    }
    //get path to desktop

    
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
                  //dialog.allowedFileTypes        = [""];

               if (dialog.runModal() == NSApplication.ModalResponse.OK) {
                   let result = dialog.url // Pathname of the file as URL
                   let outputfolder = result?.deletingLastPathComponent()
                   var fsoutfile = result?.deletingPathExtension()
                      if (result != nil) {
                       let path = result!.path
                          inputFilepath.stringValue = path
                          outputFilepath.stringValue = outputfolder!.path + "/" //automatically populate outputfile
                        var newopath = fsoutfile?.path
                        fssearchPath.stringValue = newopath! + ".fs"  //automatically populate fsfile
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
        

    
    //set up input file type options
     @IBAction func inputFileTypeChosen(_ sender: Any) {
          if (sender as AnyObject).selectedItem?.title == "acr -- ACR format" {
             inputFileoptions.removeAllItems()
             inputFileoptions.addItems(withTitles: inputMenuRead)
             inputFileoptions.selectItem(at: 0)
             }
          else if (sender as AnyObject).selectedItem?.title == "adfout -- ADF output format" {
             inputFileoptions.removeAllItems()
             inputFileoptions.addItems(withTitles: inputMenuRead)
             inputFileoptions.selectItem(at: 0)
          }
         else if (sender as AnyObject).selectedItem?.title == "caccrt -- Cacao Cartesian format" {
            inputFileoptions.removeAllItems()
            inputFileoptions.addItems(withTitles: inputMenuRead)
            inputFileoptions.selectItem(at: 0)
         }
         else if (sender as AnyObject).selectedItem?.title == "car -- Accelrys/MSI Biosym/Insight II CAR format" {
                   inputFileoptions.removeAllItems()
                   inputFileoptions.addItems(withTitles: inputMenuRead)
                   inputFileoptions.selectItem(at: 0)
                }
         else if (sender as AnyObject).selectedItem?.title == "cif -- Crystallographic Information File" {
                   inputFileoptions.removeAllItems()
                   inputFileoptions.addItems(withTitles: inputMenuCif)
                   inputFileoptions.selectItem(at: 0)
                }
         else if (sender as AnyObject).selectedItem?.title == "cub -- Gaussian cube format" {
                   inputFileoptions.removeAllItems()
                   inputFileoptions.addItems(withTitles: inputMenuRead)
                   inputFileoptions.selectItem(at: 0)
                }
         else if (sender as AnyObject).selectedItem?.title == "cube -- Gaussian cube format" {
                   inputFileoptions.removeAllItems()
                   inputFileoptions.addItems(withTitles: inputMenuRead)
                   inputFileoptions.selectItem(at: 0)
                }
         else if (sender as AnyObject).selectedItem?.title == "dmol -- DMol3 coordinates format" {
                   inputFileoptions.removeAllItems()
                   inputFileoptions.addItems(withTitles: inputMenuRead)
                   inputFileoptions.selectItem(at: 0)
                }
     else if (sender as AnyObject).selectedItem?.title == "ent -- Protein Data Bank format" {
               inputFileoptions.removeAllItems()
               inputFileoptions.addItems(withTitles: inputMenuRead)
               inputFileoptions.selectItem(at: 0)
            }
     else if (sender as AnyObject).selectedItem?.title == "fch -- Gaussian formatted checkpoint file format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
             }
     else if (sender as AnyObject).selectedItem?.title == "feat -- Feature format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
             }
     else if (sender as AnyObject).selectedItem?.title == "fract -- Free Form Fractional format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
             }
     else if (sender as AnyObject).selectedItem?.title == "g09 -- Gaussian Output" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
             }
     else if (sender as AnyObject).selectedItem?.title == "g16 -- Gaussian Output" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "inchi -- InChI format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuInchi)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "mdl -- MDL MOL format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuMdl)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "mol -- MDL MOL format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuMdl)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "mol2 -- Sybyl Mol2 format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuMol2)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "mold -- Molden format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "molden -- Molden format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "molf -- Molden format" {
                  inputFileoptions.removeAllItems()
                  inputFileoptions.addItems(withTitles: inputMenuRead)
                  inputFileoptions.selectItem(at: 0)
                  }
     else if (sender as AnyObject).selectedItem?.title == "mop -- MOPAC Cartesian format" {
                  inputFileoptions.removeAllItems()
                  inputFileoptions.addItems(withTitles: inputMenuRead)
                  inputFileoptions.selectItem(at: 0)
                  }
     else if (sender as AnyObject).selectedItem?.title == "mopcrt -- MOPAC Cartesian format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "mopout -- MOPAC Output format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "mpqc -- MPQC output format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "nwo -- NWChem output format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "pdb -- Protein Data Bank format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "prep -- Amber Prep format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "qcout -- Q-Chem output format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "sd -- MDL MOL format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuMdl)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "sdf -- MDL MOL format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuMdl)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "smi -- SMILES format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuSmiles)
                 inputFileoptions.selectItem(at: 0)
                 }
    else if (sender as AnyObject).selectedItem?.title == "smiles -- SMILES format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuSmiles)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "tmol -- TurboMole Coordinate format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "unixyz -- UniChem XYZ format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "vmol -- ViewMol format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
                 }
     else if (sender as AnyObject).selectedItem?.title == "xyz -- XYZ cartesian coordinates format" {
                 inputFileoptions.removeAllItems()
                 inputFileoptions.addItems(withTitles: inputMenuRead)
                 inputFileoptions.selectItem(at: 0)
         }
     else {inputFileoptions.removeAllItems()}
         
     }
     
    //set up output file type options
     @IBAction func outputFileTypeChosen(_ sender: Any) {
         if (sender as AnyObject).selectedItem?.title == "cml -- Chemical Markup Language" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuCml)
             outputFileoptions.selectItem(at: 0)
         }
         else if (sender as AnyObject).selectedItem?.title == "cmlr -- CML Reaction format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuCmlreact)
             outputFileoptions.selectItem(at: 0)
             }
         else if (sender as AnyObject).selectedItem?.title == "cdjson -- ChemDoodle JSON" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuChemDo)
             outputFileoptions.selectItem(at: 0)
             }
         else if (sender as AnyObject).selectedItem?.title == "fa -- FASTA format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuFasta)
             outputFileoptions.selectItem(at: 0)
             }
         else if (sender as AnyObject).selectedItem?.title == "fasta -- FASTA format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuFasta)
             outputFileoptions.selectItem(at: 0)
             }
         else if (sender as AnyObject).selectedItem?.title == "fpt -- Fingerprint format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuFpt)
             outputFileoptions.selectItem(at: 0)
             }
         else if (sender as AnyObject).selectedItem?.title == "fs -- Fastsearch format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuFpt)
             outputFileoptions.selectItem(at: 0)
             }
         else if (sender as AnyObject).selectedItem?.title == "inchi -- InChI format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuInchi)
             outputFileoptions.selectItem(at: 0)
             }
         else if (sender as AnyObject).selectedItem?.title == "mol -- MDL MOL format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuMdl)
             outputFileoptions.selectItem(at: 0)
             }
         else if (sender as AnyObject).selectedItem?.title == "mdl -- MDL MOL format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuMdl)
             outputFileoptions.selectItem(at: 0)
             }
         else if (sender as AnyObject).selectedItem?.title == "mpd -- MolPrint2D format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuMpd)
             outputFileoptions.selectItem(at: 0)
             }
         else if (sender as AnyObject).selectedItem?.title == "mop -- MOPAC Cartesian format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuMop)
             outputFileoptions.selectItem(at: 0)
             }
         else if (sender as AnyObject).selectedItem?.title == "mopcrt -- MOPAC Cartesian format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuMop)
             outputFileoptions.selectItem(at: 0)
             }
         else if (sender as AnyObject).selectedItem?.title == "sd -- MDL MOL format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuMdl)
             outputFileoptions.selectItem(at: 0)
             }
         else if (sender as AnyObject).selectedItem?.title == "sdf -- MDL MOL format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuSmi)
             outputFileoptions.selectItem(at: 0)
             }
         else if (sender as AnyObject).selectedItem?.title == "smiles -- SMILES format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuSmi)
             outputFileoptions.selectItem(at: 0)
          }
         else if (sender as AnyObject).selectedItem?.title == "smi -- SMILES format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuSmi)
             outputFileoptions.selectItem(at: 0)
         }
         else if (sender as AnyObject).selectedItem?.title == "can -- Canonical SMILES format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuCan)
             outputFileoptions.selectItem(at: 0)
          }
         else if (sender as AnyObject).selectedItem?.title == "pov -- POV-Ray input format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuPov)
             outputFileoptions.selectItem(at: 0)
          }
         else if (sender as AnyObject).selectedItem?.title == "pcjson -- PubChem JSON" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuPubchem)
             outputFileoptions.selectItem(at: 0)
          }
         else if (sender as AnyObject).selectedItem?.title == "pdb -- Protein Data Bank format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuPdb)
             outputFileoptions.selectItem(at: 0)
         }
         else if (sender as AnyObject).selectedItem?.title == "png -- PNG 2D depiction" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuPng)
             outputFileoptions.selectItem(at: 0)
         }
         else if (sender as AnyObject).selectedItem?.title == "mol2 -- Sybyl Mol2 format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuSybmol2)
             outputFileoptions.selectItem(at: 0)
         }
         else if (sender as AnyObject).selectedItem?.title == "ml2 -- Sybyl Mol2 format" {
             outputFileoptions.removeAllItems()
             outputFileoptions.addItems(withTitles: outputMenuSybmol2)
             outputFileoptions.selectItem(at: 0)
         }
         else {outputFileoptions.removeAllItems()}
     }
    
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
        //print(molurl)
        molView.loadFileURL(molurl!, allowingReadAccessTo: molurl!.deletingLastPathComponent())
    }
    @IBAction func checkObabel(_ sender: Any) {
    //do the obabel stuff
    obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
   var iFilepath = "'" + inputFilepath.stringValue + "'"
    var oFilepath = "'" + outputFilepath.stringValue + "'"
    let theinputFileType = inputFiletype.title
    let theoutputFileType = outputFiletype.title
    let theinputFileoptions = inputFileoptions.title
    let theoutputFileoptions = outputFileoptions.title
    let smartsOptions = smartsSearchoptions.title
    let smartsQuery = smartsSearch.stringValue
    let simScore = similarityScore.stringValue
        //check if smilarity score is present
        if simScore != "" {
            var syntaxSimscore = " -at" + simScore
        }
   
        // match or no matching
        if smartsOptions == "Choose"{
            osmartsConvert = "-s " //default is matching
        }
        else if smartsOptions == "matching" {
            osmartsConvert = " -s " + smartsQuery + " "// need to add option to use file as query
        }
        else if smartsOptions == "not_matching" {
            osmartsConvert = " -v " + smartsQuery + " "
        }
    //get the input and output file types the first word of popup title e.g. mol2 -- Sybyl Mol2 format
        if theinputFileType == "autodetect from extension" {
        iFileType = ""
        }
        else {
            print(theinputFileType)
        let istringArr = theinputFileType.components(separatedBy: .whitespaces)
        let ifirstWord = istringArr.first
        iFileType = "-i" + (ifirstWord ?? "")
            //print(iFileType)
        }
        
        
        if theoutputFileType == "autodetect from extension" {
        oFileType = ""
        }
        else {
        let ostringArr = theoutputFileType.components(separatedBy: .whitespaces)
            ofirstWord = ostringArr.first ?? ""
            oFileType = "-o" + (ofirstWord)
        }
       
       
        //need to check if suffix is no output file
        let i = oFilepath.firstIndex(of: ".")
        if i == nil{
            
            oFilepath = oFilepath + "." + (ofirstWord)
        }
        
    //get the input and output file type options the first word of popup title e.g. -x3  output V3000
        if theinputFileoptions == "Options" {
               iFileTypeOption = ""
               }
        else {
            let istringOpt = theinputFileoptions.components(separatedBy: .whitespaces)
            iFileTypeOption = istringOpt.first ?? ""
            //print(iFileTypeOption)
        }
        if theoutputFileoptions == "Options" {
               oFileTypeOption = ""
               }
        else {
            let ostringOpt = theoutputFileoptions.components(separatedBy: .whitespaces)
            oFileTypeOption = ostringOpt.first ?? ""
        }
       obshellCommand = obabelPath + " " + iFileType + " " + iFilepath + " " + iFileTypeOption + " "  + oFileType + " " + oFileTypeOption + " -O " + oFilepath + osmartsConvert + " " + syntaxSimscore
        

        //self.obabelText.stringValue = obshellCommand
        print(obshellCommand)
        shell(obshellCommand)
        
    }
    //All the fs stuff
    //Creating fs file
    
    @IBAction func createFS(_ sender: Any) {
        //do the obabel stuff
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
        var iFilepath = "'" + inputFilepath.stringValue + "'"
        
        var ofssearchFilepath = fssearchPath.stringValue
        
        obshellCommand = obabelPath + " " + iFileType + " " + iFilepath + " -ofs -O " + ofssearchFilepath
        self.obabelText.stringValue = obshellCommand
        shell(obshellCommand)
    }
    
    @IBAction func chooseFSfile(_ sender: Any) {
        // get fs file
        let dialog = NSOpenPanel();
           
           dialog.title                   = "Choose the fastsearch file";
           dialog.showsResizeIndicator    = true;
           dialog.showsHiddenFiles        = false;
           dialog.canChooseDirectories    = true;
           dialog.canCreateDirectories    = true;
           dialog.allowsMultipleSelection = false;
           dialog.allowedFileTypes        = ["fs"];

        if (dialog.runModal() == NSApplication.ModalResponse.OK) {
            let result = dialog.url // Pathname of the file
               
               if (result != nil) {
                let path = result!.path
                   fssearchPath.stringValue = path
               }
           } else {
               // User clicked on "Cancel"
               return
           }
        
    }
    @IBAction func runFSsearch(_ sender: Any) {
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
        var ofssearchFilepath = fssearchPath.stringValue
        var oFilepath = outputFilepath.stringValue
         let theoutputFileType = outputFiletype.title
        let smartsOptions = smartsSearchoptions.title
        let smartsQuery = smartsSearch.stringValue
        let simScore = similarityScore.stringValue
        if simScore != "" {
            var syntaxSimscore = " -at" + simScore
        }
        //check have .fs file
        let i = ofssearchFilepath.firstIndex(of: ".")
        if i == nil{
            //alert
            let myalert = NSAlert.init()
            myalert.messageText = "check file type"
            myalert.informativeText = "Need to choose a .fs file"
            myalert.addButton(withTitle: "OK")
            myalert.runModal()
            
        }
       
        if smartsOptions == "Choose"{
            osmartsConvert = ""
        }
        else if smartsOptions == "matching" {
            osmartsConvert = " -s\"" + smartsQuery + "\""
        }
        else if smartsOptions == "not_matching" {
            osmartsConvert = " -v\"" + smartsQuery + "\""
        }
        obshellCommand = obabelPath + " " + ofssearchFilepath + " -O " + oFilepath + " " + syntaxSimscore + " " + osmartsConvert
        
        //obabel index.fs -O outfile.yyy  -s SMILES
        //obabel index.fs -O outfile.yyy -at0.7 -sSMILES  # Tanimoto >0.7
        self.obabelText.stringValue = obshellCommand
        shell(obshellCommand)
    }
    
}
