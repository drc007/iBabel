//
//  Convertcontroller.swift
//  iBabel
//
//  Created by Chris Swain on 17/02/2020.
//  Copyright © 2020 macinchem. All rights reserved.
//

import Cocoa

class Convertcontroller: NSViewController {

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
    //obabel options
    var oHydrogens = ""
    var oPH = ""
    
    @IBOutlet weak var hydrogensPop: NSPopUpButton!
    
    @IBOutlet weak var thePH: NSTextField!
    //check boxes
    @IBOutlet weak var centreCordinates: NSButton!
    @IBOutlet weak var convertDativebonds: NSButton!
    @IBOutlet weak var onlyUniquemols: NSButton!
    @IBOutlet weak var joinIntosinglemol: NSButton!
    @IBOutlet weak var splitIntoindividualmols: NSButton!
    @IBOutlet weak var canonicaliseAtomorder: NSButton!
    @IBOutlet weak var filterOption: NSButton!
    @IBOutlet weak var filterProperties: NSTextField!
    
    @IBOutlet weak var zipoutput: NSButton!
    @IBOutlet weak var generate2D: NSButton!
    @IBOutlet weak var generate3D: NSButton!
    @IBOutlet weak var addTitleIndex: NSButton!
    @IBOutlet weak var theTitle: NSTextField!
    @IBOutlet weak var removeSalts: NSButton!
    
    var cenCordinates = ""
    var conDative = ""
    var onlyUnique = ""
    var joinmols = ""
    var splitmols = ""
    var genCanonical = ""
    var zipfile = ""
    var zipfileextension = ""
    var generate2Dmol = ""
    var generate3Dmol = ""
    var addTitle = ""
    var oTitle = ""
    var oremoveSalts = ""
    var toappend = ""
    var appendValues = ""
    var theFilterCommand = ""
    @IBOutlet weak var appendTotitle: NSButton!
    @IBOutlet weak var valueToappend: NSTextField!
    
    
    @IBOutlet weak var fromTo: NSTextField!
    @IBOutlet weak var convertAll: NSButton!
    @IBOutlet weak var convertSeletion: NSButton!
    
    var osmartsConvert = ""
    
    @IBOutlet weak var convertFrom: NSTextField!
    @IBOutlet weak var convertTo: NSTextField!
    
    
    var oConvert = ""
    var oconvertFrom = ""
    var oconvertTo = ""
    
    @IBOutlet weak var smartsConvertoptions: NSPopUpButton!
    @IBOutlet weak var smartsConvert: NSTextField!
    
    //text field to show command
    @IBOutlet weak var obabelText: NSTextField!
    
    //used to count molecules
    var obshellresult = ""
    
    //var obabelPath = "/Users/chrisswain/miniconda3/bin/obabel"
    var obabelPath = ""
    var obshellCommand = ""
    //options for using SMARTS
    fileprivate let smartConvertmenuoptions = ["Choose", "matching", "not_matching"]
    
    
    



    
    //input file types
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
    fileprivate let outputMenuPdbqt = ["Options", "-xr    Output as a rigid molecule (i.e. no branches or torsion tree)", "-xb    Enable automatic bonding", "-xc Combine separate molecular pieces of input into a single rigid molecule (requires r option or will have no effect)", "-xs, Output as a flexible residue", "-xp, Preserve atom indices from input file (default is to renumber atoms sequentially)"]
       fileprivate let outputMenuPng = ["Options", "-xC do not draw terminal C (and attached H) explicitly", "-xu no element-specific atom coloring", "-xd    do not display molecule name", "-xm do not add margins to the image", "-xA display aliases, if present"]
       fileprivate let outputMenuInchi = ["Options", "-xK    output InChIKey only", "-xt    add molecule name after InChI", "-xw    ignore less important warnings", "-xa    output auxiliary information", "-xl    display InChI log", "-xr    recalculate InChI", "-xs    recalculate wedge and hash bonds(2D structures only)", "-xu    output only unique molecules", "-xU    output only unique molecules and sort them", "-xe compare first molecule to others", "-xF    include fixed hydrogen layer", "-xM    include bonds to metal"]

fileprivate let hydrogensMenu = ["Choose", "-d Delete Hydrogens", "-h Add Hydrogens", "-p Add Hydrogens appropriate for pH", "--AddPolarH Add hydrogen to polar atoms"]
    
    

    override func viewDidLoad() {
        super.viewDidLoad()
        
        // Do any additional setup after loading the view.
        // Setup the pop up button with file types etc.
        inputFiletype.removeAllItems()
        inputFiletype.addItems(withTitles: iFileTypes)
        inputFiletype.selectItem(at: 0)
        outputFiletype.removeAllItems()
        outputFiletype.addItems(withTitles: oFileTypes)
        outputFiletype.selectItem(at: 0)
        smartsConvertoptions.removeAllItems()
        smartsConvertoptions.addItems(withTitles: smartConvertmenuoptions)
        smartsConvertoptions.selectItem(at: 0)
        hydrogensPop.removeAllItems()
        hydrogensPop.addItems(withTitles: hydrogensMenu)
        hydrogensPop.selectItem(at: 0)
        convertAll.state = NSControl.StateValue.on
        convertSeletion.state = NSControl.StateValue.off
        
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
  override var representedObject: Any? {
      didSet {
      // Update the view, if already loaded.
      }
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
                   let result = dialog.url // Pathname of the file
                    let outputfolder = result?.deletingLastPathComponent()
                      if (result != nil) {
                       let path = result!.path
                          inputFilepath.stringValue = path
                        outputFilepath.stringValue = outputfolder!.path + "/" //automatically populate outputfile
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
    
    //MARK: set up input file type options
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
    
   //MARK: set up output file type options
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
        else if (sender as AnyObject).selectedItem?.title == "pdbqt -- AutoDock PDBQT format" {
            outputFileoptions.removeAllItems()
            outputFileoptions.addItems(withTitles: outputMenuPdbqt)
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
    //MARK: Convert function
    @IBAction func convertFile(_ sender: Any) {
        //do the obabel stuff
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
        var iFilepath = "'" + inputFilepath.stringValue + "'"
        var oFilepath = "'" + outputFilepath.stringValue + "'"
        let theinputFileType = inputFiletype.title
        let theoutputFileType = outputFiletype.title
        let theinputFileoptions = inputFileoptions.title
        let theoutputFileoptions = outputFileoptions.title
        let hydrogenOptions = hydrogensPop.title
        let oPH = thePH.stringValue
        let theconvertFrom = convertFrom.stringValue
        let theconvertTo = convertTo.stringValue
        let smartsOptions = smartsConvertoptions.title
        let smartsQuery = smartsConvert.stringValue
        let filterCommand = filterProperties.stringValue
        
        
        
        //smartConvertmenuoptions = ["Choose", "matching", "not_matching"]
       
        if smartsOptions == "Choose"{
            osmartsConvert = ""
        }
        else if smartsOptions == "matching" {
            osmartsConvert = " -s " + smartsQuery + " "
        }
        else if smartsOptions == "not_matching" {
            osmartsConvert = " -v " + smartsQuery + " "
        }
        
        //checkboxes
        if centreCordinates.state == NSControl.StateValue.on {
            cenCordinates = " -c "
        }
        else {
            cenCordinates = ""
        }
        if convertDativebonds.state == NSControl.StateValue.on {
            conDative = " -b "
        }
        else {
            conDative = ""
        }
        if onlyUniquemols.state == NSControl.StateValue.on {
              onlyUnique = " --unique "
          }
        else {
              onlyUnique = ""
          }
        if joinIntosinglemol.state == NSControl.StateValue.on {
              joinmols = " --join "
          }
        else {
              joinmols = ""
          }
        if splitIntoindividualmols.state == NSControl.StateValue.on {
              splitmols = " -m "
          }
        else {
              splitmols = ""
          }
        if canonicaliseAtomorder.state == NSControl.StateValue.on {
              genCanonical = " --canonical  "
          }
        else {
              genCanonical = ""
          }
        if zipoutput.state == NSControl.StateValue.on {
              zipfile = " -z "
              zipfileextension = ".gz"
              oFilepath = oFilepath + zipfileextension
          }
        else {
              zipfile = ""
          }
        if generate2D.state == NSControl.StateValue.on {
                generate2Dmol = " --gen2d  "
        }
        else {
                generate2Dmol = ""
        }
        if generate3D.state == NSControl.StateValue.on {
                generate3Dmol = " --gen3d  "
        }
        else {
                generate3Dmol = ""
        }
        if addTitleIndex.state == NSControl.StateValue.on {
                oTitle = theTitle.stringValue
                addTitle = " --title  " + oTitle + " "
        }
        else {
                addTitle = ""
        }
        if appendTotitle.state == NSControl.StateValue.on{
            toappend = valueToappend.stringValue
            appendValues = " --append \"" + toappend + "\" "
        }
        if filterOption.state == NSControl.StateValue.on{
            theFilterCommand = " --filter \"" + filterCommand + "\"" //command needs to be in quotes
        }
        if removeSalts.state == NSControl.StateValue.on {
                oremoveSalts = " -r "
        }
        else {
                oremoveSalts = ""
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
        
        //get hydrogens
        if hydrogenOptions == "Choose" {
                    oHydrogens = ""
        }
        else {
            let oHydrogensOpt = hydrogenOptions.components(separatedBy: .whitespaces)
            oHydrogens = oHydrogensOpt.first ?? ""
        }
        //convert selection From/To
        if convertAll.state == NSControl.StateValue.on {
            oConvert = ""
        }
        else {
            oconvertFrom = "-f " + theconvertFrom
            oconvertTo = "-l " + theconvertTo
            
        }
        
               obshellCommand = obabelPath + " " + iFileType + " " + iFilepath + " " + iFileTypeOption + " " + oconvertFrom + " " + oconvertTo + " " + oFileType + " " + oFileTypeOption + " " + oHydrogens + " " + oPH + " -O " + oFilepath + cenCordinates + conDative + onlyUnique + joinmols + splitmols + genCanonical + zipfile + generate2Dmol + generate3Dmol + addTitle + oremoveSalts + osmartsConvert + appendValues + theFilterCommand
               print(obshellCommand)
               shell(obshellCommand)
        
    }
    //MARK: Check obabel
    @IBAction func checkObabel(_ sender: Any) {
            //do the obabel stuff
            obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
            var iFilepath = "'" + inputFilepath.stringValue + "'"
            var oFilepath = "'" + outputFilepath.stringValue + "'"
            let theinputFileType = inputFiletype.title
            let theoutputFileType = outputFiletype.title
            let theinputFileoptions = inputFileoptions.title
            let theoutputFileoptions = outputFileoptions.title
            let hydrogenOptions = hydrogensPop.title
            let oPH = thePH.stringValue
            let theconvertFrom = convertFrom.stringValue
            let theconvertTo = convertTo.stringValue
            let smartsOptions = smartsConvertoptions.title
            let smartsQuery = smartsConvert.stringValue
        let filterCommand = filterProperties.stringValue
            //smartConvertmenuoptions = ["Choose", "matching", "not_matching"]
           
            if smartsOptions == "Choose"{
                osmartsConvert = ""
            }
            else if smartsOptions == "matching" {
                osmartsConvert = " -s " + smartsQuery + " "
            }
            else if smartsOptions == "not_matching" {
                osmartsConvert = " -v " + smartsQuery + " "
            }
            
            //checkboxes
            if centreCordinates.state == NSControl.StateValue.on {
                cenCordinates = " -c "
            }
            else {
                cenCordinates = ""
            }
            if convertDativebonds.state == NSControl.StateValue.on {
                conDative = " -b "
            }
            else {
                conDative = ""
            }
            if onlyUniquemols.state == NSControl.StateValue.on {
                  onlyUnique = " --unique "
              }
            else {
                  onlyUnique = ""
              }
            if joinIntosinglemol.state == NSControl.StateValue.on {
                  joinmols = " --join "
              }
            else {
                  joinmols = ""
              }
            if splitIntoindividualmols.state == NSControl.StateValue.on {
                  splitmols = " -m "
              }
            else {
                  splitmols = ""
              }
            if canonicaliseAtomorder.state == NSControl.StateValue.on {
                  genCanonical = " --canonical  "
              }
            else {
                  genCanonical = ""
              }
            if zipoutput.state == NSControl.StateValue.on {
                  zipfile = " -z "
                  zipfileextension = ".gz"
                  oFilepath = oFilepath + zipfileextension
              }
            else {
                  zipfile = ""
              }
            if generate2D.state == NSControl.StateValue.on {
                    generate2Dmol = " --gen2d  "
            }
            else {
                    generate2Dmol = ""
            }
            if generate3D.state == NSControl.StateValue.on {
                    generate3Dmol = " --gen3d  "
            }
            else {
                    generate3Dmol = ""
            }
            if addTitleIndex.state == NSControl.StateValue.on {
                    oTitle = theTitle.stringValue
                    addTitle = " --title  " + oTitle + " "
            }
            else {
                    addTitle = ""
            }
            if appendTotitle.state == NSControl.StateValue.on{
            toappend = valueToappend.stringValue
            appendValues = " --append \"" + toappend + "\" "
            }
            if filterOption.state == NSControl.StateValue.on{
            theFilterCommand = " --filter \"" + filterCommand + "\"" //command needs to be in quotes
            }
            if removeSalts.state == NSControl.StateValue.on {
                    oremoveSalts = " -r "
            }
            else {
                    oremoveSalts = ""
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
            
            //get hydrogens
            if hydrogenOptions == "Choose" {
                        oHydrogens = ""
            }
            else {
                let oHydrogensOpt = hydrogenOptions.components(separatedBy: .whitespaces)
                oHydrogens = oHydrogensOpt.first ?? ""
            }
            //convert selection From/To
            if convertAll.state == NSControl.StateValue.on {
                oConvert = ""
            }
            else {
                oconvertFrom = "-f " + theconvertFrom
                oconvertTo = "-l " + theconvertTo
                
            }
            
    obshellCommand = obabelPath + " " + iFileType + " " + iFilepath + " " + iFileTypeOption + " " + oconvertFrom + " " + oconvertTo + " " + oFileType + " " + oFileTypeOption + " " + oHydrogens + " " + oPH + " -O " + oFilepath + cenCordinates + conDative + onlyUnique + joinmols + splitmols + genCanonical + zipfile + generate2Dmol + generate3Dmol + addTitle + oremoveSalts + osmartsConvert + appendValues + theFilterCommand
        

        self.obabelText.stringValue = obshellCommand
        
    }
    
    @IBAction func runObabelcommand(_ sender: Any) {
        
    
        obshellCommand = obabelText.stringValue
        print(obshellCommand)
        shell(obshellCommand)
    }
    //count structures
    @IBAction func countMols(_ sender: Any) {
        //do the obabel stuff
        obabelPath = UserDefaults.standard.string(forKey: "pathToobabel") ?? "Need obabel Path"
         var iFilepath = "'" + inputFilepath.stringValue + "'"
         
         let theinputFileType = inputFiletype.title
         let oFileType = " -onul -v \'FFFFF\' 2>&1 |cut -d  \" \" -f1"
       
    
        obshellCommand = obabelPath + " " + iFileType + " " + iFilepath + " " + oFileType
        print(obshellCommand)
        obshellresult = shell(obshellCommand)
        obshellresult = "The file contains " + obshellresult + "molecules"
        self.obabelText.stringValue = obshellresult
    }
    
    
    @IBAction func radioButtonChanged(_ sender: AnyObject) {
      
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
        self.obabelText.stringValue = mystring
        
    }
    
    @IBAction func filterHelp(_ sender: Any) {
        let filterHelptext = """
You can filter on two types of property:
        An SDF property, e.g. the identifier ROTATABLE_BOND could be a field, or a descriptor name e.g. MW is the ID of a descriptor which calculates molecular weight. Thus an example might be MW<130 ROTATABLE_BOND > 2
"""
        self.obabelText.stringValue = filterHelptext
    }
    
    
    
}


