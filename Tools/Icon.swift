import AppKit

// The 256 pt vector master is the same geometry as G-02-0-0.
func make(_ commands: [CGFloat], _ lengths: [Int]) -> CGPath {
    let p = CGMutablePath()
    var j = 0
    func point() -> CGPoint { defer {j += 2}; return CGPoint(x:commands[j], y:commands[j+1]) }
    for n in lengths {
        switch n {
        case 0: p.move(to:point())
        case 1: p.addLine(to:point())
        case 2: let a=point();p.addQuadCurve(to:point(), control:a)
        default: let a=point(), b=point();p.addCurve(to:point(), control1:a, control2:b)
        }
    }
    precondition(j == commands.count)
    p.closeSubpath()
    return p
}
let tile = make([128,20,99,20,73,20,61,20,49,26,33,33,26,49,20,61,20,73,20,99,20,157,20,183,20,195,26,207,33,223,49,230,61,236,73,236,99,236,157,236,183,236,195,236,207,230,223,223,230,207,236,195,236,183,236,157,236,99,236,73,236,61,230,49,223,33,207,26,195,20,183,20,157,20],
  [0,1,3,2,3,1,3,2,3,1,3,2,3,1,3,2,3])
let arrow = make([53,141,53,107,53,76,84,76,128,76,128,54,128,49,132,52,177,89,182,93,177,97,132,134,128,137,128,132,128,110,97,110,87,110,87,120,87,141,87,144,84,144,56,144,53,144,53,141],
 [0,1,2,1,1,2,1,2,1,2,1,1,2,1,2,1,2])
func color(_ rgb:Int)->CGColor {
    CGColor(srgbRed:CGFloat(rgb >> 16)/255,green:CGFloat(rgb >> 8 & 255)/255,blue:CGFloat(rgb & 255)/255,alpha:1)
}
func render(_ pixels:Int, _ night:Bool, _ file:URL) throws {
    let k=pixels < 128 ? 4:1, n=pixels*k
    let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let ctx=NSGraphicsContext(bitmapImageRep:rep)!.cgContext
    let scale=CGFloat(n)/256
    ctx.translateBy(x:0,y:CGFloat(n));ctx.scaleBy(x:scale,y:-scale)
    ctx.setFillColor(color(night ? 0x171717:0xffffff))
    ctx.setStrokeColor(color(night ? 0x414141:0xdedede))
    ctx.setLineWidth(2);ctx.addPath(tile);ctx.drawPath(using:.fillStroke)
    ctx.translateBy(x:128,y:128);ctx.rotate(by:-27 * .pi/180)
    for c in [night ? 0xf5f6f5:0x202421,night ? 0x88b1ff:0x3269d1] {
        ctx.saveGState()
        ctx.translateBy(x:-133,y:-130);ctx.addPath(arrow);ctx.setFillColor(color(c));ctx.fillPath()
        ctx.restoreGState();ctx.rotate(by:.pi)
    }
    if k==1 {try rep.representation(using:.png,properties:[:])!.write(to:file);return}
    let small=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let gc=NSGraphicsContext(bitmapImageRep:small)!.cgContext
    gc.interpolationQuality = .high
    gc.draw(rep.cgImage!,in:CGRect(x:0,y:0,width:pixels,height:pixels))
    try small.representation(using:.png,properties:[:])!.write(to:file)
}
let folder=URL(fileURLWithPath:"build/AppIcon.iconset")
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
for pt in [16,32,128,256,512] {
    for ratio in [1,2] {
        let name="icon_\(pt)x\(pt)"+(ratio==2 ? "@2x":"")+".png"
        try render(pt*ratio,false,folder.appendingPathComponent(name))
    }
}
for night in [false,true] {
    try render(1024,night,URL(fileURLWithPath:"Resources/"+(night ? "ReturnDark":"ReturnLight")+".png"))
}
