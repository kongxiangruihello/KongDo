import SwiftUI
import Combine
import UniformTypeIdentifiers
import SQLite3

let tones:[Color] = [.teal,.blue,.indigo,.orange,.pink,.green,.purple]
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
    var trashed = false
    var cycle:Cycle?
    var anchor:Date?
    var lead:Int?
    var duration:Int?
    var stage:String?
    var manualQuadrant:Int?
    var phase:UUID?
    var termID:UUID?
    var interval:Int?
    var until:Date?
    var tags:[String] { labels.split(whereSeparator: { " ,，#、\n".contains($0) }).map(String.init) }
    func matches(_ filter:String, _ query:String, now:Date) -> Bool {
        guard trashed == (filter == "trash") else { return false }
        if !query.isEmpty {
            return ([title,notes,labels]+steps.map(\.title)).joined(separator:" ").localizedStandardContains(query)
        }
        if trashed { return true }
        if completed != nil { return filter == "done" }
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
    var academy:Academy?
    func validated() throws -> Self {
        let folders = Set(groups.filter(\.isFolder).map(\.id))
        let lists = Set(groups.filter{!$0.isFolder}.map(\.id))
        let habitsList=habits ?? []
        guard school.valid,validGoals, Set(habitsList.map(\.id)).count==habitsList.count, habitsList.allSatisfy({$0.valid}),
              version == 1, Set(groups.map(\.id)).count == groups.count,
              Set(lanes).count==lanes.count,
              Set(items.map(\.id)).count == items.count,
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
    private var db:OpaquePointer?
    init(_ folder:URL) throws {
        self.folder = folder
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        guard sqlite3_open(folder.appending(path:"tasks.sqlite").path,&db) == SQLITE_OK,
              sqlite3_exec(db,"CREATE TABLE IF NOT EXISTS snapshot(id INTEGER PRIMARY KEY, payload BLOB NOT NULL)",nil,nil,nil) == SQLITE_OK
        else { throw Failure("无法打开任务数据库") }
    }
    deinit { sqlite3_close(db) }
    func read() throws -> Archive {
        var s:OpaquePointer?
        defer { sqlite3_finalize(s) }
        guard sqlite3_prepare_v2(db,"SELECT payload FROM snapshot WHERE id=1",-1,&s,nil) == SQLITE_OK else {throw Failure("读取失败")}
        switch sqlite3_step(s) {
        case SQLITE_DONE:return Archive()
        case SQLITE_ROW:
            guard let bytes = sqlite3_column_blob(s,0) else {throw Failure("任务库损坏")}
            return try JSONDecoder().decode(Archive.self,from:Data(bytes:bytes,count:Int(sqlite3_column_bytes(s,0)))).validated()
        default:throw Failure("无法读取任务，原库已保留")
        }
    }
    func write(_ archive:Archive) throws {
        let data = try JSONEncoder().encode(archive)
        var s:OpaquePointer?
        defer { sqlite3_finalize(s) }
        guard sqlite3_prepare_v2(db,"INSERT OR REPLACE INTO snapshot VALUES(1,?)",-1,&s,nil) == SQLITE_OK,
              data.withUnsafeBytes({ sqlite3_bind_blob(s,1,$0.baseAddress,Int32($0.count),unsafeBitCast(-1,to:sqlite3_destructor_type.self)) }) == SQLITE_OK,
              sqlite3_step(s) == SQLITE_DONE else {throw Failure("保存失败，请检查磁盘空间并重试")}
    }
    func backup(_ archive:Archive,auto:Bool) throws {
        let dir = folder.appending(path:"Backups")
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let fmt = DateFormatter()
        fmt.dateFormat = auto ? "yyyy-MM-dd" : "yyyy-MM-dd-HHmmss-SSS"
        let path = dir.appending(path:"KongDo-"+fmt.string(from:Date())+".json")
        if auto && FileManager.default.fileExists(atPath:path.path){return}
        try JSONEncoder().encode(archive).write(to:path,options:.atomic)
    }
}
@MainActor final class Store:ObservableObject {
    var focusTimer:AnyCancellable?
    var focusNotice:Task<Void,Never>?
    @Published var focusLink:UUID?
    @Published var focusRequest:UUID?
    @Published var searchTarget:UUID?
    @Published var incoming:Batch?
    @Published var module=Module.overview
    @Published var immersive=false
    @Published var listFilter="today"
    @Published var listSelection:UUID?
    @Published var listDraft=""
    @Published var listSearch=""
    @Published var taskAction:String?
    @Published var calendarTarget:UUID?
    @Published var data = Archive() {
        didSet {
            guard let database else {return}
            do {
                if oldValue.academy != nil || oldValue.goals != nil || oldValue.habits != nil || oldValue.focus != nil || !oldValue.items.isEmpty || !oldValue.groups.isEmpty { try database.backup(oldValue,auto:true) }
                try database.write(data)
                if oldValue.habits != data.habits {HabitNotices.shared.update(data.habits ?? [])}
                if oldValue.items != data.items {Alerts.shared.refresh(data.items)}
                if oldValue.focus?.active != data.focus?.active {scheduleClock()}
                Storage.ready = true
            } catch { Storage.ready = false; message = error.localizedDescription }
        }
    }
    @Published var message:String?
    var database:Storage?
    init(folder:URL = Storage.root) {
        do {
            let db = try Storage(folder)
            data = try db.read()
            database = db
            Storage.ready = true
        } catch {message = error.localizedDescription}
    }
    func backup() {
        do {try database?.backup(data,auto:false); reveal()}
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
            let alert = NSAlert()
            alert.messageText = "恢复 \(next.items.count) 条任务？"
            alert.informativeText = "将先备份现有数据，再替换任务、学期课表、写作记录、模板、长期目标、习惯打卡、计时状态和专注历史。"
            let lines=next.items.prefix(6).map{$0.title}.joined(separator:"\n")
            alert.informativeText+="\n\n当前 \(data.items.count) 项 → 备份 \(next.items.count) 项\n清单 \(next.groups.filter{!$0.isFolder}.count) · 目标 \(next.objectives.count) · 习惯 \(next.habits?.count ?? 0) · 专注 \(next.focus?.history.count ?? 0) · 学期 \(next.school.terms.count) · 写作 \(next.school.books.count)\n\n"+String(lines.prefix(260))
            alert.addButton(withTitle:"恢复")
            alert.addButton(withTitle:"取消")
            guard alert.runModal() == .alertFirstButtonReturn else {return}
            try database?.backup(data,auto:false)
            data = next
        } catch {message = error.localizedDescription}
    }
}
