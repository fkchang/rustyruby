// Generate the Mac icon set from a 256-point drawing.
import AppKit
let target = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
func color(_ rgb: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16)/255, green: CGFloat((rgb >> 8) & 255)/255,
            blue: CGFloat(rgb & 255)/255, alpha: 1)
}
func facet(_ rgb: Int, _ points: (Int,Int)...) {
    let p = NSBezierPath()
    p.move(to: NSPoint(x: points[0].0,y: points[0].1))
    for (x,y) in points.dropFirst() { p.line(to: NSPoint(x:x,y:y)) }
    p.close()
    color(rgb).setFill()
    p.fill()
}
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let px = size*scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:px,pixelsHigh:px,bitsPerSample:8,
            samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep:bitmap)!
        NSGraphicsContext.current = ctx
        ctx.cgContext.scaleBy(x:CGFloat(px)/256,y:CGFloat(px)/256)
        let tile = NSBezierPath(roundedRect:NSRect(x:16,y:16,width:224,height:224),xRadius:50,yRadius:50)
        NSGradient(starting:color(0x29445a),ending:color(0x0b1725))!.draw(in:tile,angle:-75)
        let sky = ctx.cgContext
        for _ in 0..<2 {
            facet(0xffe7b3,(33,172),(106,154),(96,134),(48,147))
            facet(0xe6ac63,(48,141),(105,126),(103,108),(60,121))
            facet(0xd8834e,(64,113),(105,100),(115,81),(79,95))
            sky.translateBy(x:256,y:0)
            sky.scaleBy(x:-1,y:1)
        }
        facet(0x101d2c,(65,138),(91,177),(165,177),(191,138),(128,63))
        facet(0xffdb8e,(71,138),(94,172),(162,172),(185,138),(128,70))
        facet(0xf22243,(77,138),(97,167),(159,167),(179,138),(128,78))
        facet(0xff8071,(77,138),(97,167),(104,138))
        facet(0xffc0a0,(104,138),(128,167),(152,138))
        facet(0xb11337,(152,138),(159,167),(179,138))
        facet(0xba1039,(77,138),(104,138),(128,78))
        facet(0x890e31,(152,138),(179,138),(128,78))
        facet(0xff574b,(104,138),(132,138),(128,78))
        facet(0xfff4db,(94,152),(102,157),(106,170),(110,157),(120,152),(110,148),(106,134),(102,148))
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:target.appendingPathComponent(name))
    }
}
