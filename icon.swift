import AppKit
let image = NSImage(size:NSSize(width:1024,height:1024))
image.lockFocus()
func panel(_ x:Int,_ y:Int,_ w:Int,_ h:Int,_ r:Int,_ a:Int,_ b:Int) {
    func color(_ rgb:Int)->NSColor {
        NSColor(srgbRed:CGFloat(rgb>>16)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)
    }
    let shape = NSBezierPath(roundedRect:NSRect(x:CGFloat(x),y:CGFloat(y),width:CGFloat(w),height:CGFloat(h)),xRadius:CGFloat(r),yRadius:CGFloat(r))
    NSGraphicsContext.saveGraphicsState()
    let shadow=NSShadow()
    shadow.shadowBlurRadius=20
    shadow.shadowOffset=NSSize(width:0,height:-12)
    shadow.shadowColor=NSColor.black.withAlphaComponent(0.26)
    shadow.set()
    color(b).setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting:color(a),ending:color(b))!.draw(in:shape,angle:-65)
}
panel(100,100,824,824,186,0x42edcf,0x005469)
panel(249,219,526,580,88,0xffffff,0xc9eff0)
panel(331,642,337,39,19,0x83cecf,0x5297ac)
panel(331,551,196,39,19,0x83cecf,0x5297ac)
let tick=NSBezierPath()
tick.move(to:NSPoint(x:383,y:415))
tick.line(to:NSPoint(x:516,y:292))
tick.line(to:NSPoint(x:796,y:572))
tick.lineWidth=91
tick.lineCapStyle = .round
tick.lineJoinStyle = .round
NSColor(srgbRed:0.01,green:0.43,blue:0.46,alpha:1).setStroke()
tick.stroke()
tick.transform(using:AffineTransform(translationByX:0,byY:15))
NSColor(srgbRed:0,green:0.76,blue:0.62,alpha:1).setStroke()
tick.stroke()
image.unlockFocus()
try NSBitmapImageRep(data:image.tiffRepresentation!)!.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"icon.png"))
