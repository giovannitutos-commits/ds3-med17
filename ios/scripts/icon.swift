import AppKit
import Foundation
let root=URL(fileURLWithPath:CommandLine.arguments[1])
let folder=root.appendingPathComponent("Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
let source=URL(fileURLWithPath:CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("icon-android.png.b64")
let raw=try String(contentsOf:source,encoding:.utf8)
guard let data=Data(base64Encoded:raw,options:.ignoreUnknownCharacters),let image=NSBitmapImageRep(data:data),image.pixelsWide==1024,image.pixelsHigh==1024,!image.hasAlpha else{fatalError("Invalid Android source icon")}
try data.write(to:folder.appendingPathComponent("icon.png"))
let json:[String:Any]=["images":[["idiom":"universal","platform":"ios","size":"1024x1024","filename":"icon.png"]],"info":["version":1,"author":"xcode"]]
try JSONSerialization.data(withJSONObject:json,options:.prettyPrinted).write(to:folder.appendingPathComponent("Contents.json"))
