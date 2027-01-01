import SwiftUI

struct NoteType:Equatable {
    var family="系统字体"
    var size=16.0
    var spacing=6.0
    var gap=4.0
    var font:NSFont {
        NSFontManager.shared.font(withFamily:family,traits:[],weight:5,size:size) ?? NSFont.systemFont(ofSize:size)
    }
}
struct NoteTypePicker:View {
    @AppStorage("notes.family") var family="系统字体"
    @AppStorage("notes.size") var size=16.0
    @AppStorage("notes.line") var spacing=6.0
    @AppStorage("notes.gap") var gap=4.0
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            Text("正文排版").font(.headline)
            Picker("字体",selection:$family){
                Text("系统字体").tag("系统字体")
                ForEach(NSFontManager.shared.availableFontFamilies.sorted(),id:\.self){face in Text(face).tag(face)}
            }
            Stepper("字号　\(Int(size)) 磅",value:$size,in:12...32)
            Stepper("行距　增加 \(Int(spacing)) 磅",value:$spacing,in:0...20)
            Stepper("段距　\(Int(gap)) 磅",value:$gap,in:0...28)
            Button("恢复默认"){family="系统字体";size=16;spacing=6;gap=4}
        }.padding(18).frame(width:280)
    }
}

@MainActor final class NotePlate:NSImageView {
    var handle:CGRect {CGRect(x:bounds.maxX-22,y:isFlipped ? bounds.maxY-22:0,width:22,height:22)}
    var maximum:CGFloat=1
    var change:((Double)->Void)?
    private var initial:CGFloat?
    private var original:CGFloat=0
    override func draw(_ dirtyRect:NSRect){
        super.draw(dirtyRect)
        NSColor.controlAccentColor.setFill()
        NSBezierPath(ovalIn:handle.insetBy(dx:4,dy:4)).fill()
        NSColor.white.setStroke()
        NSBezierPath(ovalIn:handle.insetBy(dx:4,dy:4)).stroke()
    }
    override func resetCursorRects(){
        super.resetCursorRects()
        addCursorRect(handle,cursor:.resizeLeftRight)
    }
    override func mouseDown(with event:NSEvent){
        guard handle.contains(convert(event.locationInWindow,from:nil)) else{return}
        initial=event.locationInWindow.x;original=frame.width
    }
    override func mouseDragged(with event:NSEvent){
        guard let initial else{return}
        let width=min(maximum,max(maximum*0.2,original+event.locationInWindow.x-initial))
        if let image {frame.size=Self.measure(image,width)}
        needsDisplay=true
    }
    override func mouseUp(with event:NSEvent){
        guard initial != nil else{return}
        initial=nil
        change?(min(100,max(20,(frame.width/maximum*100).rounded())))
    }
    static func measure(_ image:NSImage,_ width:CGFloat)->CGSize{
        CGSize(width:width,height:max(24,width*image.size.height/max(1,image.size.width)))
    }
}

extension LiveMarkdownEditor.Delegate {
    func place(_ view:NSTextView,_ storage:NSTextStorage,_ style:NSParagraphStyle)->[(NSView,Int)]{
        plates.forEach{$0.removeFromSuperview()};plates=[]
        tables.forEach{$0.removeFromSuperview()};tables=[]
        guard parent.live,view.bounds.width>60,(!parent.images.isEmpty || view.string.contains("|")) else{return []}
        var placements=[(NSView,Int)]()
        let maximum=max(1,view.bounds.width-view.textContainerInset.width*2-12)
        for block in MarkdownBlock.parse(view.string) where block.style=="image" || block.style=="table" {
            if block.style=="table",let change=parent.tableChange {
                let height=CGFloat(NoteGrid(block.content).rows.count)*40+58
                let grid=NoteTableView(block:block,replace:{change(block,$0)},inline:{Text(verbatim:$0)})
                let host=NSHostingView(rootView:grid.frame(width:maximum,height:height,alignment:.topLeading))
                host.frame=NSRect(x:0,y:0,width:maximum,height:height)
                let compact=NSMutableParagraphStyle()
                compact.maximumLineHeight=1;compact.minimumLineHeight=1
                let first=compact.mutableCopy() as! NSMutableParagraphStyle
                first.maximumLineHeight=height;first.minimumLineHeight=height
                storage.addAttributes([.paragraphStyle:compact,.foregroundColor:NSColor.clear,.font:NSFont.systemFont(ofSize:0.1)],range:NSRange(location:block.offset,length:block.content.utf16.count))
                storage.addAttribute(.paragraphStyle,value:first,range:(view.string as NSString).lineRange(for:NSRange(location:block.offset,length:0)))
                tables.append(host);placements.append((host,block.offset));continue
            }
            guard let key=MarkdownNote.imageKey(block.content),let data=parent.images[key],
                  let picture=NSImage(data:data) else{continue}
            let width=maximum*min(100,max(20,parent.widths?[key] ?? 100))/100
            let size=NotePlate.measure(picture,width)
            let paragraph=style.mutableCopy() as! NSMutableParagraphStyle
            paragraph.minimumLineHeight=size.height+10
            let range=(view.string as NSString).lineRange(for:NSRange(location:block.offset,length:0))
            storage.addAttributes([.paragraphStyle:paragraph,.foregroundColor:NSColor.clear,.font:NSFont.systemFont(ofSize:0.1)],range:range)
            let plate=NotePlate(frame:NSRect(origin:.zero,size:size))
            plate.image=picture
            plate.imageScaling = .scaleProportionallyUpOrDown
            plate.maximum=maximum
            plate.toolTip="拖动右下角圆点调整图片宽度"
            plate.change={[weak self] percent in
                guard let self else{return}
                var values=parent.widths ?? [:]
                values[key]=percent
                parent.widths=values
                line=nil
                if let editor=parent.cursor.view {paint(editor)}
            }
            placements.append((plate,block.offset))
            plates.append(plate)
        }
        return placements
    }
    func show(_ placements:[(NSView,Int)],in view:NSTextView){
        guard !placements.isEmpty,let layout=view.layoutManager,let container=view.textContainer else{return}
        layout.ensureLayout(for:container)
        for (plate,offset) in placements {
            let glyph=layout.glyphIndexForCharacter(at:offset)
            guard glyph<layout.numberOfGlyphs else{continue}
            let rect=layout.lineFragmentRect(forGlyphAt:glyph,effectiveRange:nil)
            plate.setFrameOrigin(NSPoint(x:view.textContainerOrigin.x+5,y:rect.minY+view.textContainerOrigin.y+4))
            view.addSubview(plate)
        }
    }
}
