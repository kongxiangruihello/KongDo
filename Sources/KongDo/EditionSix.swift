import SwiftUI

extension FocusBook {
    func secondsOnDay(_ start:Date)->Double {
        let end=Civil.plus(start,1)
        var total=0.0
        for run in history {
            for span in run.pieces where span.start<end && span.end>start {
                total+=min(end,span.end).timeIntervalSince(max(start,span.start))
            }
        }
        return total
    }
}
extension TodayPlan {
    func deskHighlight(_ now:Date)->String? {
        if let row=timeline.first(where:{$0.completed==nil && ($0.due ?? .distantPast)>now}),let start=row.blockStart {
            let label=start<=now ? "进行中":TodayAgendaSnapshot.clock(start)
            return label+"  ·  "+row.title
        }
        if let row=due.first(where:{$0.completed==nil}){return "今日待办  ·  "+row.title}
        return nil
    }
}

extension Archive {
    func verifyRestoreSource(_ source:URL)throws{
        let current=try JSONDecoder().decode(Archive.self,from:Data(contentsOf:source)).validated()
        guard current==self else{throw Failure("备份文件已变化，请重新预览后恢复。")}
    }
    static func backupReport(_ url:URL)throws->String{
        let data=try Data(contentsOf:url,options:.mappedIfSafe)
        let copy=try JSONDecoder().decode(Self.self,from:data).validated()
        return "可读取 · \(copy.items.count) 项任务 · \(copy.objectives.count) 个项目 · \(copy.activeNotes.count) 篇笔记 · 回收站笔记 \(copy.discardedNotes.count) 篇"
    }
    mutating func saveDraft(_ draft:MarkdownNote,base:MarkdownNote)->MarkdownNote {
        var expected=base
        let existing=notesList.first{$0.id==draft.id}
        if let existing {
            if draft.folder==base.folder {expected.folder=existing.folder}
            expected.pinned=existing.pinned
            expected.deletedAt=existing.deletedAt
        }
        var row=draft
        if existing != expected || (base.deletedAt==nil && expected.deletedAt != nil) {
            row.id=UUID();row.title=draft.name+" · 本地副本";row.deletedAt=nil
        }else{
            row.pinned=expected.pinned
            if draft.folder==base.folder {row.folder=expected.folder}
        }
        row.recordChange(from:expected)
        putNote(row)
        return row
    }
}

struct NoteWordStatus:View {
    let source:String
    @State private var words:Int?
    var body:some View {
        Text(words.map{"\($0) 字 · 约 \((300-1+$0)/300) 分钟"} ?? "正在统计…")
            .help("中文按字、外文按词，按每分钟 300 字估算")
            .task(id:source){
                if source.utf8.count>4096 {
                    try? await Task.sleep(for:.milliseconds(320))
                    guard !Task.isCancelled else{return}
                    let value=await Task.detached(priority:.utility){[source] in NoteWriting.count(source)}.value
                    if !Task.isCancelled {words=value}
                }else{words=NoteWriting.count(source)}
            }
    }
}

func editionChecks()throws {
    let a=UUID(),b=UUID(),c=UUID()
    precondition(DriveIndex.acyclic([a:[],b:[a],c:[a,b]]))
    precondition(!DriveIndex.acyclic([a:[b],b:[a],c:[b]]))
    let base=MarkdownNote(title:"稿件",source:"原文")
    var db=Archive(),draft=base
    draft.source="未保存"
    let rescued=db.saveDraft(draft,base:base)
    precondition(rescued.id != base.id && db.activeNotes.first?.source==draft.source)
    db.putNote(base)
    db.setDiscarded(base.id,true)
    let copy=db.saveDraft(draft,base:base)
    precondition(copy.id != base.id && db.discardedNotes.first?.id==base.id)
    let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer{try? FileManager.default.removeItem(at:folder)}
    try JSONEncoder().encode(db).write(to:folder,options:.atomic)
    let report=try Archive.backupReport(folder)
    precondition(report.contains("2 篇笔记"))
    try db.verifyRestoreSource(folder)
    try JSONEncoder().encode(Archive()).write(to:folder,options:.atomic)
    do {try db.verifyRestoreSource(folder);fatalError("changed restore source accepted")}catch{}
    try Data([0]).write(to:folder)
    do{_=try Archive.backupReport(folder);fatalError("invalid backup")}catch{}
    let day=Civil.cal.startOfDay(for:Date())
    let piece=DateInterval(start:day.addingTimeInterval(-45),duration:125)
    let book=FocusBook(history:[FocusRun(kind:.up,title:"写作",limit:0,pieces:[piece])])
    precondition(book.secondsOnDay(day)==80 && book.daily()[day]==80)
    print("Edition six checks passed: sync cycle, draft rescue, trash, backup verification, midnight focus")
}
