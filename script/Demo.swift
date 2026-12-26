import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let folder=URL(fileURLWithPath:CommandLine.arguments[1])
let docs=URL(fileURLWithPath:CommandLine.arguments[2])
func movie(_ name:String,_ frames:[String],seconds:Double)throws {
    let output=docs.appendingPathComponent(name+".gif")
    let data=NSMutableData()
    guard let dest=CGImageDestinationCreateWithData(data,UTType.gif.identifier as CFString,frames.count,nil) else {exit(1)}
    CGImageDestinationSetProperties(dest,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
    for frame in frames {
        let file=folder.appendingPathComponent(frame+".png")
        guard let source=CGImageSourceCreateWithURL(file as CFURL,nil),let image=CGImageSourceCreateImageAtIndex(source,0,nil),
              let ctx=CGContext(data:nil,width:1100,height:710,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else {exit(2)}
        ctx.setFillColor(red:0.91,green:0.92,blue:0.94,alpha:1)
        ctx.fill(CGRect(x:0,y:0,width:1100,height:710))
        let logical=frame.contains("EN") && (frame.hasPrefix("Hunks") || frame.hasPrefix("Search") || frame.hasPrefix("Find") || frame.hasPrefix("Rescue") || frame.hasPrefix("Offline") || frame.hasPrefix("Recovered") || frame.hasPrefix("Trial") || frame.hasPrefix("Compare")) ? 846.0:1100.0
        let scale=min(logical/CGFloat(image.width),710/CGFloat(image.height))
        let w=CGFloat(image.width)*scale,h=CGFloat(image.height)*scale
        ctx.interpolationQuality = .high
        ctx.setShadow(offset:CGSize(width:0,height:-6),blur:22,color:CGColor(gray:0,alpha:0.17))
        ctx.draw(image,in:CGRect(x:(1100-w)/2,y:(710-h)/2,width:w,height:h))
        guard let rendered=ctx.makeImage() else {exit(3)}
        CGImageDestinationAddImage(dest,rendered,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:seconds]] as CFDictionary)
    }
    guard CGImageDestinationFinalize(dest),let result=CGImageSourceCreateWithData(data,nil),CGImageSourceGetCount(result)==frames.count else {exit(4)}
    var duration=0.0
    for i in frames.indices {
        guard let info=CGImageSourceCopyPropertiesAtIndex(result,i,nil) as? [String:Any],
              let gif=info[kCGImagePropertyGIFDictionary as String] as? [String:Any],
              let seconds=gif[kCGImagePropertyGIFDelayTime as String] as? Double,
              CGImageSourceCreateImageAtIndex(result,i,nil) != nil else {exit(5)}
        duration+=seconds
    }
    guard duration==Double(frames.count)*seconds else {exit(6)}
    try (data as Data).write(to:output,options:.atomic)
    print(name,"Verified \(frames.count) frames, \(duration) seconds.")
}
try movie("demo",["English","RefreshEN","HunksEN","VerifiedEN","KeptEN"],seconds:3)
try movie("keep",["English","TaskDetailEN","KeepEN"],seconds:4)
try movie("search",["English","FindEN","SearchEN","RefreshEN","CompareEN"],seconds:4)
try movie("rescue",["English","RescueEN","OfflineEN","RecoveredEN","TrialEN"],seconds:3)
