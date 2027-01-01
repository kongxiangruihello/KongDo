import AppKit
import CoreText

struct NotePrint {
    let note:MarkdownNote
    var blocks:[MarkdownBlock]{MarkdownBlock.parse(note.source)}
    struct Span {
        let text:String
        let bold:Bool
        let italic:Bool
        let strike:Bool
        let code:Bool
    }
    func spans(_ value:String,_ bold:Bool=false,_ code:Bool=false)->[Span]{
        let plain=NoteWriting.plain(value)
        let options=AttributedString.MarkdownParsingOptions(interpretedSyntax:.inlineOnlyPreservingWhitespace)
        guard !code,let rich=try? AttributedString(markdown:plain,options:options) else{
            return [Span(text:value,bold:bold,italic:false,strike:false,code:code)]
        }
        return rich.runs.map{run in
            let intent=run.inlinePresentationIntent
            return Span(text:String(rich[run.range].characters),bold:bold || intent?.contains(.stronglyEmphasized)==true,italic:intent?.contains(.emphasized)==true,strike:intent?.contains(.strikethrough)==true,code:intent?.contains(.code)==true)
        }
    }
    func line(_ b:MarkdownBlock)->(String,Int){
        if b.style.hasPrefix("#"){return (b.content,25-b.style.count*2)}
        switch b.style {
        case "rule":return ("────────────",12)
        case "quote":return ("│  "+b.content,12)
        case "code","body","gap","image":return (b.content,12)
        case "- [ ] ":return ("☐ "+b.content,12)
        case "- [x] ","- [X] ":return ("☑ "+b.content,12)
        default:return ("• "+b.content,12)
        }
    }
    func figure(_ block:MarkdownBlock)->(Data,CGImage,CGFloat,CGFloat)?{
        guard block.style=="image",let key=MarkdownNote.imageKey(block.content),let bytes=note.pictures?[key],
              let image=NSImage(data:bytes)?.cgImage(forProposedRect:nil,context:nil,hints:nil) else{return nil}
        let ratio=CGFloat(image.height)/CGFloat(image.width)
        let width=min(450*max(20,min(100,note.pictureWidths?[key] ?? 100))/100,680/Double(ratio))
        return (bytes,image,CGFloat(width),CGFloat(width)*ratio)
    }
    private func xml(_ value:String)->String{
        String(value.unicodeScalars.filter{$0.value==9 || ($0.value>=32 && $0.value != 65534 && $0.value != 65535)})
            .replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
    }
    func wordBody(_ dir:URL)throws->String {
        func paragraph(_ value:String,_ size:Int,_ code:Bool=false)->String{
            let runs=spans(value,size>12,code).map{run in
                var props=run.bold ? "<w:b/>":""
                if run.italic {props+="<w:i/>"}
                if run.strike {props+="<w:strike/>"}
                let face=run.code ? "Menlo":"Georgia"
                return """
                <w:r><w:rPr><w:rFonts w:ascii="\(face)" w:eastAsia="Songti SC"/>\(props)<w:sz w:val="\(size*2)"/></w:rPr><w:t xml:space="preserve">\(xml(run.text))</w:t></w:r>
                """
            }.joined()
            return "<w:p>"+runs+"</w:p>"
        }
        var body=paragraph(note.name,22),rels=""
        let fm=FileManager.default
        for path in ["word/media","word/_rels"] {try fm.createDirectory(at:dir.appendingPathComponent(path),withIntermediateDirectories:true)}
        for b in blocks {
            if let (data,_,width,height)=figure(b){
                let id=b.id+1,x=Int(width*12700),y=Int(height*12700)
                try data.write(to:dir.appendingPathComponent("word/media/img\(id).png"))
                rels+="""
                <Relationship Id="img\(id)" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" Target="media/img\(id).png"/>
                """
                body+="""
                <w:p><w:r><w:drawing xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
                <wp:inline><wp:extent cx="\(x)" cy="\(y)"/><wp:docPr id="\(id)" name="Image \(id)"/><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture"><pic:pic><pic:nvPicPr><pic:cNvPr id="\(id)" name="img\(id).png"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed="img\(id)"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="\(x)" cy="\(y)"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline>
                </w:drawing></w:r></w:p>
                """
            }else if b.style=="table" {
                let grid=NoteGrid(b.content)
                let width=9000/grid.divider.count
                let borders=["top","bottom","left","right","insideH","insideV"].map{"<w:\($0) w:val=\"single\" w:sz=\"4\" w:color=\"B4C6C2\"/>"}.joined()
                body+="<w:tbl><w:tblPr><w:tblBorders>"+borders+"</w:tblBorders></w:tblPr><w:tblGrid>"
                body+=String(repeating:"<w:gridCol w:w=\"\(width)\"/>",count:grid.divider.count)+"</w:tblGrid>"
                for (i,row) in grid.rows.enumerated(){
                    body+="<w:tr>"+row.map{"<w:tc>"+paragraph($0,i==0 ? 13:11)+"</w:tc>"}.joined()+"</w:tr>"
                }
                body+="</w:tbl><w:p/>"
            }else{
                let (value,size)=line(b)
                for part in value.components(separatedBy:"\n"){body+=paragraph(part,size,b.style=="code")}
            }
        }
        let relationships="<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"+rels+"</Relationships>"
        try relationships.write(to:dir.appendingPathComponent("word/_rels/document.xml.rels"),atomically:true,encoding:.utf8)
        return body
    }
    func pdf()throws->Data {
        let output=NSMutableData()
        var page=CGRect(x:0,y:0,width:595,height:842)
        guard let sink=CGDataConsumer(data:output as CFMutableData),let ctx=CGContext(consumer:sink,mediaBox:&page,nil) else{throw Failure("PDF 创建失败")}
        var y:CGFloat=790
        func start(){ctx.beginPDFPage(nil);ctx.textMatrix = .identity;y=790}
        func space(_ height:CGFloat){if y-height<52 {ctx.endPDFPage();start()}}
        func lines(_ value:String,_ size:Int,_ width:CGFloat,_ code:Bool)->[CTLine]{
            let text=NSMutableAttributedString(string:"")
            for run in spans(value,size>12,code) {
                let weight:NSFont.Weight=run.bold ? .bold:.regular
                let font=run.code ? NSFont.monospacedSystemFont(ofSize:CGFloat(size),weight:weight):NSFont.systemFont(ofSize:CGFloat(size),weight:weight)
                let face=run.italic ? NSFontManager.shared.convert(font,toHaveTrait:.italicFontMask):font
                text.append(NSAttributedString(string:run.text,attributes:[.font:face,.foregroundColor:NSColor.black,.strikethroughStyle:run.strike ? 1:0]))
            }
            let setter=CTTypesetterCreateWithAttributedString(text)
            var result=[CTLine](),pos=0
            while pos<text.length {
                let n=CTTypesetterSuggestLineBreak(setter,pos,Double(max(1,width)))
                let count=n>0 ? n:(text.string as NSString).rangeOfComposedCharacterSequence(at:pos).length
                result.append(CTTypesetterCreateLine(setter,CFRange(location:pos,length:count)));pos+=count
            }
            return result
        }
        func draw(_ cells:[String],_ size:Int,_ table:Bool=false,_ code:Bool=false){
            let w=487/CGFloat(max(1,cells.count)),step=CGFloat(size+8)
            let columns=cells.map{lines($0,size,w-8,code)}
            let count=max(1,columns.map(\.count).max() ?? 1)
            if table && CGFloat(count)*step<730 {space(CGFloat(count)*step)}
            for i in 0..<count {
                space(step)
                for (j,col) in columns.enumerated(){
                    let x=54+CGFloat(j)*w
                    if table {
                        ctx.setStrokeColor(gray:0.7,alpha:1);ctx.setLineWidth(0.5)
                        ctx.stroke(CGRect(x:x,y:y-step,width:w,height:step))
                    }
                    if i<col.count {ctx.textPosition=CGPoint(x:x+4,y:y-step+5);CTLineDraw(col[i],ctx)}
                }
                y-=step
            }
            if !table {y-=4}
        }
        start();draw([note.name],22)
        for b in blocks {
            if let (_,image,w,h)=figure(b){space(h);y-=h;ctx.draw(image,in:CGRect(x:54,y:y,width:w,height:h));y-=8}
            else if b.style=="table" {
                for (i,row) in NoteGrid(b.content).rows.enumerated(){draw(row,i==0 ? 13:11,true)}
                y-=6
            }else{let (text,size)=line(b);draw([text],size,false,b.style=="code")}
        }
        ctx.endPDFPage();ctx.closePDF()
        return output as Data
    }
}
