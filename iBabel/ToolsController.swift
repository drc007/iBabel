//
//  ToolsController.swift
//  iBabel
//
//  Created by Chris Swain on 22/02/2020.
//  Copyright © 2020 macinchem. All rights reserved.
//

import Cocoa
import WebKit

class ToolsController: NSViewController {
   
    @IBOutlet weak var viewitemspopup: NSPopUpButton!
    
    @IBOutlet weak var molView: WKWebView!
    
    @IBOutlet weak var containView: NSView!
    
    fileprivate let popupmenuitems = ["Choose", "obconformer", "obconfab", "obenergy", "obfit", "obgen", "obminimise", "obprobe", "obprop", "obrms", "obrotate", "obsym", "obtautomer", "obthermo", "obspectrophore", "obunix"]
let temporaryDirectory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)

    var vc1 : obtoolsviewcontroller!
    var vc2 : obconformerviewcontroller!
    var vc3 : obenergyviewcontroller!
    var vc4 : obfitviewcontroller!
    var vc5 : obconfabviewcontroller!
    var vc6 : obgenviewcontroller!
    var vc7 : obminimiseviewcontroller!
    var vc8 : obprobeviewcontroller!
    var vc9 : obpropviewcontroller!
    var vc10 : obrotateviewcontroller!
    var vc11 : obsymviewcontroller!
    var vc12 : obtautomerviewcontroller!
    var vc13 : obrmsdviewcontroller!
    var vc14 : obthermoviewcontroller!
    var vc15 : obspectrophoreviewcontroller!
    var vc16 : obunixviewcontroller!
    
        
    var vc1Active : Bool = false

    override func viewDidLoad() {
        super.viewDidLoad()

        // Make sure to set your storyboard identiefiers on ViewController1 and ViewController2
        vc1 = NSStoryboard(name: "Main", bundle: nil).instantiateController(withIdentifier: "obtoolsblank") as! obtoolsviewcontroller
        vc2 = NSStoryboard(name: "Main", bundle: nil).instantiateController(withIdentifier: "obconformer") as! obconformerviewcontroller
        vc3 = NSStoryboard(name: "Main", bundle: nil).instantiateController(withIdentifier: "obenergy") as! obenergyviewcontroller
        vc4 = NSStoryboard(name: "Main", bundle: nil).instantiateController(withIdentifier: "obfit") as! obfitviewcontroller
        vc5 = NSStoryboard(name: "Main", bundle: nil).instantiateController(withIdentifier: "obconfab") as! obconfabviewcontroller
        vc6 = NSStoryboard(name: "Main", bundle: nil).instantiateController(withIdentifier: "obgen") as! obgenviewcontroller
        vc7 = NSStoryboard(name: "Main", bundle: nil).instantiateController(withIdentifier: "obminimise") as! obminimiseviewcontroller
        vc8 = NSStoryboard(name: "Main", bundle: nil).instantiateController(withIdentifier: "obprobe") as! obprobeviewcontroller
        vc9 = NSStoryboard(name: "Main", bundle: nil).instantiateController(withIdentifier: "obprop") as! obpropviewcontroller
        vc10 = NSStoryboard(name: "Main", bundle: nil).instantiateController(withIdentifier: "obrotate") as! obrotateviewcontroller
        vc11 = NSStoryboard(name: "Main", bundle: nil).instantiateController(withIdentifier: "obsym") as! obsymviewcontroller
        vc12 = NSStoryboard(name: "Main", bundle: nil).instantiateController(withIdentifier: "obtautomer") as! obtautomerviewcontroller
        vc13 = NSStoryboard(name: "Main", bundle: nil).instantiateController(withIdentifier: "obrms") as! obrmsdviewcontroller
        vc14 = NSStoryboard(name: "Main", bundle: nil).instantiateController(withIdentifier: "obthermo") as! obthermoviewcontroller
        vc15 = NSStoryboard(name: "Main", bundle: nil).instantiateController(withIdentifier: "obspectrophore") as! obspectrophoreviewcontroller
        vc16 = NSStoryboard(name: "Main", bundle: nil).instantiateController(withIdentifier: "obunix") as? obunixviewcontroller
        
        self.addChild(vc1)
        self.addChild(vc2)
        self.addChild(vc3)
        self.addChild(vc4)
        self.addChild(vc5)
        self.addChild(vc6)
        self.addChild(vc7)
        self.addChild(vc8)
        self.addChild(vc9)
        self.addChild(vc10)
        self.addChild(vc11)
        self.addChild(vc12)
        self.addChild(vc13)
        self.addChild(vc14)
        self.addChild(vc15)
        self.addChild(vc16)
        vc1.view.frame = self.containView.bounds
        self.containView.addSubview(vc1.view)
        vc1Active = false

        viewitemspopup.removeAllItems()
             viewitemspopup.addItems(withTitles: popupmenuitems)
             viewitemspopup.selectItem(at: 0)
    }
    

    @IBAction func popupchosen(_ sender: Any) {
        if (sender as AnyObject).selectedItem?.title == "Choose" {
                for sView in self.containView.subviews {
                sView.removeFromSuperview()
                self.containView.addSubview(vc1.view)
            }
            
        }
        else if (sender as AnyObject).selectedItem?.title == "obconformer" {
               for sView in self.containView.subviews {
               sView.removeFromSuperview()
               self.containView.addSubview(vc2.view)
           }
            
            
        }
        else if (sender as AnyObject).selectedItem?.title == "obenergy" {
              for sView in self.containView.subviews {
               sView.removeFromSuperview()
               self.containView.addSubview(vc3.view)
           }
        }
        else if (sender as AnyObject).selectedItem?.title == "obfit" {
              for sView in self.containView.subviews {
               sView.removeFromSuperview()
               self.containView.addSubview(vc4.view)
           }
        }
        else if (sender as AnyObject).selectedItem?.title == "obconfab" {
              for sView in self.containView.subviews {
               sView.removeFromSuperview()
               self.containView.addSubview(vc5.view)
           }
        }
        else if (sender as AnyObject).selectedItem?.title == "obgen" {
              for sView in self.containView.subviews {
               sView.removeFromSuperview()
               self.containView.addSubview(vc6.view)
           }
        }
        else if (sender as AnyObject).selectedItem?.title == "obminimise" {
              for sView in self.containView.subviews {
              sView.removeFromSuperview()
              self.containView.addSubview(vc7.view)
            }
        }
        else if (sender as AnyObject).selectedItem?.title == "obprobe" {
              for sView in self.containView.subviews {
              sView.removeFromSuperview()
              self.containView.addSubview(vc8.view)
            }
        }
        else if (sender as AnyObject).selectedItem?.title == "obprop" {
              for sView in self.containView.subviews {
              sView.removeFromSuperview()
              self.containView.addSubview(vc9.view)
            }
        }
        else if (sender as AnyObject).selectedItem?.title == "obrotate" {
              for sView in self.containView.subviews {
              sView.removeFromSuperview()
              self.containView.addSubview(vc10.view)
            }
        }
        else if (sender as AnyObject).selectedItem?.title == "obsym" {
              for sView in self.containView.subviews {
              sView.removeFromSuperview()
              self.containView.addSubview(vc11.view)
             }
        }
        else if (sender as AnyObject).selectedItem?.title == "obtautomer" {
              for sView in self.containView.subviews {
              sView.removeFromSuperview()
              self.containView.addSubview(vc12.view)
             }
        }
        else if (sender as AnyObject).selectedItem?.title == "obrms" {
              for sView in self.containView.subviews {
              sView.removeFromSuperview()
              self.containView.addSubview(vc13.view)
             }
        }
        else if (sender as AnyObject).selectedItem?.title == "obthermo" {
              for sView in self.containView.subviews {
              sView.removeFromSuperview()
              self.containView.addSubview(vc14.view)
             }
        }
        else if (sender as AnyObject).selectedItem?.title == "obspectrophore" {
              for sView in self.containView.subviews {
              sView.removeFromSuperview()
              self.containView.addSubview(vc15.view)
             }
        }
        else if (sender as AnyObject).selectedItem?.title == "obunix" {
              for sView in self.containView.subviews {
              sView.removeFromSuperview()
              self.containView.addSubview(vc16.view)
             }
        }
    }
    
    @IBAction func LoadEditor(_ sender: Any) {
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

    
}
