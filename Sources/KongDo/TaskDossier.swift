import SwiftUI

struct TaskChange:Identifiable,Codable,Equatable {
    var id=UUID()
    var date:Date
    var summary:String
    var detail:String
}
struct MaterialRef:Identifiable,Codable,Equatable {
    var id=UUID()
    var name:String
    var address:String
    var managed=false
    static let formats:Set<String>=["pdf","doc","docx","ppt","pptx","xls","xlsx","pages","numbers","key","png","jpg","jpeg","heic","webp","gif","tiff","bmp","txt","rtf","md","csv","epub"]
    static func website(_ raw:String)->URL?{
        guard let url=URL(string:raw.trimmingCharacters(in:.whitespacesAndNewlines)),
              ["https","http"].contains(url.scheme?.lowercased() ?? ""),let host=url.host,!host.isEmpty,url.user==nil,url.password==nil else{return nil}
        return url
    }
    static func accepts(_ file:URL)->Bool{
        file.isFileURL && file.host.map{$0.isEmpty || $0=="localhost"} != false && formats.contains(file.pathExtension.lowercased())
    }
    func location(_ root:URL)->URL? {
        if managed {
            guard name==URL(fileURLWithPath:name).lastPathComponent,!name.contains("/"),Self.formats.contains((name as NSString).pathExtension.lowercased()) else{return nil}
            return root.appending(path:"Attachments").appending(path:id.uuidString).appending(path:name)
        }
        guard let url=URL(string:address),Self.accepts(url) else{return Self.website(address)}
        return url
    }
    static func make(_ file:URL,copy:Bool,root:URL)throws->Self {
        let src=file.resolvingSymlinksInPath()
        guard accepts(src),(try? src.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile)==true else{throw Failure("请选取 PDF、办公文档、图片或文本文件。")}
        let ref=Self(name:src.lastPathComponent,address:copy ? "":src.absoluteString,managed:copy)
        if copy {
            guard let dest=ref.location(root) else{throw Failure("文件名无效")}
            let dir=dest.deletingLastPathComponent()
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            try FileManager.default.copyItem(at:src,to:dest)
        }
        return ref
    }
}

extension StepItem {
    var level:Int {max(0,min(4,depth ?? 0))}
    var fresh:StepItem {StepItem(title:title,depth:depth)}
}
extension Todo {
    var formattedPreview:AttributedString {
        if let data=richNote,let styled=NSAttributedString(rtf:data,documentAttributes:nil),styled.string==notes {
            let text=NSMutableAttributedString(attributedString:styled)
            let range=NSRange(location:0,length:text.length)
            text.removeAttribute(.foregroundColor,range:range)
            text.removeAttribute(.link,range:range)
            if let value=try? AttributedString(text,including:\.appKit){return value}
        }
        return AttributedString(String(notes.prefix(600)))
    }
    var materials:[MaterialRef]{resources ?? []}
    var connections:[UUID]{related ?? []}
    var edits:[TaskChange]{changes ?? []}
    var validDossier:Bool {
        guard Set(materials.map(\.id)).count==materials.count,Set(connections).count==connections.count,
              !connections.contains(id),Set(edits.map(\.id)).count==edits.count else{return false}
        var previous = -1
        for step in steps {
            let n=step.depth ?? 0
            guard n>=0,n<=4,n<=previous+1 else{return false}
            previous=n
        }
        return true
    }
    func branch(_ i:Int)->Range<Int>{
        var end=i+1
        while end<steps.count && steps[end].level>steps[i].level {end+=1}
        return i..<end
    }
    mutating func insertChild(_ key:UUID,title:String){
        guard let i=steps.firstIndex(where:{$0.id==key}),steps[i].level<4 else{return}
        let end=branch(i).upperBound
        steps.insert(StepItem(title:title,depth:steps[i].level+1),at:end)
        refreshParents()
    }
    mutating func refreshParents(){
        for i in steps.indices.reversed() where i+1<steps.count && steps[i+1].level>steps[i].level {
            steps[i].done=steps[branch(i).dropFirst()].allSatisfy{$0.done}
        }
    }
    mutating func checkStep(_ key:UUID,_ done:Bool){
        guard let i=steps.firstIndex(where:{$0.id==key}) else{return}
        for index in branch(i){steps[index].done=done}
        refreshParents()
    }
    mutating func removeStep(_ key:UUID){
        guard let i=steps.firstIndex(where:{$0.id==key}) else{return}
        for child in branch(i).dropFirst(){steps[child].depth=steps[child].level-1}
        steps.remove(at:i)
        refreshParents()
    }
    mutating func recordChange(from old:Todo?,at now:Date){
        var fields=[String](),description=""
        if let old {
            if old.notes != notes {richNote=richNote==old.richNote ? nil:richNote}
            if old.title != title {fields.append("标题");description=String(old.title.prefix(90))+" → "+String(title.prefix(90))}
            if old.notes != notes || old.richNote != richNote {fields.append("备注")}
            if old.steps != steps {fields.append("子任务")}
            if old.completed != completed {fields.append(completed==nil ? "重新打开":"完成任务")}
            if old.trashed != trashed {fields.append(trashed ? "移入回收站":"恢复任务")}
            if old.materials != materials {fields.append("资料");description="\(old.materials.count) → \(materials.count) 项"}
            if old.connections != connections {fields.append("相关任务")}
            if old.priority != priority {fields.append("优先级 P\(old.priority) → P\(priority)")}
            if old.list != list || old.phase != phase {fields.append("归属或阶段")}
            if old.labels != labels {fields.append("标签")}
            if old.due != due || old.timed != timed || old.duration != duration {
                fields.append("排期");description=(old.due?.formatted() ?? "无日期")+" → "+(due?.formatted() ?? "无日期")
            }
            if old.blocks != blocks || old.estimate != estimate {fields.append("时间块")}
            if old.occurrencesLeft != occurrencesLeft || old.followingDays != followingDays || old.lead != lead || old.later != later || old.cycle != cycle || old.extraRule != extraRule || old.remindAtStart != remindAtStart || old.interval != interval || old.until != until {fields.append("提醒或重复")}
            if fields.isEmpty {fields.append("其他属性")}
        } else if edits.isEmpty {fields.append("创建或导入")} else {return}
        let summary=fields.joined(separator:" · ")
        var log=old?.edits ?? []
        let entry=TaskChange(date:now,summary:summary,detail:description)
        if let last=log.first,["标题","备注","标签","子任务"].contains(summary),last.summary==summary,now.timeIntervalSince(last.date)<2 {
            log[0]=entry
            if summary=="标题" {log[0].detail=(last.detail.components(separatedBy:" → ").first ?? "")+" → "+String(title.prefix(90))}
        } else {log.insert(entry,at:0)}
        changes=Array(log.prefix(50))
    }
}

extension Archive {
    mutating func linkTasks(_ a:UUID,_ b:UUID,connect:Bool){
        guard a != b,let i=items.firstIndex(where:{$0.id==a}),let j=items.firstIndex(where:{$0.id==b}) else{return}
        for (index,id) in [(i,b),(j,a)]{
            var ids=items[index].connections.filter{$0 != id}
            if connect {ids.append(id)}
            items[index].related=ids.isEmpty ? nil:ids
        }
    }
    mutating func updateDossiers(_ old:Archive,now:Date=Date()){
        guard items != old.items else{return}
        let before=Dictionary(uniqueKeysWithValues:old.items.map{($0.id,$0)})
        let live=Set(items.map(\.id)+school.terms.flatMap{$0.suspended.map(\.id)})
        for i in items.indices {
            if let ids=items[i].related {items[i].related=ids.filter{live.contains($0)}}
            let previous=before[items[i].id]
            if items[i] != previous {items[i].recordChange(from:previous,at:now)}
        }
    }
}

@MainActor func dossierChecks()throws{
    var first=Todo(title:"备课",notes:"第一节\n礼乐",steps:[StepItem(title:"讲稿")])
    let root=first.steps[0].id
    first.insertChild(root,title:"史料")
    first.insertChild(first.steps[1].id,title:"原文")
    first.checkStep(root,true)
    precondition(first.steps.allSatisfy{$0.done} && first.steps[2].level==2)
    first.checkStep(first.steps[2].id,false)
    precondition(!first.steps[0].done && first.asTemplate().steps[2].level==2)
    first.removeStep(first.steps[1].id)
    precondition(first.steps.count==2 && first.steps[1].level==1)
    let second=Todo(title:"讲义")
    var data=Archive(items:[first,second])
    let previous=data
    data.linkTasks(first.id,second.id,connect:true)
    data.updateDossiers(previous)
    precondition(data.items[0].connections==[second.id] && data.items[1].connections==[first.id])
    precondition(data.items[0].edits.first?.summary=="相关任务")
    data.linkTasks(first.id,second.id,connect:false)
    precondition(data.items.allSatisfy{$0.connections.isEmpty})
    var t=first
    let now=Date()
    for i in 0..<60 {
        let old=t
        t.title="任务 \(i)"
        t.recordChange(from:old,at:now.addingTimeInterval(Double(i*3)))
    }
    precondition(t.edits.count==50)
    let last=t
    t.title="新标题"
    t.recordChange(from:last,at:now.addingTimeInterval(178))
    precondition(t.edits.count==50 && t.edits[1]==last.edits[1])
    let base=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString)
    try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
    defer{try? FileManager.default.removeItem(at:base)}
    let file=base.appending(path:"文献 摘要.txt")
    let bytes=Data("学术资料".utf8)
    try bytes.write(to:file)
    let ref=try MaterialRef.make(file,copy:false,root:base)
    let saved=try MaterialRef.make(file,copy:true,root:base)
    let copy=try Data(contentsOf:saved.location(base)!)
    precondition(copy==bytes && ref.location(base)?.lastPathComponent==file.lastPathComponent)
    precondition(MaterialRef.website("file:///tmp/a")==nil && MaterialRef.website("https://example.org") != nil)
    precondition(MaterialRef(name:"../a.pdf",address:"",managed:true).location(base)==nil)
    precondition(!MaterialRef.accepts(base.appending(path:"bad.app")))
    let styled=NSAttributedString(string:first.notes,attributes:[.font:NSFont.boldSystemFont(ofSize:17),.underlineStyle:NSUnderlineStyle.single.rawValue])
    let range=NSRange(location:0,length:styled.length)
    let rich=try styled.data(from:range,documentAttributes:[.documentType:NSAttributedString.DocumentType.rtf])
    guard let restored=NSAttributedString(rtf:rich,documentAttributes:nil) else{throw Failure("RTF 读取失败")}
    precondition(restored.string==first.notes && restored.attribute(.underlineStyle,at:0,effectiveRange:nil) != nil)
    data.items[0].richNote=rich
    data.items[0].resources=[ref,saved]
    precondition(SearchEntry.find("文献 摘要",in:data).count==1)
    let indexed=SearchEntry.find("文献 摘要",in:data)
    precondition(indexed.first?.matches(1)==true && indexed.first?.matches(2)==true)
    let decoded=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(data)).validated()
    precondition(decoded==data)
    print("Dossier checks passed: RTF Chinese text and underline, nested tasks, template, paired links, 50-entry history, file reference and copy, URL checks, search and JSON")
}
