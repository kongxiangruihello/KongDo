import SwiftUI
import SQLite3

struct SavedRevision:Identifiable {
    let id:Int64
    let date:Date
    let bytes:Int64
}

extension Storage {
    func checkpoints()throws->[SavedRevision]{
        var stmt:OpaquePointer?
        defer{sqlite3_finalize(stmt)}
        guard sqlite3_prepare_v2(db,"SELECT rev,created,length(payload) FROM checkpoints ORDER BY rev DESC",-1,&stmt,nil)==SQLITE_OK else{throw Failure("无法读取版本目录")}
        var rows=[SavedRevision]()
        while true {
            let code=sqlite3_step(stmt)
            if code==SQLITE_DONE {return rows}
            guard code==SQLITE_ROW else{throw Failure("版本目录读取失败")}
            rows.append(SavedRevision(id:sqlite3_column_int64(stmt,0),date:Date(timeIntervalSince1970:sqlite3_column_double(stmt,1)),bytes:sqlite3_column_int64(stmt,2)))
        }
    }
    func checkpoint(_ rev:Int64)throws->Archive{
        var stmt:OpaquePointer?
        defer{sqlite3_finalize(stmt)}
        guard sqlite3_prepare_v2(db,"SELECT payload FROM checkpoints WHERE rev=?",-1,&stmt,nil)==SQLITE_OK,
              sqlite3_bind_int64(stmt,1,rev)==SQLITE_OK,sqlite3_step(stmt)==SQLITE_ROW,
              let raw=sqlite3_column_blob(stmt,0) else{throw Failure("版本已轮替，请刷新列表。")}
        return try JSONDecoder().decode(Archive.self,from:Data(bytes:raw,count:Int(sqlite3_column_bytes(stmt,0)))).validated()
    }
    func retainCheckpoint(_ now:Date)throws{
        let timestamp=Int64(now.timeIntervalSince1970)
        let latest=try number("SELECT coalesce(max(created),0) FROM checkpoints")
        guard latest>timestamp || timestamp-latest>=1800 else{return}
        try sql("INSERT OR IGNORE INTO checkpoints SELECT revision,\(timestamp),payload FROM localRevision,snapshot WHERE localRevision.id=1 AND snapshot.id=1 AND length(payload)<=67108864")
        try sql("DELETE FROM checkpoints WHERE rev IN (SELECT rev FROM (SELECT rev,row_number() OVER (ORDER BY rev DESC) AS n,sum(length(payload)) OVER (ORDER BY rev DESC) AS bytes FROM checkpoints) WHERE n>12 OR bytes>67108864)")
    }
    func repair(_ prior:Archive)throws{
        _=try prior.validated()
        let payload=try JSONEncoder().encode(prior)
        guard payload.count<Int(Int32.max) else{throw Failure("快照过大")}
        try sql("BEGIN IMMEDIATE")
        do{
            guard try version()==observed else{throw Failure("任务库已更新，请重新启动。")}
            try sql("CREATE TABLE IF NOT EXISTS recovery AS SELECT * FROM snapshot WHERE 0")
            try sql("INSERT INTO recovery SELECT * FROM snapshot WHERE id=1")
            try persist(payload)
            try sql("INSERT OR REPLACE INTO snapshot SELECT 2,payload FROM snapshot WHERE id=1")
            try sql("UPDATE localRevision SET revision=revision+1,updated=strftime('%s','now') WHERE id=1")
            try sql("COMMIT")
        }catch{try? sql("ROLLBACK");throw error}
    }
}

struct VersionShelf:View {
    @ObservedObject var store:Store
    @State private var rows=[SavedRevision]()
    @State private var status=""
    func reload(){
        do{rows=try store.database?.checkpoints() ?? [];status=""}
        catch{status=error.localizedDescription}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack{
                StudyHeading("历史版本","VERSIONS")
                Spacer()
                Button("检查数据库"){store.checkStorage()}
                Button("上一份快照…"){store.loadPrevious();reload()}
                Button("刷新"){reload()}
            }
            Text("更改前每半小时最多保留一份，最多 12 份、合计 64 MiB。历史版本与原库位于同一台 Mac，请另存 JSON 备份。").foregroundStyle(.secondary)
            if !status.isEmpty {Text(status).foregroundStyle(.orange)}
            if rows.isEmpty {
                ContentUnavailableView("还没有历史版本",systemImage:"clock.arrow.circlepath",description:Text("已有数据在下一次修改前自动留存。"))
            } else {
                List(rows){r in
                    HStack(spacing:16){
                        Image(systemName:"clock.arrow.circlepath").foregroundStyle(Color.accentColor)
                        Text(r.date.formatted(date:.abbreviated,time:.standard)).monospacedDigit()
                        Text("修订 \(r.id)").foregroundStyle(.secondary)
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount:r.bytes,countStyle:.file))
                        Button("另存 JSON…"){
                            let panel=NSSavePanel()
                            panel.nameFieldStringValue="KongDo-修订-\(r.id).json"
                            if panel.runModal() == .OK,let url=panel.url,let db=store.database {
                                do {try JSONEncoder().encode(db.checkpoint(r.id)).write(to:url,options:.atomic)}
                                catch {status=error.localizedDescription}
                            }
                        }
                        Button("合并缺失项…"){
                            do {if let db=store.database {try store.recoverMissing(db.checkpoint(r.id));reload()}}
                            catch {status=error.localizedDescription}
                        }
                        Button("预览与恢复…"){
                            do{
                                if let db=store.database {store.confirmRestore(try db.checkpoint(r.id));reload()}
                            } catch {status=error.localizedDescription}
                        }
                    }.padding(.vertical,9)
                }
            }
        }.padding(20).onAppear{reload()}
    }
}

func revisionChecks()throws {
    let folder=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString)
    defer{try? FileManager.default.removeItem(at:folder)}
    let db=try Storage(folder)
    let day=Civil.week(Date())
    var task=Todo(title:"科研",due:Civil.plus(day,3),notes:"论文校对",projectStart:day)
    let original=Archive(items:[task])
    try db.write(original,now:day)
    task.shiftPlan(2)
    precondition(task.finalDay==Civil.plus(day,5) && task.projectStart==Civil.plus(day,2))
    var a=Archive(items:[task])
    try db.write(a,now:day)
    try db.write(a,now:day.addingTimeInterval(120))
    let rows=try db.checkpoints()
    let stored=try db.checkpoint(rows[0].id)
    precondition(rows.count==1 && original==stored)
    try db.sql("UPDATE snapshot SET payload=x'00' WHERE id=1")
    do {_=try db.read();fatalError("corrupt snapshot accepted")}catch{}
    let prior=try db.read(previous:true)
    try db.repair(prior)
    let current=try db.read()
    let previous=try db.read(previous:true)
    precondition(current==a && previous==a)
    try db.sql("DELETE FROM snapshot WHERE id=1")
    do {_=try db.read();fatalError("missing snapshot accepted")}catch{}
    try db.repair(previous)
    for i in 1...15 {
        a.items[0].title="第 \(i) 次"
        try db.write(a,now:day.addingTimeInterval(Double(i*1801)))
    }
    let versions=try db.checkpoints()
    precondition(versions.count==12 && versions.last!.id>rows[0].id)
    try db.backup(a,auto:true)
    let file=try FileManager.default.contentsOfDirectory(at:folder.appending(path:"Backups"),includingPropertiesForKeys:nil)[0]
    try Data([0]).write(to:file)
    let reopened=try Storage(folder)
    try reopened.backup(a,auto:true)
    let files=try FileManager.default.contentsOfDirectory(at:file.deletingLastPathComponent(),includingPropertiesForKeys:nil)
    precondition(files.count==2 && files.contains{(try? JSONDecoder().decode(Archive.self,from:Data(contentsOf:$0)))==a})
    let filter=FilterDays(day)
    for shift in -2...8 {
        let sample=Todo(title:"课",due:Civil.plus(day,shift))
        for key in ["today","tomorrow","week","late","all"] {
            precondition(filter.includes(sample,key)==sample.matches(key,"",now:day))
        }
    }
    precondition(task.containsAll(["科研","校对"]) && !task.containsAll(["校对","不存在"]))
    let many=(0..<10000).map{Todo(title:"任务 \($0)",due:Civil.plus(day,$0%10))}
    let started=Date()
    let count=many.filter{filter.includes($0,"week")}.count
    precondition(count==7000)
    print("Revision checks passed: repair, missing snapshot, 12 versions, corrupt backup fallback, schedule shift, search, 10000-row filter \(Date().timeIntervalSince(started)) s")
}

@MainActor extension Store {
    func recoverMissing(_ saved:Archive)throws {
        guard let database else{throw Failure("无法打开本地数据库。")}
        let original=data
        var merge=ArchiveMerge()
        let result=try merge.combine(Archive(),original,saved)
        guard merge.changes>0 else{feedback("没有需要补回的记录");return}
        let dialog=NSAlert()
        dialog.messageText="从历史版本补回 \(merge.changes) 条记录？"
        dialog.informativeText="仅补回当前缺少的条目，包含曾删除的条目。保留本机已修改的 \(merge.conflicts.count) 条记录和当前计时。合并前自动备份。"
        dialog.addButton(withTitle:"备份并合并")
        dialog.addButton(withTitle:"取消")
        guard dialog.runModal() == .alertFirstButtonReturn else{return}
        guard original==data else{throw Failure("本机数据已变化，请重新预览。")}
        try database.backup(original,auto:false)
        if commit(result,history:EditHistory()){feedback("已补回 \(merge.changes) 条记录")}
    }
}
