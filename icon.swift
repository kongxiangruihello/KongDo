import AppKit
let source=NSImage(contentsOfFile:"KongDo.webp")!
let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1024,pixelsHigh:1024,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
let context=NSGraphicsContext(bitmapImageRep:bitmap)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current=context
context.imageInterpolation = .high
let cg=context.cgContext
let shape=CGMutablePath()
shape.move(to:CGPoint(x:330,y:100))
shape.addLine(to:CGPoint(x:694,y:100))
shape.addCurve(to:CGPoint(x:924,y:330),control1:CGPoint(x:849,y:100),control2:CGPoint(x:924,y:175))
shape.addLine(to:CGPoint(x:924,y:694))
shape.addCurve(to:CGPoint(x:694,y:924),control1:CGPoint(x:924,y:849),control2:CGPoint(x:849,y:924))
shape.addLine(to:CGPoint(x:330,y:924))
shape.addCurve(to:CGPoint(x:100,y:694),control1:CGPoint(x:175,y:924),control2:CGPoint(x:100,y:849))
shape.addLine(to:CGPoint(x:100,y:330))
shape.addCurve(to:CGPoint(x:330,y:100),control1:CGPoint(x:100,y:175),control2:CGPoint(x:175,y:100))
shape.closeSubpath()
cg.saveGState()
cg.setShadow(offset:CGSize(width:0,height:-12),blur:21,color:NSColor.black.withAlphaComponent(0.26).cgColor)
cg.addPath(shape)
cg.setFillColor(NSColor.systemTeal.cgColor)
cg.fillPath()
cg.restoreGState()
cg.addPath(shape)
cg.clip()
source.draw(in:NSRect(x:100,y:100,width:824,height:824),from:NSRect(x:168,y:168,width:688,height:688),operation:.copy,fraction:1)
context.flushGraphics()
NSGraphicsContext.restoreGraphicsState()
precondition(bitmap.colorAt(x:0,y:0)!.alphaComponent==0 && bitmap.colorAt(x:512,y:512)!.alphaComponent>0.99)
try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"icon.png"))
