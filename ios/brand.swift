#!/usr/bin/env swift
// Regenerate the local vector assets with 'swift ios/brand.swift' from the repository root.
import AppKit
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let vectors = root.appendingPathComponent("app/src/main/res/drawable")
let assets = root.appendingPathComponent("ios/HiYoung/Assets.xcassets")
let fm = FileManager.default

func manifest(_ path: URL, _ fields: [String:Any] = [:]) throws {
    var value = fields
    value["info"] = ["version":1, "author":"xcode"]
    try JSONSerialization.data(withJSONObject:value,options:[.prettyPrinted,.sortedKeys])
        .write(to:path.appendingPathComponent("Contents.json"))
}

try manifest(assets)
for (name, input) in [("HiGlyph","iyoung_mark_light"),("YoungLetters","iyoung_letters"),("SoYoungLetters","soyoung_letters"),("IYoungTitle","iyoung_title")] {
    let xml = try XMLDocument(contentsOf:vectors.appendingPathComponent(input + ".xml"))
    let el = xml.rootElement()!
    func attr(_ node: XMLElement, _ key: String) -> String {
        node.attribute(forName:"android:\(key)")?.stringValue ?? "0"
    }
    let w = attr(el,"viewportWidth"), h = attr(el,"viewportHeight")
    var svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(w)\" height=\"\(h)\" viewBox=\"0 0 \(w) \(h)\">\n"
    for g in el.elements(forName:"group") {
        svg += "  <g transform=\"translate(\(attr(g,"translateX")) \(attr(g,"translateY")))\">\n"
        for path in g.elements(forName:"path").prefix(1) {
            svg += "    <path fill=\"#000\" stroke=\"#000\" stroke-width=\"\(attr(path,"strokeWidth"))\" d=\"\(attr(path,"pathData"))\"/>\n"
        }
        svg += "  </g>\n"
    }
    svg += "</svg>\n"
    let dir = assets.appendingPathComponent(name + ".imageset")
    try fm.createDirectory(at:dir,withIntermediateDirectories:true)
    try svg.write(to:dir.appendingPathComponent(name+".svg"), atomically:true, encoding:.utf8)
    try manifest(dir,["images":[["filename":name+".svg","idiom":"universal"]],"properties":["preserves-vector-representation":true,"template-rendering-intent":"template"]])
}

// Build the icon from the same bare mark on a full-bleed, opaque iOS canvas.
let icon = assets.appendingPathComponent("AppIcon.appiconset")
try fm.createDirectory(at: icon, withIntermediateDirectories: true)
let canvas = CGContext(data:nil, width:1024, height:1024, bitsPerComponent:8, bytesPerRow:4096, space:CGColorSpaceCreateDeviceRGB(), bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
let ctx = NSGraphicsContext(cgContext:canvas,flipped:false)
NSGraphicsContext.current = ctx
NSGradient(starting:NSColor(white:0.995,alpha:1),ending:NSColor(red:0.922,green:0.936,blue:0.954,alpha:1))!.draw(in:NSRect(x:0,y:0,width:1024,height:1024),angle:-80)
let image = NSImage(contentsOf:assets.appendingPathComponent("HiGlyph.imageset/HiGlyph.svg"))!
let rect = NSRect(x:69,y:69,width:886,height:886)
ctx.cgContext.beginTransparencyLayer(auxiliaryInfo:nil)
image.draw(in:rect)
NSColor(red:40/255,green:41/255,blue:46/255,alpha:1).setFill()
rect.fill(using:.sourceAtop)
ctx.cgContext.endTransparencyLayer()
NSColor(red:169/255,green:234/255,blue:106/255,alpha:1).setFill()
let scale = 886.0 / 674.0
NSBezierPath(ovalIn:NSRect(x:69+395*scale,y:69+434*scale,width:192*scale,height:192*scale)).fill()
NSGraphicsContext.current = nil
let png = NSBitmapImageRep(cgImage:canvas.makeImage()!)
try png.representation(using:.png,properties:[:])!.write(to:icon.appendingPathComponent("AppIcon.png"))
try manifest(icon,["images":[["idiom":"universal","platform":"ios","size":"1024x1024","filename":"AppIcon.png"]]])
