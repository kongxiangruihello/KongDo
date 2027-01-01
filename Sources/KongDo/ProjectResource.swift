import SwiftUI

enum ResourceKind:String,Codable,CaseIterable {
    case file="文件",note="笔记",web="网页",citation="参考文献"
    var symbol:String {
        switch self {
        case .file:return "doc.fill"
        case .note:return "note.text"
        case .web:return "globe"
        case .citation:return "books.vertical.fill"
        }
    }
}
struct ProjectResource:Identifiable,Codable,Equatable {
    var id=UUID()
    var project:UUID
    var kind:ResourceKind
    var title=""
    var category=""
    var author=""
    var source=""
    var year=""
    var locator=""
    var address=""
    var file:MaterialRef?
    var text=""
    var rtf:Data?
    var phase:UUID?
    var task:UUID?
    var pinned=false
    var updated=Date()
    var citation:String {
        [author,title,source,year,locator,address].filter{!$0.isEmpty}.joined(separator:"，")
    }
    var searchText:String {
        [kind.rawValue,category,citation,text,file?.name ?? ""].joined(separator:" ")
    }
    func matches(_ query:String)->Bool {
        let content=searchText
        return query.split(whereSeparator:{$0.isWhitespace}).allSatisfy{content.localizedStandardContains(String($0))}
    }
    func currentPhase(_ tasks:[Todo])->UUID? {
        if let task,let t=tasks.first(where:{$0.id==task}){return t.phase}
        return phase
    }
    var valid:Bool {
        guard !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return false}
        if kind == .file {return file != nil}
        return (address.isEmpty && kind != .web) || MaterialRef.website(address) != nil
    }
    func resolvedFile(_ root:URL)->URL? {
        guard let url=file?.location(root),url.isFileURL else{return nil}
        let real=url.resolvingSymlinksInPath()
        guard MaterialRef.accepts(real),(try? real.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile)==true else{return nil}
        return real
    }
}
extension Archive {
    var libraryRows:[ProjectResource]{projectResources ?? []}
    var validResources:Bool {
        Set(libraryRows.map(\.id)).count==libraryRows.count && libraryRows.allSatisfy{$0.valid}
    }
    func resourcesFor(_ id:UUID)->[ProjectResource] {libraryRows.filter{$0.project==id}}
    mutating func putResource(_ value:ProjectResource){
        var rows=libraryRows
        if let i=rows.firstIndex(where:{$0.id==value.id}){rows[i]=value}
        else {rows.append(value)}
        projectResources=rows
    }
    mutating func addProjectFiles(_ refs:[MaterialRef],project:UUID,phase:UUID?)->Int {
        var rows=libraryRows
        var addresses=Set(resourcesFor(project).compactMap{$0.file?.address})
        let original=rows.count
        for ref in refs where ref.managed || addresses.insert(ref.address).inserted {
            rows.append(ProjectResource(project:project,kind:.file,title:ref.name,file:ref,phase:phase))
        }
        if rows.count>original {projectResources=rows}
        return rows.count-original
    }
}

@MainActor func resourceChecks() throws {
    let root=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString)
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    defer {try? FileManager.default.removeItem(at:root)}
    let g=LongGoal(name:"课题")
    let task=Todo(title:"考证",phase:g.phases[0].id)
    var a=Archive(items:[task],goals:[g])
    let legacy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(a)).validated()
    precondition(legacy.libraryRows.isEmpty)
    let file=root.appending(path:"资料.txt")
    try Data("史料".utf8).write(to:file)
    let ref=try MaterialRef.make(file,copy:false,root:root)
    let local=try MaterialRef.make(file,copy:true,root:root)
    let n=a.addProjectFiles([ref,ref,local],project:g.id,phase:nil)
    precondition(n==2 && a.libraryRows[0].resolvedFile(root) != nil)
    try FileManager.default.removeItem(at:file)
    precondition(a.libraryRows[0].resolvedFile(root)==nil && a.libraryRows[1].resolvedFile(root) != nil)
    let buffer=NoteBuffer(Todo(title:"史料",notes:"引文与校勘"))
    buffer.heading(true)
    let note=ProjectResource(project:g.id,kind:.note,title:"读书笔记",text:buffer.editor.string,rtf:try buffer.encode(),task:task.id)
    let paper=ProjectResource(project:g.id,kind:.citation,title:"研究",category:"民国",author:"甲",source:"史学",year:"1930",pinned:true)
    precondition(paper.matches("甲 1930") && note.currentPhase([task])==task.phase)
    precondition(!ProjectResource(project:g.id,kind:.web,title:"无效",address:"file:///tmp").valid)
    a.putResource(note);a.putResource(paper)
    let copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(a)).validated()
    precondition(copy==a && SearchEntry.find("引文与校勘",in:copy).contains{$0.id==note.id})
    var left=a,right=a
    left.projectResources?[2].title="新笔记"
    right.projectResources?[3].title="新文献"
    var merge=ArchiveMerge()
    let result=try merge.combine(a,left,right)
    precondition(merge.conflicts.isEmpty && result.libraryRows[2].title=="新笔记" && result.libraryRows[3].title=="新文献")
    print("Project library verified: legacy data, links, managed copy, RTF, metadata, search, phase, merge")
}
