import SwiftUI
import SQLite3

struct EditHistory {
    private(set) var back=[Archive]()
    private(set) var forward=[Archive]()
    private var field:UUID?
    private var last=Date.distantPast
    mutating func record(_ old:Archive,_ next:Archive,now:Date=Date()){
        var before=old,after=next
        before.focus=nil;after.focus=nil
        guard before != after else{return}
        var key:UUID?
        var matchingArchive=before
        matchingArchive.journals=after.journals
        if matchingArchive==after {
            let dates=Set(before.logs.keys).union(after.logs.keys).filter{before.logs[$0] != after.logs[$0]}
            if dates.count==1,let d=dates.first {key=after.logs[d]?.id}
        } else if before.markdownNotes != after.markdownNotes && before.notesList.count==after.notesList.count {
            let changed=zip(before.notesList,after.notesList).filter{$0.0 != $0.1}
            if changed.count==1 {key=changed.first?.1.id}
        } else if before.items.count==after.items.count {
            let changed=before.items.indices.filter{before.items[$0] != after.items[$0]}
            if changed.count==1,let index=changed.first {
                let a=before.items[index],b=after.items[index]
                var matching=a
                matching.changes=b.changes;matching.richNote=b.richNote;matching.title=b.title;matching.notes=b.notes;matching.labels=b.labels
                if matching==b {key=a.id}
            }
        }
        if key==nil || key != field || now.timeIntervalSince(last)>0.8 {
            back.append(before)
            let cap=max(2,min(40,60000/max(1,before.items.count)))
            if back.count>cap {back.removeFirst(back.count-cap)}
        }
        forward.removeAll();field=key;last=now
    }
    mutating func step(_ current:Archive,redo:Bool)->Archive? {
        guard var next=redo ? forward.popLast():back.popLast() else{return nil}
        var saved=current
        saved.focus=nil
        if redo {back.append(saved)} else {forward.append(saved)}
        next.focus=current.focus
        field=nil
        return next
    }
}

extension Storage {
    func sql(_ command:String)throws {
        guard sqlite3_exec(db,command,nil,nil,nil)==SQLITE_OK else{
            throw Failure("数据库操作失败，未提交更改。请检查磁盘空间及文件权限。")
        }
    }
    func number(_ query:String)throws->Int64 {
        var stmt:OpaquePointer?
        defer{sqlite3_finalize(stmt)}
        guard sqlite3_prepare_v2(db,query,-1,&stmt,nil)==SQLITE_OK, sqlite3_step(stmt)==SQLITE_ROW else{throw Failure("无法读取本地数据库版本。")}
        return sqlite3_column_int64(stmt,0)
    }
    func version()throws->Int64 {try number("PRAGMA data_version")}
    func write(_ archive:Archive,now:Date=Date())throws {
        let payload=try JSONEncoder().encode(archive)
        guard payload.count<Int(Int32.max) else{throw Failure("数据量超过本地存储限制。")}
        try sql("BEGIN IMMEDIATE")
        do {
            guard try version()==observed else {throw Failure("其他窗口或进程已更改任务库。为避免覆盖，请重新启动 KongDo。")}
            try retainCheckpoint(now)
            try sql("INSERT OR REPLACE INTO snapshot SELECT 2,payload FROM snapshot WHERE id=1")
            try persist(payload)
            try sql("UPDATE localRevision SET revision=revision+1,updated=strftime('%s','now') WHERE id=1")
            try sql("COMMIT")
        } catch {
            try? sql("ROLLBACK")
            throw error
        }
    }
    func integrity()throws->String {
        guard try version()==observed else{throw Failure("数据库已由其他进程更改，请重新打开。")}
        var stmt:OpaquePointer?
        defer{sqlite3_finalize(stmt)}
        guard sqlite3_prepare_v2(db,"PRAGMA quick_check",-1,&stmt,nil)==SQLITE_OK,
              sqlite3_step(stmt)==SQLITE_ROW,let result=sqlite3_column_text(stmt,0),String(cString:result)=="ok" else{throw Failure("数据库未通过检查，请保留原文件并核对备份。")}
        _=try read()
        let rev=try number("SELECT revision FROM localRevision WHERE id=1")
        return "SQLite 检查通过，当前数据可读取。存储修订号 \(rev)。"
    }
}

@MainActor extension Store {
    var data:Archive {
        get{snapshot}
        set{_ = commit(newValue)}
    }
    @discardableResult func commit(_ candidate:Archive,history replacement:EditHistory?=nil,lessonReason:String="",makeup:Bool=false)->Bool {
        guard let database else{return false}
        let old=snapshot
        var next=candidate
        if replacement==nil {
            next.recordLessonChanges(old,reason:lessonReason,makeup:makeup)
            next.updateDossiers(old)
        }
        if old==next {if let replacement {history=replacement};return true}
        do {
            if old != Archive(){try database.backup(old,auto:true)}
            try database.write(next)
            if let replacement {history=replacement} else {history.record(old,next)}
            snapshot=next
            if let mode=next.focus?.active?.kind ?? next.focus?.next,mode != focusMode {focusMode=mode}
            if old.habits != next.habits {HabitNotices.shared.update(next.habits ?? [])}
            if old.items != next.items {Alerts.shared.refresh(next.items)}
            if old.focus?.active != next.focus?.active {scheduleClock()}
            Storage.ready=true
            return true
        } catch {
            Storage.ready=false
            message=error.localizedDescription
            return false
        }
    }
    func stepHistory(_ redo:Bool){
        var edited=history
        guard let value=edited.step(snapshot,redo:redo) else{return}
        if commit(value,history:edited) {listSelection=nil;feedback(redo ? "已重做":"已撤销")}
    }
    func checkStorage(){
        do {message=try database?.integrity()} catch {message=error.localizedDescription}
    }
    func loadPrevious(){
        do {
            guard let db=database,try db.number("SELECT COUNT(*) FROM snapshot WHERE id=2")==1 else{throw Failure("暂无上一份快照。")}
            let previous=try db.read(previous:true)
            let alert=NSAlert()
            alert.messageText="恢复上一份数据库快照？"
            alert.informativeText="快照中有 \(previous.items.count) 条任务。恢复前会先备份当前数据，并清空撤销记录。"
            alert.addButton(withTitle:"恢复");alert.addButton(withTitle:"取消")
            guard alert.runModal() == .alertFirstButtonReturn else{return}
            try db.backup(snapshot,auto:false)
            if commit(previous,history:EditHistory()){listSelection=nil;feedback("已恢复上一份快照")}
        } catch {message=error.localizedDescription}
    }
}
func stabilityTests() throws {
    let root=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString)
    defer{try? FileManager.default.removeItem(at:root)}
    let db=try Storage(root)
    let t=Todo(title:"第一版")
    let a=Archive(items:[t])
    try db.write(a)
    let stale=try Storage(root)
    var b=a;b.items[0].title="第二版"
    try db.write(b)
    let previous=try db.read(previous:true)
    precondition(previous==a)
    do {try stale.write(a);fatalError("stale write accepted")}catch{}
    let kept=try db.read()
    precondition(kept==b)
    _=try db.integrity()
    var history=EditHistory()
    history.record(a,b)
    var updated=b;updated.focus=FocusBook(streak:2)
    let undo=history.step(updated,redo:false)!
    precondition(undo.items==a.items && undo.focus==updated.focus)
    let redo=history.step(undo,redo:true)!
    precondition(redo==updated)
    var repeatItem=t
    repeatItem.due=Date();repeatItem.cycle = .daily
    var skip=repeatItem
    skip.skipMissed=true
    let d=Civil.cal.startOfDay(for:Date())
    precondition(skip.nextDue(Civil.plus(d,-10),now:d)==d)
    skip.until=Civil.plus(d,-1)
    precondition(skip.nextDue(Civil.plus(d,-10),now:d)==nil)
    let initial=Archive(items:[repeatItem])
    var changed=initial
    changed.setCompleted([t.id],true)
    history.record(initial,changed)
    let reverted=history.step(changed,redo:false)!
    precondition(reverted==initial && changed.items.count==2)
    print("Stability tests passed: SQLite check, stale write rejection, previous snapshot, undo/redo, focus isolation and recurrence")
}
