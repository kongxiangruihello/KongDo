import SwiftUI
import QuickLook

struct ResourceEditor:View {
    @ObservedObject var store:Store
    let original:ProjectResource
    let existing:Bool
    @State private var value:ProjectResource
    @StateObject private var buffer:NoteBuffer
    @State private var message=""
    @State private var preview:URL?
    @State private var removal=false
    @Environment(\.dismiss) private var dismiss
    init(store:Store,row:ProjectResource){
        self.store=store;original=row
        existing=store.data.libraryRows.contains{$0.id==row.id}
        _value=State(initialValue:row)
        _buffer=StateObject(wrappedValue:NoteBuffer(Todo(title:row.title,notes:row.text,richNote:row.rtf)))
    }
    private var goal:LongGoal? {store.data.objectives.first{$0.id==value.project}}
    private var tasks:[Todo] {goal?.tasks(store.data.items) ?? []}
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack{
                StudyHeading((existing ? "编辑":"新建")+value.kind.rawValue,"PROJECT LIBRARY")
                Spacer()
                Toggle("置顶",isOn:$value.pinned).toggleStyle(.switch)
            }
            HStack{
                TextField("标题或文献题名",text:$value.title)
                TextField("分类（可选）",text:$value.category).frame(width:160)
            }.textFieldStyle(.roundedBorder)
            metadata
            links
            HStack{
                Button("标题"){buffer.heading(true)}
                Button("正文"){buffer.heading(false)}
                Button{buffer.font(.boldFontMask)}label:{Image(systemName:"bold")}.help("粗体")
                Button{buffer.font(.italicFontMask)}label:{Image(systemName:"italic")}.help("斜体")
                Button{buffer.editor.underline(nil)}label:{Image(systemName:"underline")}.help("下划线")
                Button{buffer.bullets()}label:{Image(systemName:"list.bullet")}.help("项目符号")
                Spacer()
                Text("笔记与摘录").foregroundStyle(.secondary)
            }
            NoteTextView(buffer:buffer).frame(minHeight:165,maxHeight:.infinity)
                .background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:9))
            if !message.isEmpty {Text(message).foregroundStyle(.orange).lineLimit(2)}
            HStack{
                if existing {Button("移除资料",role:.destructive){removal=true}}
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){save()}.buttonStyle(.borderedProminent).keyboardShortcut("s",modifiers:.command)
            }
        }.padding(20).frame(width:660,height:590)
        .quickLookPreview($preview)
        .onAppear{
            value.phase=value.currentPhase(tasks)
            if !tasks.contains(where:{$0.id==value.task}){value.task=nil}
            if goal?.phases.contains(where:{$0.id==value.phase}) != true {value.phase=nil}
        }
        .alert("移除「\(original.title)」？",isPresented:$removal){
            Button("取消",role:.cancel){}
            Button("移除",role:.destructive){
                var db=store.data
                guard db.libraryRows.contains(original) else{message="资料已变更，请重新打开。";return}
                db.projectResources=db.libraryRows.filter{$0.id != original.id}
                if store.commit(db){dismiss()}
            }
        }message:{Text("笔记和资料关联将被移除，磁盘原件和本机复制件都会保留。")}
    }
    @ViewBuilder private var metadata:some View {
        if value.kind == .file {
            HStack{
                Text(value.file?.name ?? "").lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("预览"){access(false)}
                Button("打开"){access(true)}
                Button("重新关联…"){
                    let panel=NSOpenPanel()
                    guard panel.runModal() == .OK,let url=panel.url else{return}
                    do {value.file=try MaterialRef.make(url,copy:false,root:store.database?.folder ?? Storage.root);message=""}
                    catch{message=error.localizedDescription}
                }
            }
        }
        if value.kind == .citation {
            HStack{
                TextField("作者或编者",text:$value.author)
                TextField("年份",text:$value.year).frame(width:90)
            }
            HStack{
                TextField("刊名、出版社或馆藏机构",text:$value.source)
                TextField("卷期、页码或档号",text:$value.locator)
            }
        }
        if value.kind == .web || value.kind == .citation {
            HStack{
                TextField(value.kind == .web ? "https://…":"原文网址或 DOI 链接（可选）",text:$value.address)
                Button("打开"){if let url=MaterialRef.website(value.address){NSWorkspace.shared.open(url)}}.disabled(MaterialRef.website(value.address)==nil)
                if value.kind == .citation {
                    Button("复制题录"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(value.citation,forType:.string)}
                }
            }
        }
    }
    private var links:some View {
        HStack{
            Picker("阶段",selection:Binding(get:{value.phase},set:{value.phase=$0;value.task=nil})){
                Text("整个项目").tag(nil as UUID?)
                ForEach(goal?.phases ?? []){Text($0.outlineName).tag(Optional($0.id))}
            }
            Picker("任务",selection:Binding(get:{value.task},set:{id in
                value.task=id
                if let t=tasks.first(where:{$0.id==id}){value.phase=t.phase}
            })){
                Text("不指定").tag(nil as UUID?)
                ForEach(tasks.filter{value.phase==nil || $0.phase==value.phase}){Text($0.title).tag(Optional($0.id))}
            }
        }
    }
    private func access(_ open:Bool){
        guard let url=value.resolvedFile(store.database?.folder ?? Storage.root) else{message="文件已移动或不可用，请重新关联。";return}
        if open {if !NSWorkspace.shared.open(url){message="无法打开文件。"}}
        else {preview=url}
    }
    private func save(){
        var db=store.data
        guard goal != nil,!existing || db.libraryRows.contains(original) else{message="资料已变更，请关闭并重新打开。";return}
        var v=value
        v.title=v.title.trimmingCharacters(in:.whitespacesAndNewlines)
        v.category=v.category.trimmingCharacters(in:.whitespacesAndNewlines)
        v.address=v.address.trimmingCharacters(in:.whitespacesAndNewlines)
        if v.title.isEmpty,v.kind == .web {v.title=MaterialRef.website(v.address)?.host ?? ""}
        guard v.valid else{message="请填写标题，网页地址须为有效的 HTTP 或 HTTPS 链接。";return}
        do {v.rtf=try buffer.encode();v.text=buffer.editor.string}
        catch{message=error.localizedDescription;return}
        v.updated=Date()
        db.putResource(v)
        if store.commit(db){dismiss()}else{message="保存失败，内容仍在编辑器中。"}
    }
}
