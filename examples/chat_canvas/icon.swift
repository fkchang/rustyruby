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
        NSGradient(starting:color(0x24615e),ending:color(0x071d28))!.draw(in:tile,angle:-75)
        facet(0xbc103d,(44,145),(81,190),(175,190),(212,145),(128,55))
        facet(0xff886d,(44,145),(81,190),(99,145))
        facet(0xff465c,(81,190),(128,190),(99,145))
        facet(0xffb197,(128,190),(99,145),(157,145))
        facet(0xff6c66,(128,190),(175,190),(157,145))
        facet(0xf32d53,(175,190),(212,145),(157,145))
        facet(0xe01745,(44,145),(99,145),(128,55))
        facet(0x990533,(157,145),(212,145),(128,55))
        facet(0xff3659,(99,145),(157,145),(128,55))
        let mark=NSBezierPath()
        mark.move(to:NSPoint(x:74,y:157))
        mark.line(to:NSPoint(x:99,y:137))
        mark.line(to:NSPoint(x:74,y:117))
        mark.move(to:NSPoint(x:116,y:117))
        mark.line(to:NSPoint(x:155,y:117))
        mark.lineWidth=12;mark.lineCapStyle = .round;mark.lineJoinStyle = .round
        NSColor.white.setStroke();mark.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:target.appendingPathComponent(name))
    }
}
