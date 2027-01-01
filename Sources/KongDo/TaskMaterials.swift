import SwiftUI
import UniformTypeIdentifiers

struct TaskMaterials:View {
    @Binding var task:Todo
    @ObservedObject var store:Store
    @State private var website=""
    @State private var caption=""
    @State private var notice=""
    @State private var busy=false
    @State private var hover=false
    @State private var confirm:MaterialRef?
    @State private var projectRow:ProjectResource?
    var body:some View {
        ScrollView{
            VStack(alignment:.leading,spacing:14){
                VStack(spacing:10){
                    Image(systemName:"doc.on.doc").font(.title2).foregroundStyle(Color.accentColor)
                    Text("拖入文档或图片，关联原件").font(.callout)
                    HStack{
                        Button("关联文件…"){choose(false)}
                        Button("复制到本机库…"){choose(true)}
                    }
                    if busy {ProgressView().controlSize(.small)}
                }.padding(14).frame(maxWidth:.infinity)
                    .background(Color.accentColor.opacity(hover ? 0.17:0.05),in:RoundedRectangle(cornerRadius:10))
                    .overlay(RoundedRectangle(cornerRadius:10).stroke(Color.accentColor.opacity(0.48),style:StrokeStyle(lineWidth:1,dash:[4,4])))
                    .dropDestination(for:URL.self){urls,_ in
                        guard !busy,!urls.isEmpty,urls.allSatisfy({$0.isFileURL}) else{return false}
                        add(urls,false);return true
                    } isTargeted:{hover=$0}
                Text("网页与文献").font(.folio(17))
                TextField("题名或说明（可选）",text:$caption)
                HStack{
                    TextField("https://…",text:$website).onSubmit{addWeb()}
                    Button("添加"){addWeb()}.disabled(website.isEmpty)
                }
                if !notice.isEmpty {Text(notice).font(.caption).foregroundStyle(.orange).textSelection(.enabled)}
                Divider()
                if let project=store.data.objectives.first(where:{$0.phases.contains(where:{$0.id==task.phase})}) {
                    projectLinks(project)
                }
                ForEach(task.materials){r in row(r)}
                Text("移除仅解除关联。复制件保存在本机 Attachments 文件夹，JSON 备份仅含文件引用和网页地址，迁移时需另存该文件夹。").font(.caption).foregroundStyle(.secondary)
                Button("打开附件文件夹"){revealLibrary()}.buttonStyle(.borderless)
            }.padding(14)
        }.disabled(task.trashed)
        .sheet(item:$projectRow){ResourceEditor(store:store,row:$0)}
        .alert("移除这条资料关联？",isPresented:Binding(get:{confirm != nil},set:{if !$0{confirm=nil}}),presenting:confirm){r in
            Button("取消",role:.cancel){}
            Button("移除",role:.destructive){task.resources=task.materials.filter{$0.id != r.id}}
        }message:{r in Text(r.name+" · 原件与本机复制件均保留。")}
    }
    private func projectLinks(_ project:LongGoal)->some View {
        let rows=store.data.resourcesFor(project.id)
        return VStack(alignment:.leading,spacing:8){
            HStack{
                Text("项目资料").font(.folio(17))
                Spacer()
                Menu("关联资料"){
                    Button("新建项目笔记"){projectRow=ProjectResource(project:project.id,kind:.note,phase:task.phase,task:task.id)}
                    ForEach(rows.filter{$0.task==nil}){row in
                        Button(row.title){
                            var v=row;v.phase=task.phase;v.task=task.id
                            store.data.putResource(v)
                        }
                    }
                }.fixedSize()
            }
            ForEach(rows.filter{$0.task==task.id}){row in
                HStack{
                    Button{projectRow=row}label:{Label(row.title,systemImage:row.kind.symbol).lineLimit(2)}.buttonStyle(.link)
                    Spacer()
                    Button{
                        var v=row;v.task=nil;v.phase=task.phase
                        store.data.putResource(v)
                    }label:{Image(systemName:"minus.circle")}.help("解除任务关联，保留项目资料")
                }
            }
            Divider()
        }
    }
    func revealLibrary(){
        guard let dir=store.database?.folder.appending(path:"Attachments") else{return}
        do {try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);NSWorkspace.shared.open(dir)}
        catch{notice=error.localizedDescription}
    }
    func row(_ ref:MaterialRef)->some View{
        let url=ref.location(store.database?.folder ?? Storage.root)
        let web=url?.isFileURL==false
        return VStack(alignment:.leading,spacing:6){
            HStack{
                Image(systemName:web ? "globe":ref.managed ? "doc.fill":"paperclip").foregroundStyle(Color.accentColor)
                Text(ref.name).font(.headline).lineLimit(2).textSelection(.enabled)
                Spacer()
                Button{confirm=ref}label:{Image(systemName:"minus.circle")}.buttonStyle(.plain).help("移除关联")
            }
            Text(web ? (url?.absoluteString ?? ""):(ref.managed ? "本机复制件":"关联原件")+" · "+(url?.path ?? "路径无效"))
                .font(.caption).lineLimit(2).foregroundStyle(.secondary).textSelection(.enabled)
            HStack{
                Button("打开"){open(ref,reveal:false)}
                if !web {
                    Button("定位"){open(ref,reveal:true)}
                    Button("重新关联"){relink(ref)}
                } else if let url {
                    Button("复制网址"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(url.absoluteString,forType:.string)}
                }
            }.controlSize(.small)
        }.padding(10).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:8))
    }
    func open(_ ref:MaterialRef,reveal:Bool){
        notice=""
        guard let url=ref.location(store.database?.folder ?? Storage.root) else{notice="资料地址无效。";return}
        if url.isFileURL {
            let real=url.resolvingSymlinksInPath()
            guard MaterialRef.accepts(real),(try? real.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile)==true else{notice="找不到文件或格式不支持，请重新关联。";return}
            if reveal {NSWorkspace.shared.activateFileViewerSelecting([real]);return}
            if !NSWorkspace.shared.open(real){notice="无法打开文件。"}
        } else if !NSWorkspace.shared.open(url){notice="无法打开网页。"}
    }
    func relink(_ ref:MaterialRef){
        let dialog=NSOpenPanel()
        guard dialog.runModal() == .OK,let url=dialog.url,let root=store.database?.folder else{return}
        do {
            let new=try MaterialRef.make(url,copy:false,root:root)
            task.resources=task.materials.map{$0.id==ref.id ? new:$0}
            notice=""
        } catch {notice=error.localizedDescription}
    }
    func addWeb(){
        guard let url=MaterialRef.website(website) else{notice="请输入有效的 HTTP 或 HTTPS 网址。";return}
        guard !task.materials.contains(where:{$0.address==url.absoluteString}) else{notice="该地址已关联。";return}
        let label=caption.trimmingCharacters(in:.whitespacesAndNewlines)
        task.resources=task.materials+[MaterialRef(name:label.isEmpty ? url.host ?? website:label,address:url.absoluteString)]
        website="";caption="";notice=""
    }
    func choose(_ copy:Bool){
        guard !busy else{return}
        let dialog=NSOpenPanel()
        dialog.allowsMultipleSelection=true
        guard dialog.runModal() == .OK else{return}
        add(dialog.urls,copy)
    }
    func add(_ files:[URL],_ copy:Bool){
        guard let root=store.database?.folder else{return}
        let id=task.id
        busy=true;notice=""
        Task{
            defer{busy=false}
            let refs=await Task.detached(priority:.userInitiated){
                files.compactMap{try? MaterialRef.make($0,copy:copy,root:root)}
            }.value
            var next=store.data
            guard let i=next.items.firstIndex(where:{$0.id==id && !$0.trashed}) else{return}
            var items=next.items[i].materials
            var processed=0
            for ref in refs where ref.managed || !items.contains(where:{$0.address==ref.address}) {
                items.append(ref);processed+=1
            }
            if processed>0 {
                next.items[i].resources=items
                if !store.commit(next){notice="保存失败，请重新关联。";return}
            }
            notice=processed==files.count ? "":"成功 \(processed) 项，另有 \(files.count-processed) 项重复、不支持或无法读取。"
        }
    }
}

struct TaskRelations:View {
    let task:Todo
    @ObservedObject var store:Store
    @State private var query=""
    @State private var showing:Todo?
    func link(_ id:UUID,_ add:Bool){
        var next=store.data
        next.linkTasks(task.id,id,connect:add)
        if store.commit(next){query=""}
    }
    var body:some View {
        let ids=Set(task.connections)
        let linked=store.data.items.filter{ids.contains($0.id) && !$0.trashed}
        let results=store.data.items.lazy.filter{$0.id != task.id && !$0.trashed && !ids.contains($0.id) && $0.title.localizedStandardContains(query)}
        return VStack(alignment:.leading,spacing:10){
            TaskNotebook(store:store,task:task)
            TextField("搜索任务标题以建立双向关联",text:$query)
            List{
                if !query.isEmpty {
                    Section("搜索结果"){
                        ForEach(Array(results.prefix(50))){other in
                            HStack{
                                Text(other.title).lineLimit(2)
                                Spacer()
                                Button("关联"){link(other.id,true)}
                            }
                        }
                    }
                }
                Section("已关联 · \(linked.count)"){
                    ForEach(linked){other in
                        HStack{
                            Button{showing=other}label:{Text(other.title).lineLimit(2).strikethrough(other.completed != nil)}.buttonStyle(.plain)
                            Spacer()
                            Button("解除"){link(other.id,false)}
                        }
                    }
                }
            }.listStyle(.inset)
            Text("关联仅用于互相查阅，不改变前置条件或截止日期。").font(.caption).foregroundStyle(.secondary)
        }.padding(12).disabled(task.trashed)
            .sheet(item:$showing){t in TaskSheet(store:store,original:t)}
    }
}
