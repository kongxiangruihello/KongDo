import SwiftUI
import UniformTypeIdentifiers

struct DataCenter:View {
    @ObservedObject var store:Store
    @State private var busy=false
    @State private var start=Civil.cal.startOfDay(for:Date())
    @State private var end=Civil.plus(Date(),90)
    @State private var notice=""
    @State private var files:[URL]=[]
    @State private var page=0
    var body:some View {
        VStack(spacing:0){
            HStack{
                StudyHeading("数据中心","ARCHIVE")
                Spacer()
                Picker("页面",selection:$page){
                    Text("导入与导出").tag(0)
                    Text("本地备份").tag(1)
                    Text("历史版本").tag(2)
                    Text("附件中心").tag(3)
                    Text("云盘同步").tag(4)
                }.pickerStyle(.segmented).labelsHidden().frame(width:590)
            }.studyHeader()
            Divider()
            if page==0 {
                Form {
                    Section("导入文件"){
                        HStack{
                            Button("滴答清单或 CSV…"){choose("csv")}
                            Button("Markdown…"){choose("md")}
                            Button("日历 ICS…"){choose("ics")}
                        }
                        Text("支持 UTF-8 文件。导入前可预览、勾选并去重。仅复制任务，重复规则和系统提醒不会迁移。").foregroundStyle(.secondary)
                    }
                    Section("从这台 Mac 读取"){
                        HStack{
                            DatePicker("日历范围",selection:$start,displayedComponents:.date)
                            DatePicker("至",selection:$end,displayedComponents:.date)
                            Button("预览日历事件"){apple(false)}.disabled(start>end || end>Civil.plus(start,366))
                        }
                        Button("预览未完成的提醒事项"){apple(true)}
                        Text("日历最多选择一年。需要系统授权，仅在本机读取。多日全天事件只取首日。导入后不自动同步。").foregroundStyle(.secondary)
                    }
                    Section("导出任务"){
                        HStack{
                            ForEach(["xlsx","csv","md","ics"],id:\.self){ext in
                                Button(ext=="xlsx" ? "Excel…":ext=="md" ? "Markdown…":ext.uppercased()+"…"){export(ext)}
                            }
                        }
                        Text("Excel 和 CSV 包含主要字段。Markdown 包含标题、完成状态和子任务。ICS 仅含已排期的待办。均不含回收站，完整迁移请使用本地备份。").foregroundStyle(.secondary)
                    }
                    Section("Kong 应用联动"){
                        Text("使用 kongdo://add?title=任务名称&notes=备注 打开新增预览，参数需进行 URL 编码。").textSelection(.enabled)
                    }
                }.formStyle(.grouped)
            } else if page==4 {DrivePage(store:store)} else if page==3 {MaterialCenter(store:store)} else if page==2 {VersionShelf(store:store)} else {
                Text("JSON 包含笔记内嵌图片、历史版本与回收站。外部附件仅保留引用，迁移时请另行复制 Attachments 文件夹。").font(.caption).foregroundStyle(.secondary).padding(.top,12)
                HStack{
                    Button("立即备份"){store.backup();refresh()}
                    Button("打开备份文件夹"){store.reveal()}
                    Button("选择备份恢复…"){store.restore();refresh()}
                    Spacer()
                    Button("刷新"){refresh()}
                }.padding()
                List(files,id:\.self){url in
                    HStack{
                        Label(url.lastPathComponent,systemImage:"doc.badge.clock")
                        Spacer()
                        Button("校验"){
                            busy=true;notice="正在校验…"
                            Task {
                                defer{busy=false}
                                do {
                                    let info=try await Task.detached(priority:.utility){try Archive.backupReport(url)}.value
                                    notice=info
                                }catch{notice="校验失败 · "+error.localizedDescription}
                            }
                        }
                        Button("预览与恢复"){store.previewRestore(url);refresh()}
                    }.padding(.vertical,7)
                }.onAppear{refresh()}
            }
            HStack{
                if busy {ProgressView().controlSize(.small)}
                Text(notice).foregroundStyle(.secondary)
                Spacer()
            }.padding()
        }.disabled(busy)
    }
    func refresh(){
        let dir=Storage.root.appending(path:"Backups")
        files=((try? FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)) ?? []).filter{$0.pathExtension=="json"}.sorted{$0.lastPathComponent>$1.lastPathComponent}
    }
    func prepare(_ job:@escaping @Sendable () throws->Batch){
        busy=true;notice="正在读取…"
        let snapshot=store.data
        Task {
            defer{busy=false}
            do{
                let result=try await Task.detached(priority:.userInitiated){try job().unique(snapshot)}.value
                notice="可导入 \(result.rows.count) 项，略过重复 \(result.duplicates) 项，需复核 \(result.warnings) 处。"
                if !result.rows.isEmpty {store.incoming=result}
            } catch {notice=error.localizedDescription}
        }
    }
    func choose(_ ext:String){
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[UTType(filenameExtension:ext) ?? .plainText]
        guard panel.runModal() == .OK,let url=panel.url else{return}
        prepare{
            let raw=try String(contentsOf:url,encoding:.utf8)
            if ext=="csv" {return try Exchange.parseCSV(raw)}
            return ext=="ics" ? Exchange.parseICS(raw):Exchange.parseMD(raw)
        }
    }
    func apple(_ reminders:Bool){
        busy=true;notice="正在读取…"
        Task {
            do{
                let result=try await AppleBridge.shared.read(reminders,from:start,to:end)
                prepare{result}
            } catch {busy=false;notice=error.localizedDescription}
        }
    }
    func export(_ ext:String){
        let panel=NSSavePanel()
        panel.nameFieldStringValue="KongDo-\(Habit.key(Date()))."+ext
        guard panel.runModal() == .OK,let url=panel.url else{return}
        let data=store.data
        busy=true;notice="正在导出…"
        Task {
            defer{busy=false}
            do{
                try await Task.detached(priority:.userInitiated){
                    let out:Data
                    switch ext {
                    case "xlsx":out=try Exchange.excel(data)
                    case "csv":out=Data(Exchange.csv(data).utf8)
                    case "ics":out=Data(Exchange.ics(data).utf8)
                    default:out=Data(Exchange.markdown(data).utf8)
                    }
                    try out.write(to:url,options:.atomic)
                }.value
                notice="已保存 "+url.lastPathComponent
            }catch{notice=error.localizedDescription}
        }
    }
}
struct ImportPreview:View {
    @ObservedObject var store:Store
    let batch:Batch
    @State private var skipped=Set<UUID>()
    @State private var issue=""
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            Text("确认导入").font(.title.bold())
            Text("已按标题、清单、日期或时间略过 \(batch.duplicates) 个重复项。导入前将自动备份。")
            if batch.warnings>0 {Text("有 \(batch.warnings) 处日期、提醒、重复或多日事件无法完整转换。请核对下方结果。").foregroundStyle(.orange)}
            List(batch.rows){r in
                HStack {
                    Toggle("",isOn:Binding(get:{!skipped.contains(r.id)},set:{v in if v {skipped.remove(r.id)}else{skipped.insert(r.id)}})).labelsHidden().toggleStyle(.checkbox)
                    VStack(alignment:.leading){
                        Text(r.task.title).strikethrough(r.task.completed != nil)
                        if !r.task.notes.isEmpty {Text(r.task.notes).font(.caption).foregroundStyle(.secondary).lineLimit(2)}
                    }
                    Spacer()
                    Text(r.list.isEmpty ? "收集箱":r.list)
                    Text(r.task.scheduleText)
                }.padding(.vertical,4)
            }
            Text(issue).foregroundStyle(.orange)
            HStack {
                Button("全选"){skipped=[]}
                Button("全不选"){skipped=Set(batch.rows.map(\.id))}
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("导入 \(batch.rows.count-skipped.count) 项"){
                    do{
                        let result=Batch(rows:batch.rows.filter{!skipped.contains($0.id)}).merged(store.data)
                        let n=result.items.count-store.data.items.count
                        guard n>0 else{issue="所选任务已经存在。";return}
                        try store.database?.backup(store.data,auto:false)
                        store.data=try result.validated()
                        if Storage.ready {dismiss();store.message="已导入 \(n) 项任务。"}
                        else {issue="保存失败，请检查磁盘空间。"}
                    }catch{issue=error.localizedDescription}
                }.disabled(skipped.count==batch.rows.count || store.database==nil)
            }
        }.padding(20).frame(width:760,height:520)
    }
}
