import SwiftUI
import QuickLook

struct ProjectLibrary:View {
    @ObservedObject var store:Store
    let goal:LongGoal
    @Binding var phase:UUID?
    @State private var query=""
    @State private var category=""
    @State private var kind:ResourceKind?
    @State private var order=0
    @State private var editing:ProjectResource?
    @State private var preview:URL?
    @State private var related:Todo?
    @State private var busy=false
    @State private var hover=false
    @State private var notice=""
    private var all:[ProjectResource]{store.data.resourcesFor(goal.id)}
    private var tasks:[Todo]{goal.tasks(store.data.items)}
    private var root:URL {store.database?.folder ?? Storage.root}
    private var categories:[String]{Set(all.map(\.category).filter{!$0.isEmpty}).sorted()}
    private var visible:[ProjectResource] {
        let list=tasks
        let included=Set(goal.phases.filter{$0.id==phase || $0.parentID==phase}.map(\.id))
        return all.filter{r in
            (kind==nil || r.kind==kind) && (category.isEmpty || category==r.category) &&
            (phase==nil || r.currentPhase(list).map{included.contains($0)}==true) && r.matches(query)
        }.sorted{a,b in
            if a.pinned != b.pinned {return a.pinned}
            if order==1 {return a.title.localizedStandardCompare(b.title) == .orderedAscending}
            if order==2 && a.kind != b.kind {return a.kind.rawValue<b.kind.rawValue}
            return a.updated>b.updated
        }
    }
    var body:some View {
        let rows=visible
        let list=tasks
        let attachments=category.isEmpty ? ProjectAttachment.collect(list,goal:goal,phase:phase,query:query,kind:kind):[]

        return VStack(alignment:.leading,spacing:13){
            HStack{
                StudyHeading("项目资料库","LIBRARY")
                Text("\(rows.count) / \(all.count)").foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Button("写笔记",systemImage:"square.and.pencil"){create(.note)}.buttonStyle(.borderedProminent)
                Button("网页",systemImage:"link"){create(.web)}
                Button("参考文献",systemImage:"books.vertical"){create(.citation)}
            }
            dropArea
            filters
            if !notice.isEmpty {Text(notice).foregroundStyle(.orange).textSelection(.enabled)}
            if !attachments.isEmpty {
                DisclosureGroup("任务附件与网页 · "+String(attachments.count)){
                    LazyVStack(spacing:6){
                        ForEach(attachments){entry in
                            HStack{
                                Button{
                                    let r=ProjectResource(project:goal.id,kind:entry.kind,title:entry.ref.name,address:entry.ref.address,file:entry.ref)
                                    access(r,false)
                                }label:{Label(entry.ref.name,systemImage:entry.kind.symbol).lineLimit(1)}.buttonStyle(.link)
                                Spacer()
                                if let p=goal.phases.first(where:{$0.id==entry.task.phase}){
                                    Text(goal.phaseName(p)).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Button(entry.task.title){related=entry.task}.lineLimit(1).help("打开关联任务")
                            }.padding(8)
                        }
                    }
                }
            }
            if rows.isEmpty && attachments.isEmpty {
                ContentUnavailableView(all.isEmpty ? "还没有项目资料":"没有匹配的资料",systemImage:"tray",description:Text(all.isEmpty ? "拖入文件，或新建笔记、网页与参考文献。":"请检查关键词、分类或阶段筛选。"))
            } else {
                LazyVStack(spacing:7){
                    ForEach(rows){r in card(r,list)}
                }
            }
            Text("拖入文件会关联原件。云盘同步和 JSON 备份包含笔记、题录及文件引用，不含文件本身。迁移本机复制件请另存 Attachments 文件夹。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onChange(of:categories){if !categories.contains(category){category=""}}
        .onChange(of:goal.phases){if !goal.phases.contains(where:{$0.id==phase}){phase=nil}}
        .sheet(item:$editing){ResourceEditor(store:store,row:$0)}
        .sheet(item:$related){TaskSheet(store:store,original:$0)}
        .quickLookPreview($preview)
    }
    private var filters:some View {
        VStack(spacing:10){
            HStack{
                TextField("搜索标题、正文、作者、出处或网址",text:$query).textFieldStyle(.roundedBorder)
                Picker("排序",selection:$order){
                    Text("最近修改").tag(0);Text("标题顺序").tag(1);Text("资料类型").tag(2)
                }.frame(width:150)
                Button("重置"){kind=nil;query="";category="";phase=nil;notice=""}
            }
            HStack{
                Picker("类型",selection:$kind){
                    Text("所有类型").tag(nil as ResourceKind?)
                    ForEach(ResourceKind.allCases,id:\.self){Text($0.rawValue).tag(Optional($0))}
                }
                Picker("分类",selection:$category){
                    Text("所有分类").tag("")
                    ForEach(categories,id:\.self){Text($0).tag($0)}
                }
                Picker("阶段",selection:$phase){
                    Text("所有阶段").tag(nil as UUID?)
                    ForEach(goal.phases){Text($0.outlineName).tag(Optional($0.id))}
                }
            }
        }
    }
    private var dropArea:some View {
        HStack(spacing:12){
            Image(systemName:"tray.and.arrow.down").font(.title2).foregroundStyle(goal.projectColor)
            Text("拖入 PDF、办公文档、图片或文本").lineLimit(2)
            Spacer()
            if busy {ProgressView().controlSize(.small)}
            Button("关联原件…"){choose(false)}
            Button("复制到本机库…"){choose(true)}
        }.padding(14).disabled(busy)
            .background(goal.projectColor.opacity(hover ? 0.18:0.06),in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).stroke(goal.projectColor.opacity(0.45),style:StrokeStyle(lineWidth:1,dash:[5,4])))
            .dropDestination(for:URL.self){urls,_ in
                guard !busy,!urls.isEmpty,urls.allSatisfy({$0.isFileURL}) else{return false}
                add(urls,false);return true
            } isTargeted:{hover=$0}
    }
    private func card(_ row:ProjectResource,_ list:[Todo])->some View {
        let t=list.first{$0.id==row.task}
        let stage=goal.phases.first{$0.id==row.currentPhase(list)}
        let caption=[row.kind.rawValue,row.category,stage.map{goal.phaseName($0)} ?? "",row.kind == .file ? (row.file?.managed==true ? "本机复制件":"原件"):""].filter{!$0.isEmpty}.joined(separator:" · ")
        return HStack(spacing:12){
            Image(systemName:row.kind.symbol).font(.title2).foregroundStyle(goal.projectColor).frame(width:34)
            VStack(alignment:.leading,spacing:4){
                Button{editing=row}label:{Text(row.title).font(.headline).lineLimit(2)}.buttonStyle(.plain)
                Text(caption).foregroundStyle(.secondary).font(.caption)
                if row.kind == .citation {Text(row.citation).lineLimit(2).textSelection(.enabled)}
                else if !row.text.isEmpty {Text(row.text).lineLimit(2).foregroundStyle(.secondary)}
                else if !row.address.isEmpty {Text(row.address).foregroundStyle(.secondary).lineLimit(1)}
                if let t {Button{related=t}label:{Label(t.title,systemImage:"checklist").lineLimit(1)}.buttonStyle(.link)}
            }.frame(maxWidth:.infinity,alignment:.leading)
            if row.kind == .file {Button("预览"){access(row,true)}}
            if row.kind == .file || !row.address.isEmpty {Button("打开"){access(row,false)}}
            Button{editing=row}label:{Image(systemName:"square.and.pencil")}.help("编辑、关联或移除")
            Button{
                var v=row;v.pinned.toggle();store.data.putResource(v)
            }label:{Image(systemName:row.pinned ? "pin.fill":"pin").foregroundStyle(row.pinned ? Color.orange:Color.secondary)}
            .buttonStyle(.plain).help(row.pinned ? "取消置顶":"置顶")
        }.padding(13).background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:11))
    }
    private func access(_ row:ProjectResource,_ look:Bool){
        notice=""
        guard let url=row.kind == .file ? row.resolvedFile(root):MaterialRef.website(row.address) else{
            notice="文件或网址不可用，请在编辑窗口重新关联。";return
        }
        if look {preview=url}
        else if !NSWorkspace.shared.open(url){notice="打开失败，请检查文件或网址。"}
    }
    private func create(_ type:ResourceKind){
        editing=ProjectResource(project:goal.id,kind:type,phase:phase)
    }
    private func choose(_ copy:Bool){
        let panel=NSOpenPanel()
        panel.allowsMultipleSelection=true
        if panel.runModal() == .OK {add(panel.urls,copy)}
    }
    private func add(_ urls:[URL],_ copy:Bool){
        let folder=root,id=goal.id,stage=phase
        busy=true;notice=""
        Task{
            defer {busy=false}
            let refs=await Task.detached(priority:.userInitiated){
                urls.compactMap{try? MaterialRef.make($0,copy:copy,root:folder)}
            }.value
            var data=store.data
            guard data.objectives.contains(where:{$0.id==id}) else{return}
            let n=data.addProjectFiles(refs,project:id,phase:stage)
            if n>0 {
                guard store.commit(data) else{notice="未能保存资料，请重试。";return}
                kind=nil;category="";query=""
                store.feedback("已添加 \(n) 份资料")
            }
            if n<urls.count {notice="有 \(urls.count-n) 项重复、格式不支持或无法读取。"}
        }
    }
}

struct ProjectAttachment:Identifiable {
    let task:Todo
    let ref:MaterialRef
    let kind:ResourceKind
    var id:String {task.id.uuidString+ref.id.uuidString}
    static func collect(_ tasks:[Todo],goal:LongGoal,phase:UUID?,query:String,kind:ResourceKind?)->[Self] {
        let phases=Set(goal.phases.filter{$0.id==phase || $0.parentID==phase}.map(\.id))
        let words=query.split(whereSeparator:{$0.isWhitespace}).map(String.init)
        var result=[Self]()
        for t in tasks where phase==nil || t.phase.map({phases.contains($0)})==true {
            for ref in t.materials {
                let type:ResourceKind=MaterialRef.website(ref.address)==nil ? .file:.web
                let text=t.title+" "+ref.name+" "+ref.address
                if (kind==nil || kind==type) && words.allSatisfy({text.localizedStandardContains($0)}) {
                    result.append(Self(task:t,ref:ref,kind:type))
                }
            }
        }
        return result
    }
}
