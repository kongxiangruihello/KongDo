import Foundation
extension Exchange {
    static func excel(_ data:Archive)throws->Data{
        try workbook(table(data))
    }
    static func workbook(_ rows:[[String]])throws->Data {
        let fm=FileManager.default
        let dir=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? fm.removeItem(at:dir)}
        func save(_ name:String,_ text:String)throws {
            let url=dir.appendingPathComponent(name)
            try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try text.write(to:url,atomically:true,encoding:.utf8)
        }
        let ns="http://schemas.openxmlformats.org/"
        let rel=ns+"officeDocument/2006/relationships"
        let sheet=ns+"spreadsheetml/2006/main"
        let pkg=ns+"package/2006/relationships"
        try save("[Content_Types].xml","""
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/></Types>
        """)
        try save("_rels/.rels","""
        <Relationships xmlns="\(pkg)"><Relationship Id="rId1" Type="\(rel)/officeDocument" Target="xl/workbook.xml"/></Relationships>
        """)
        try save("xl/workbook.xml","""
        <workbook xmlns="\(sheet)" xmlns:r="\(rel)"><sheets><sheet name="KongDo" sheetId="1" r:id="rId1"/></sheets></workbook>
        """)
        try save("xl/_rels/workbook.xml.rels","""
        <Relationships xmlns="\(pkg)"><Relationship Id="rId1" Type="\(rel)/worksheet" Target="worksheets/sheet1.xml"/></Relationships>
        """)
        var xml="""
        <worksheet xmlns="\(sheet)"><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" state="frozen"/></sheetView></sheetViews><cols><col min="1" max="9" width="24" customWidth="1"/></cols><sheetData>
        """
        for row in rows {
            xml+="<row>"
            for value in row {
                guard value.utf16.count<=32767 else{throw Failure("单个字段超过 Excel 限制，请缩短内容后重试。")}
                let text=value.unicodeScalars.filter{$0.value>=32 || [9,10,13].contains($0.value)}.map{String($0)}.joined().replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
                xml+="<c t=\"inlineStr\"><is><t xml:space=\"preserve\">"+text+"</t></is></c>"
            }
            xml+="</row>"
        }
        xml+="</sheetData><autoFilter ref=\"A1:I\(rows.count)\"/></worksheet>"
        try save("xl/worksheets/sheet1.xml",xml)
        let p=Process()
        p.executableURL=URL(fileURLWithPath:"/usr/bin/zip");p.currentDirectoryURL=dir
        p.arguments=["-qr","tasks.zip","[Content_Types].xml","_rels","xl"]
        try p.run();p.waitUntilExit()
        guard p.terminationStatus==0 else{throw Failure("生成 XLSX 失败")}
        return try Data(contentsOf:dir.appendingPathComponent("tasks.zip"))
    }
}
func exchangeChecks() throws {
    let csv="Date: 2026\nList Name,Title,Content,Priority,Status,Due Date\n教学,\"备课,周五\",\"第一行\n第二行\",5,0,2027-03-05\n"
    let batch=try Exchange.parseCSV(csv)
    let a=batch.merged(Archive())
    precondition(a.items.count==1 && a.groups.first?.name=="教学" && a.items[0].priority==1 && a.items[0].notes.contains("\n") && a.items[0].due != nil)
    precondition(batch.unique(a).rows.isEmpty)
    let round=try Exchange.parseCSV(Exchange.csv(a))
    precondition(round.rows.first?.task.title==a.items[0].title)
    let md=Exchange.parseMD("- [ ] 课程\n  - [x] 检查讲稿")
    precondition(md.rows[0].task.steps[0].done)
    var t=Todo(title:String(repeating:"经典,",count:35),steps:[StepItem(title:"检查")])
    t.schedule(Date(timeIntervalSince1970:1800000000),minutes:120)
    let back=Exchange.parseICS(Exchange.ics(Archive(items:[t])))
    precondition(back.rows.first?.task.title==t.title && back.rows.first?.task.due==t.due)
    precondition(Exchange.deepLink(URL(string:"kongdo://add?title=Test")!)?.task.title=="Test")
    precondition(Exchange.deepLink(URL(string:"kongdo://delete?title=Test")!)==nil)
    let x=try Exchange.excel(a)
    precondition(x.starts(with:[80,75,3,4]))
    if CommandLine.arguments.contains("--smoke-test"){try x.write(to:URL(fileURLWithPath:"exchange-test.xlsx"))}
    let many=Archive(items:(0..<10000).map{Todo(title:"Task \($0)")})
    precondition(many.badges(Date())["all"]==10000 && SearchEntry.find("Task 9999",in:many).count==1)
    precondition(Batch(rows:Exchange.rows(many)).unique(many).duplicates==10000)
    print("Exchange tests passed: CSV, Markdown, ICS, XLSX, URL validation and 10000-row deduplication")
}
