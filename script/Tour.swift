import AVFoundation
import AppKit

// Ten screenshots from the synthetic Aurora project. No screen recording.
let shots=[
    ("English","An agent changed the night palette."),
    ("TitleEN","Then you edited the title."),
    ("RefreshEN","Another task changed the refresh interval."),
    ("TaskDetailEN","Inspect the task and its changed files."),
    ("HunksEN","Review the edits before undoing them."),
    ("VerifiedEN","Check the selected undo in a fresh copy."),
    ("KeptEN","Your later changes survive."),
    ("KeepEN","Or extract useful edits as a patch."),
    ("RegressionEN","Test old snapshots in separate copies."),
    ("LocatedEN","Recheck the last pass and first failure.")
]
let input=URL(fileURLWithPath:CommandLine.arguments[1])
let output=URL(fileURLWithPath:CommandLine.arguments[2])
let tmp=input.appendingPathComponent(UUID().uuidString+".mp4")
let writer=try AVAssetWriter(outputURL:tmp,fileType:.mp4)
let track=AVAssetWriterInput(mediaType:.video,outputSettings:[
    AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:1280,AVVideoHeightKey:864,
    AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:3800000,AVVideoMaxKeyFrameIntervalKey:30]])
let buffer=AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:track,sourcePixelBufferAttributes:[
    kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,
    kCVPixelBufferWidthKey as String:1280,kCVPixelBufferHeightKey as String:864])
writer.add(track)
precondition(writer.startWriting())
writer.startSession(atSourceTime:.zero)
func frame(_ shot:CGImage,_ caption:String,_ tick:Int)->CVPixelBuffer {
    var value:CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil,buffer.pixelBufferPool!,&value)
    let pixel=value!
    CVPixelBufferLockBaseAddress(pixel,[])
    defer {CVPixelBufferUnlockBaseAddress(pixel,[])}
    let c=CGContext(data:CVPixelBufferGetBaseAddress(pixel),width:1280,height:864,bitsPerComponent:8,bytesPerRow:CVPixelBufferGetBytesPerRow(pixel),space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedFirst.rawValue|CGBitmapInfo.byteOrder32Little.rawValue)!
    c.setFillColor(CGColor(red:0.051,green:0.099,blue:0.12,alpha:1))
    c.fill(CGRect(x:0,y:0,width:1280,height:864))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=NSGraphicsContext(cgContext:c,flipped:false)
    defer {NSGraphicsContext.restoreGraphicsState()}
    let mint=NSColor(calibratedRed:0.50,green:0.94,blue:0.79,alpha:1)
    func text(_ title:String,_ x:Int,_ y:Int,_ size:CGFloat,_ color:NSColor) {
        (title as NSString).draw(at:NSPoint(x:x,y:y),withAttributes:[.font:NSFont.systemFont(ofSize:size,weight:.semibold),.foregroundColor:color])
    }
    text("Rewind    /    Aurora",90,801,18,mint)
    text(String(format:"%02d   /   10",1+tick/30),1097,801,18,mint)
    text(caption,89,751,34,.white)
    c.setFillColor(mint.cgColor)
    c.fill(CGRect(x:0,y:0,width:1280*CGFloat(tick+1)/300,height:5))
    let factor=min(1100/CGFloat(shot.width),710/CGFloat(shot.height))
    let w=CGFloat(shot.width)*factor,h=CGFloat(shot.height)*factor
    let area=CGRect(x:640-w/2,y:382-h/2,width:w,height:h)
    c.addPath(CGPath(roundedRect:area,cornerWidth:14,cornerHeight:14,transform:nil))
    c.clip()
    c.interpolationQuality = .high
    c.draw(shot,in:area)
    return pixel
}
for (index,item) in shots.enumerated(){
    let shot=CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(input.appendingPathComponent(item.0+".png") as CFURL,nil)!,0,nil)!
    for tick in index*30..<(index+1)*30 {
        while !track.isReadyForMoreMediaData {
            precondition(writer.status == .writing)
            Thread.sleep(forTimeInterval:0.01)
        }
        autoreleasepool {
            precondition(buffer.append(frame(shot,item.1,tick),withPresentationTime:CMTime(value:Int64(tick),timescale:10)))
        }
    }
}
track.markAsFinished()
writer.endSession(atSourceTime:CMTime(value:30,timescale:1))
let finished=DispatchSemaphore(value:0)
writer.finishWriting {finished.signal()}
finished.wait()
precondition(writer.status == .completed)
let asset=AVURLAsset(url:tmp)
let gen=AVAssetImageGenerator(asset:asset)
gen.maximumSize=CGSize(width:760,height:520)
precondition(abs(asset.duration.seconds-30)<0.05)
for time in [1,13,29] {
    let image=try gen.copyCGImage(at:CMTime(value:Int64(time),timescale:1),actualTime:nil)
    try NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!.write(to:input.appendingPathComponent("Video\(time).png"))
}
try Data(contentsOf:tmp).write(to:output,options:.atomic)
try FileManager.default.removeItem(at:tmp)
print("Verified 30 seconds · 1280 × 864 · 3 decoded frames")
