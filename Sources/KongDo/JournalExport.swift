import SwiftUI
import UniformTypeIdentifiers
import CoreText

struct JournalExport:View {
    @ObservedObject var store:Store
    let name:String,text:String
    var markdown:MarkdownNote?=nil
    var body:some View {
        Menu("导出"){
            Button("Word 文档"){save("docx")}
            Button("PDF 文档"){save("pdf")}
            Button("Markdown"){save("md")}
        }.fixedSize()
    }
    private func save(_ ext:String){
        let panel=NSSavePanel()
        if let type=UTType(filenameExtension:ext){panel.allowedContentTypes=[type]}
        panel.nameFieldStringValue="KongDo-"+name+"."+ext
        guard panel.runModal() == .OK,let url=panel.url else{return}
        do {
            let data:Data
            if let markdown,ext != "md" {
                let printout=NotePrint(note:markdown)
                data=try ext=="pdf" ? printout.pdf():JournalFile.word([],printout)
            } else {data=try JournalFile.make(markdown?.portable ?? text,ext)}
            try data.write(to:url,options:.atomic)
        }
        catch {store.message=error.localizedDescription}
    }
}

enum JournalFile {
    static func make(_ text:String,_ ext:String)throws->Data {
        if ext=="md" {return Data(text.utf8)}
        let rows=text.components(separatedBy:"\n").map{line -> (String,Int) in
            for i in 1...3 where line.hasPrefix(String(repeating:"#",count:i)+" "){
                return (String(line.dropFirst(i+1)),22-i*3)
            }
            return (line,12)
        }
        return try ext=="pdf" ? pdf(rows):word(rows)
    }
    static func pdf(_ rows:[(String,Int)])throws->Data {
        let content=NSMutableAttributedString(string:"")
        let style=NSMutableParagraphStyle()
        style.lineSpacing=4;style.paragraphSpacing=3
        for (line,size) in rows {
            let font=NSFont.systemFont(ofSize:CGFloat(size),weight:size>12 ? .semibold:.regular)
            let ink=size>12 ? NSColor(srgbRed:0.06,green:0.32,blue:0.31,alpha:1):NSColor.black
            content.append(NSAttributedString(string:line+"\n",attributes:[.font:font,.foregroundColor:ink,.paragraphStyle:style]))
        }
        var page=CGRect(x:0,y:0,width:595,height:842)
        let bytes=NSMutableData()
        guard let sink=CGDataConsumer(data:bytes as CFMutableData),let ctx=CGContext(consumer:sink,mediaBox:&page,nil) else{throw Failure("无法创建 PDF")}
        let setter=CTFramesetterCreateWithAttributedString(content)
        let path=CGPath(rect:page.insetBy(dx:54,dy:52),transform:nil)
        var offset=0
        while offset<content.length {
            let frame=CTFramesetterCreateFrame(setter,CFRange(location:offset,length:0),path,nil)
            let count=CTFrameGetVisibleStringRange(frame).length
            guard count>0 else{ctx.closePDF();throw Failure("PDF 分页失败")}
            ctx.beginPDFPage(nil);ctx.textMatrix = .identity
            CTFrameDraw(frame,ctx);ctx.endPDFPage()
            offset+=count
        }
        ctx.closePDF()
        return bytes as Data
    }
    static func word(_ rows:[(String,Int)],_ printout:NotePrint?=nil)throws->Data {
        let fm=FileManager.default
        let dir=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? fm.removeItem(at:dir)}
        for name in ["_rels","word"] {try fm.createDirectory(at:dir.appendingPathComponent(name),withIntermediateDirectories:true)}
        func write(_ path:String,_ xml:String)throws {
            try xml.write(to:dir.appendingPathComponent(path),atomically:true,encoding:.utf8)
        }
        try write("[Content_Types].xml","""
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="png" ContentType="image/png"/><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>
        """)
        try write("_rels/.rels","""
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>
        """)
        var paragraphs=rows.map{line,size -> String in
            let safe=String(line.unicodeScalars.filter{$0.value==9 || ($0.value>=32 && $0.value != 65534 && $0.value != 65535)})
            let xml=safe.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
            let emphasis=size>12 ? "<w:b/><w:color w:val=\"10534F\"/>":""
            return """
            <w:p><w:pPr><w:spacing w:after="80" w:line="340" w:lineRule="auto"/></w:pPr><w:r><w:rPr><w:rFonts w:ascii="Georgia" w:eastAsia="Songti SC"/>\(emphasis)<w:sz w:val="\(size*2)"/></w:rPr><w:t xml:space="preserve">\(xml)</w:t></w:r></w:p>
            """
        }.joined()
        if let printout {paragraphs=try printout.wordBody(dir)}
        try write("word/document.xml","""
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>\(paragraphs)<w:sectPr><w:pgSz w:w="11906" w:h="16838"/></w:sectPr></w:body></w:document>
        """)
        let p=Process()
        p.currentDirectoryURL=dir;p.executableURL=URL(fileURLWithPath:"/usr/bin/zip")
        p.arguments=["-qr","journal.zip","[Content_Types].xml","_rels","word"]
        try p.run();p.waitUntilExit()
        guard p.terminationStatus==0 else{throw Failure("无法生成 Word 文档")}
        return try Data(contentsOf:dir.appendingPathComponent("journal.zip"))
    }
}

@MainActor func journalChecks()throws {
    let day=Recess.date(20261231)!,tomorrow=Civil.plus(day,1)
    var a=Archive(items:[Todo(title:"已完成",completed:day),Todo(title:"已删除",completed:day,trashed:true),Todo(title:"跨年",completed:tomorrow)])
    let old=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(a)).validated()
    precondition(old.logs.isEmpty)
    var entry=DayLog()
    entry.priorities[1]="读书";entry.done[1]=true;entry.research="查证 <版本> & 史料";entry.reflection="私人文字"
    a.setLog(entry,20261231)
    a.setLog(DayLog(morning:"新年开篇"),20270101)
    a.school.books=[Manuscript(name:"书稿",log:[20261231:100,20270101:200])]
    let restored=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(a)).validated()
    precondition(restored==a && SearchEntry.find("日志 查证",in:a).first?.id==entry.id)
    let leaf=JournalDay(a,day)
    precondition(leaf.words==100 && leaf.completed.count==1 && leaf.text(true).contains("私人文字") && !leaf.text(false).contains("私人文字"))
    for period in ReviewPeriod.allCases {
        let r=WorkReport(a,period,day,cutoff:Civil.plus(day,3))
        let result=a.journalSummary(r,false)
        precondition(result.contains("新年开篇")==(period == .week) && result.contains("☑") && !result.contains("私人文字"))
    }
    var history=EditHistory()
    var b=a;b.journals?[20261231]?.review="完成"
    history.record(a,b);history.record(b,a)
    precondition(history.back.count==1)
    b.journals?[20261231]?.done=[]
    precondition(!b.validJournals)
    let sample=leaf.text(false)
    let md=try JournalFile.make(sample,"md")
    precondition(String(decoding:md,as:UTF8.self)==sample)
    try JournalFile.make(sample,"docx").write(to:URL(fileURLWithPath:"journal-test.docx"))
    let bytes=try JournalFile.make(String(repeating:sample+"\n",count:24),"pdf")
    guard let source=CGDataProvider(data:bytes as CFData),let file=CGPDFDocument(source),file.numberOfPages>1 else{throw Failure("日志分页验证失败")}
    print("Journal checks passed: archive, calendar, private notes, weekly/monthly/yearly reports, history, search, Markdown, Word and multi-page PDF")
}
