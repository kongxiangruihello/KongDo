import SwiftUI
import Combine
import UniformTypeIdentifiers
import SQLite3

let tones:[Color] = [.teal,.blue,.indigo,.orange,.pink,.green,.purple]
// Kept only for old backup and sync compatibility.
struct Stage:Codable,Identifiable,Equatable {
    var id=UUID()
    var title:String
}
struct Grouping: Codable, Identifiable, Equatable {
    var id = UUID()
    var name:String
    var tone = 0
    var folder:UUID?
    var isFolder = false
}
struct StepItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title:String
    var done = false
    var depth:Int?
}
struct Todo: Codable, Identifiable, Equatable {
    var id = UUID()
    var title:String
    var list:UUID?
    var due:Date?
    var timed = false
    var priority = 4
    var notes = ""
    var labels = ""
    var steps:[StepItem] = []
    var completed:Date?
    var skipped:SkipRecord?
    var trashed = false
    var cycle:Cycle?
    var anchor:Date?
    var lead:Int?
    var moreLeads:[Int]?
    var nagMinutes:Int?
    var readThrough:Date?
    var duration:Int?
    var stage:String?
    // Round-trip metadata from older archives without using it for routing or sorting.
    var manualQuadrant:Int?
    var phase:UUID?
    var termID:UUID?
    var classInfo:LessonInfo?
    var lessonPlan:LessonPlan?
    var interval:Int?
    var until:Date?
    var skipMissed:Bool?
    var lastWeekday:Bool?
    var later:Date?
    var projectStart:Date?
    var predecessor:UUID?
    var outputKind:String?
    var pages:Int?
    var readPages:Int?
    var workArea:String?
    var blocks:[WorkBlock]?
    var estimate:Int?
    var richNote:Data?
    var resources:[MaterialRef]?
    var related:[UUID]?
    var changes:[TaskChange]?
    var todayPin:Int?
    var extraRule:ExtraRule?
    var remindAtStart:Bool?
    // Remaining slots include the current due date. Explicit dates store only later slots.
    var occurrencesLeft:Int?
    var followingDays:[Int]?
    var projectParent:UUID?
    var milestone:Bool?
    var tags:[String] { labels.split(whereSeparator: { " ,，#、\n".contains($0) }).map(String.init) }
    func matches(_ filter:String, _ query:String, now:Date) -> Bool {
        guard trashed == (filter == "trash") else { return false }
        if !query.isEmpty {
            return ([title,notes,labels]+steps.map(\.title)).joined(separator:" ").localizedStandardContains(query)
        }
        if trashed { return true }
        if skipped != nil {return filter=="skipped"}
        if completed != nil { return filter == "done" }
        if filter=="all"{return true}
        if filter=="inbox"{return list==nil}
        if filter=="done"{return false}
        if filter.hasPrefix("#"){return tags.contains(String(filter.dropFirst()))}
        if filter.count==36{return list?.uuidString==filter}
        let day = due.flatMap { Calendar.current.dateComponents([.day],from:Calendar.current.startOfDay(for:now),to:Calendar.current.startOfDay(for:$0)).day }
        switch filter {
        case "today":return day == 0
        case "late":return (day ?? 0) < 0
        case "tomorrow":return day == 1
        case "week":return (0..<7).contains(day ?? -1)
        case "all":return true
        case "inbox":return list == nil
        default:return list?.uuidString == filter || tags.contains(where:{"#"+$0 == filter})
        }
    }
}
struct Archive: Codable, Equatable {
    var version = 1
    var groups:[Grouping] = []
    var items:[Todo] = []
    var smart:[Smart]?
    var stages:[Stage]?
    var focus:FocusBook?
    var habits:[Habit]?
    var goals:[LongGoal]?
    var projectFolders:[ProjectFolder]?
    var projectTemplates:[ProjectPattern]?
    var projectResources:[ProjectResource]?
    var academy:Academy?
    var journals:[Int:DayLog]?
    var portfolio:Portfolio?
    var anniversaries:[Anniversary]?
    var pinnedDay:UUID?
    var markdownNotes:[MarkdownNote]?
    var noteDirectories:[String]?
    func validated() throws -> Self {
        let folders = Set(groups.filter(\.isFolder).map(\.id))
        let lists = Set(groups.filter{!$0.isFolder}.map(\.id))
        let habitsList=habits ?? []
        let allIDs=items.map(\.id)+school.terms.flatMap{$0.suspended.map(\.id)}
        guard Set(notesList.map(\.id)).count==notesList.count,items.allSatisfy({$0.validRepeatPlan}),validDays,registry.valid,validJournals,school.valid,validGoals,validResources,validBlocks,
              items.allSatisfy({$0.validReading && $0.validDossier}) && school.templates.allSatisfy({$0.validDossier}) && school.terms.flatMap({$0.suspended}).allSatisfy({$0.validDossier}),
              Set((smart ?? []).map(\.id)).count==(smart ?? []).count,
              items.allSatisfy({ (1...99).contains($0.interval ?? 1) && (0...525600).contains($0.lead ?? 0) && $0.validAlarms }),
               Set(habitsList.map(\.id)).count==habitsList.count, habitsList.allSatisfy({$0.valid}),
              version == 1, Set(groups.map(\.id)).count == groups.count,
              Set((stages ?? []).map(\.id)).count==(stages ?? []).count,
              Set(allIDs).count == allIDs.count,
              groups.allSatisfy({ tones.indices.contains($0.tone) && ($0.folder == nil || (!$0.isFolder && folders.contains($0.folder!))) }),
              items.allSatisfy({ (1...4).contains($0.priority) && ($0.list == nil || lists.contains($0.list!)) && Set($0.steps.map(\.id)).count == $0.steps.count })
        else { throw Failure("备份格式或数据无效") }
        return self
    }
    mutating func remove(_ g:Grouping) {
        smart = smart?.map { var s=$0; if s.list == g.id {s.list=nil};return s }
        groups.removeAll{$0.id == g.id}
        for i in groups.indices where groups[i].folder == g.id { groups[i].folder = nil }
        for i in items.indices where items[i].list == g.id { items[i].list = nil }
    }
}
struct Failure:LocalizedError {
    let errorDescription:String?
    init(_ value:String){ errorDescription = value }
}
final class Storage {
    static var ready = false
    static let root = URL.applicationSupportDirectory.appending(path:"KongDo",directoryHint:.isDirectory)
    let folder:URL
    var db:OpaquePointer?
    var observed:Int64=0
    private(set) var libraryID=""
    private var backedUpDay:Date?
    init(_ folder:URL) throws {
        self.folder = folder
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        guard sqlite3_open(folder.appending(path:"tasks.sqlite").path,&db) == SQLITE_OK,
              sqlite3_exec(db,"CREATE TABLE IF NOT EXISTS snapshot(id INTEGER PRIMARY KEY, payload BLOB NOT NULL)",nil,nil,nil) == SQLITE_OK
        else { throw Failure("无法打开任务数据库") }
        sqlite3_busy_timeout(db,1200)
        try sql("CREATE TABLE IF NOT EXISTS localRevision(id INTEGER PRIMARY KEY,library TEXT NOT NULL,revision INTEGER NOT NULL,updated INTEGER NOT NULL)")
        try sql("INSERT OR IGNORE INTO localRevision VALUES(1,hex(randomblob(16)),0,0)")
        try sql("CREATE TABLE IF NOT EXISTS checkpoints(rev INTEGER PRIMARY KEY,created INTEGER NOT NULL,payload BLOB NOT NULL)")
        try sql("CREATE INDEX IF NOT EXISTS checkpointTime ON checkpoints(created)")
        var identifier:OpaquePointer?
        defer {sqlite3_finalize(identifier)}
        guard sqlite3_prepare_v2(db,"SELECT library FROM localRevision WHERE id=1",-1,&identifier,nil)==SQLITE_OK,
              sqlite3_step(identifier)==SQLITE_ROW,let raw=sqlite3_column_text(identifier,0) else{throw Failure("无法读取数据库标识。")}
        libraryID=String(cString:raw)
        observed=try version()
    }
    deinit { sqlite3_close(db) }
    func read(previous:Bool=false) throws -> Archive {
        var s:OpaquePointer?
        defer { sqlite3_finalize(s) }
        guard sqlite3_prepare_v2(db,previous ? "SELECT payload FROM snapshot WHERE id=2":"SELECT payload FROM snapshot WHERE id=1",-1,&s,nil) == SQLITE_OK else {throw Failure("读取失败")}
        switch sqlite3_step(s) {
        case SQLITE_DONE:
            guard !previous,try number("SELECT revision+(SELECT count(*) FROM snapshot)+(SELECT count(*) FROM checkpoints) FROM localRevision WHERE id=1")==0 else{throw Failure("缺少数据库快照，原库已保留。")}
            return Archive()
        case SQLITE_ROW:
            guard let bytes = sqlite3_column_blob(s,0) else {throw Failure("任务库损坏")}
            return try JSONDecoder().decode(Archive.self,from:Data(bytes:bytes,count:Int(sqlite3_column_bytes(s,0)))).validated()
        default:throw Failure("无法读取任务，原库已保留")
        }
    }
    func persist(_ data:Data) throws {
        var s:OpaquePointer?
        defer { sqlite3_finalize(s) }
        guard sqlite3_prepare_v2(db,"INSERT OR REPLACE INTO snapshot VALUES(1,?)",-1,&s,nil) == SQLITE_OK,
              data.withUnsafeBytes({ sqlite3_bind_blob(s,1,$0.baseAddress,Int32($0.count),unsafeBitCast(-1,to:sqlite3_destructor_type.self)) }) == SQLITE_OK,
              sqlite3_step(s) == SQLITE_DONE else {throw Failure("保存失败，请检查磁盘空间并重试")}
    }
    func backup(_ archive:Archive,auto:Bool) throws {
        let today=Civil.cal.startOfDay(for:Date())
        if auto && backedUpDay==today {return}
        let dir = folder.appending(path:"Backups")
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let fmt = DateFormatter()
        fmt.dateFormat = auto ? "yyyy-MM-dd" : "yyyy-MM-dd-HHmmss-SSS"
        let path = dir.appending(path:"KongDo-"+fmt.string(from:Date())+(auto ? "":"-"+String(UUID().uuidString.prefix(6)))+".json")
        if auto && FileManager.default.fileExists(atPath:path.path){
            if (try? JSONDecoder().decode(Archive.self,from:Data(contentsOf:path)).validated())==nil {try backup(archive,auto:false)}
            backedUpDay=today;return
        }
        let bytes=try JSONEncoder().encode(archive)
        let decoded=try JSONDecoder().decode(Archive.self,from:bytes).validated()
        guard decoded==archive else{throw Failure("备份内容无法完整还原，已停止写入。")}
        try bytes.write(to:path,options:.atomic)
        guard try Data(contentsOf:path)==bytes else{throw Failure("备份写入校验未通过。")}
        if auto {backedUpDay=today}
    }
}
@MainActor final class Store:ObservableObject {
    var focusTimer:AnyCancellable?
    var focusNotice:Task<Void,Never>?
    @Published var focusMode=ClockKind.tomato
    @Published var focusLink:UUID?
    @Published var focusRequest:UUID?
    @Published var searchTarget:UUID?
    @Published var incoming:Batch?
    @Published var module=Module.overview
    @Published var noteRoom=false
    @Published var immersive=false
    @Published var projectRoom=false
    @Published var projectTool=ProjectTool.desk
    @Published var listFilter="today"
    @Published var listSelection:UUID?
    @Published var listDraft=""
    @Published var listSearch=""
    @Published var taskAction:String?
    @Published var breakTarget:Date?
    @Published var teachingTarget:UUID?
    @Published var calendarTarget:UUID?
    let projection=DeskProjection()
    @Published var snapshot=Archive(){didSet{projection.clear()}}
    @Published var history=EditHistory()
    @Published var message:String?
    @Published var toast:String?
    var toastTask:Task<Void,Never>?
    func feedback(_ value:String){
        toastTask?.cancel()
        toast=value
        toastTask=Task{[weak self] in
            try? await Task.sleep(for:.seconds(3))
            if !Task.isCancelled {self?.toast=nil}
        }
    }
    var database:Storage?
    @Published private(set) var loading=false
    @Published var recoveryLaunch=false
    private var opening=false
    var servicesStarted=false
    init(folder:URL = Storage.root,deferred:Bool=false) {
        if deferred {loading=true;return}
        loadLibrary(folder)
    }
    func startLibrary(){
        guard loading,!opening else{return}
        opening=true
        Task {
            let folder=Storage.root
            do {
                let (db,archive)=try await Task.detached(priority:.userInitiated){
                    let handle=try Storage(folder)
                    return (handle,try handle.read())
                }.value
                snapshot=archive
                finishLoading(db,folder)
            }catch{
                // Run interactive recovery only after the main window exists.
                loadLibrary(folder)
            }
            loading=false
        }
    }
    private func loadLibrary(_ folder:URL){
        do {
            let db = try Storage(folder)
            do {snapshot = try db.read()} catch {
                var candidate=try? db.read(previous:true)
                let fromHistory=candidate==nil
                if fromHistory {
                    for row in try db.checkpoints(){
                        if let good=try? db.checkpoint(row.id){candidate=good;break}
                    }
                }
                guard let prior=candidate else{throw error}
                let dialog=NSAlert()
                dialog.messageText="当前任务库无法读取"
                dialog.informativeText=(fromHistory ? "最近可读的历史版本有":"上一份快照有")+" \(prior.items.count) 项任务。恢复前会保存当前原始数据。"
                dialog.addButton(withTitle:"恢复此版本")
                dialog.addButton(withTitle:"取消")
                guard dialog.runModal() == .alertFirstButtonReturn else{throw error}
                try db.backup(prior,auto:false)
                try db.repair(prior)
                snapshot=prior
            }
            finishLoading(db,folder)
        } catch {message = error.localizedDescription}
    }
    private func finishLoading(_ db:Storage,_ folder:URL){
            if recoveryLaunch {module = .transfer}
            else if let raw=UserDefaults.standard.string(forKey:"landing"){
                module=Module.landing(raw)
                if folder==Storage.root,raw != module.rawValue {
                    UserDefaults.standard.set(module.rawValue,forKey:"landing")
                }
            }
            focusMode=snapshot.focus?.active?.kind ?? snapshot.focus?.next ?? .tomato
            focusLink=snapshot.focus?.linked
            database = db
            Storage.ready = true
    }
    func backup() {
        do {
            guard let database else{throw Failure("资料库不可用，未备份。")}
            try database.backup(data,auto:false)
            feedback("已备份并校验项目、任务和资料记录")
            reveal()
        }
        catch {message = error.localizedDescription}
    }
    func reveal() {
        NSWorkspace.shared.open(Storage.root.appending(path:"Backups"))
    }
    func restore() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.directoryURL = Storage.root.appending(path:"Backups")
        guard panel.runModal() == .OK,let file = panel.url else {return}
        previewRestore(file)
    }
    func previewRestore(_ file:URL){
        do {
            let next = try JSONDecoder().decode(Archive.self,from:Data(contentsOf:file)).validated()
            confirmRestore(next,source:file)
        } catch {message=error.localizedDescription}
    }
    func confirmRestore(_ next:Archive,source:URL?=nil){
        do{
            let before=data
            let alert = NSAlert()
            alert.messageText = "恢复 \(next.items.count) 条任务？"
            alert.informativeText = "将先备份现有数据，再替换纪念日、成果档案、聘期目标、笔记、日志、任务、学期课表、写作记录、模板、项目与目标、习惯打卡、计时状态和专注历史。"
            let lines=next.items.prefix(6).map{$0.title}.joined(separator:"\n")
            alert.informativeText+="\n\n当前 \(data.items.count) 项 → 备份 \(next.items.count) 项\n清单 \(next.groups.filter{!$0.isFolder}.count) · 项目 \(next.objectives.count) · 习惯 \(next.habits?.count ?? 0) · 专注 \(next.focus?.history.count ?? 0) · 寒暑假 \(next.school.breaks.count) · 学期 \(next.school.terms.count) · 写作 \(next.school.books.count) · 成果 \(next.records.count) · 纪念日 \(next.specialDays.count) · 日志 \(next.journals?.count ?? 0)\n\n"+String(lines.prefix(260))
            alert.informativeText+="\n\n当前："+data.countsForTransfer()+"\n备份："+next.countsForTransfer()+"\n笔记内嵌图片随库恢复，外部附件只恢复引用。"
            if book.active != nil {alert.informativeText+="\n当前计时将被备份里的计时状态替换。"}
            alert.addButton(withTitle:"恢复")
            alert.addButton(withTitle:"取消")
            guard alert.runModal() == .alertFirstButtonReturn else {return}
            guard let database else{throw Failure("本机资料库不可用，未恢复。")}
            guard before==data else{throw Failure("本机资料库在预览期间发生变化，请重新预览。")}
            if let source {
                try next.verifyRestoreSource(source)
            }
            _=try next.validated()
            try database.backup(data,auto:false)
            if commit(next,history:EditHistory()){listSelection=nil;listFilter="today";listSearch="";feedback("已恢复备份")}
        } catch {message = error.localizedDescription}
    }
}
