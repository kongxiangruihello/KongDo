import SwiftUI
import UniformTypeIdentifiers

struct MarkdownNote:Identifiable,Equatable,Codable {
    var id=UUID()
    var title=""
    var source=""
    var modified=Date()
    var pinned=false
    var name:String {
        let key=title.trimmingCharacters(in:.whitespacesAndNewlines)
        return key.isEmpty ? "未命名笔记":key
    }
}
extension Archive {
    var notesList:[MarkdownNote]{markdownNotes ?? []}
    mutating func putNote(_ note:MarkdownNote){
        if let i=notesList.firstIndex(where:{$0.id==note.id}) {markdownNotes?[i]=note}
        else {markdownNotes=[note]+notesList}
    }
}

struct MarkdownBlock:Identifiable {
    let id:Int
    let style:String
    let content:String
    static func parse(_ source:String)->[Self]{
        var result=[Self](),code=[String]()
        var fence:String?
        func add(_ style:String,_ content:String){
            result.append(Self(id:result.count,style:style,content:content))
        }
        for line in source.replacingOccurrences(of:"\r\n",with:"\n").components(separatedBy:"\n") {
            let text=line.trimmingCharacters(in:.whitespacesAndNewlines)
            if let marker=fence {
                if text.hasPrefix(marker){add("code",code.joined(separator:"\n"));code=[];fence=nil}
                else {code.append(line)}
            } else if text.hasPrefix("~~~") || text.hasPrefix("```") {
                fence=String(text.prefix(3))
            } else if text=="---" || text=="***" {add("rule","")}
            else if text.hasPrefix(">") {add("quote",String(text.dropFirst()).trimmingCharacters(in:.whitespaces))}
            else if let marker=["###### ","##### ","#### ","### ","## ","# ","- [ ] ","- [x] ","- [X] ","- ","* ","+ "].first(where:{text.hasPrefix($0)}){
                add(marker,String(text.dropFirst(marker.count)))
            } else if !text.isEmpty {add("body",text)}
            else if result.last?.style != "gap" {add("gap","")}
        }
        if fence != nil {add("code",code.joined(separator:"\n"))}
        return result
    }
}
struct MarkdownPreview:View {
    let source:String
    private func inline(_ text:String)->Text {
        let options=AttributedString.MarkdownParsingOptions(interpretedSyntax:.inlineOnlyPreservingWhitespace)
        return Text((try? AttributedString(markdown:text,options:options)) ?? AttributedString(text))
    }
    @ViewBuilder private func render(_ block:MarkdownBlock)->some View {
        let style=block.style
        if style=="code" {
            Text(verbatim:block.content).font(.system(.body,design:.monospaced)).padding(12)
                .frame(maxWidth:.infinity,alignment:.leading).background(Color.secondary.opacity(0.09),in:RoundedRectangle(cornerRadius:8))
        } else if style=="rule" {Divider()}
        else if style=="gap" {Color.clear.frame(height:3)}
        else if style.hasPrefix("#") {
            inline(block.content).font(.folio(max(16,30-CGFloat(style.count)*2))).padding(.top,5)
        } else if style=="quote" {
            inline(block.content).foregroundStyle(.secondary).padding(.leading,12).overlay(alignment:.leading){Capsule().fill(Color.accentColor).frame(width:3)}
        } else if style=="body" {inline(block.content)}
        else {
            HStack(alignment:.firstTextBaseline){
                Text(style=="- [ ] " ? "☐":style.contains("[") ? "☑":"•").foregroundStyle(Color.accentColor)
                inline(block.content)
            }.padding(.leading,6)
        }
    }
    var body:some View {
        ScrollView{
            LazyVStack(alignment:.leading,spacing:8){
                ForEach(MarkdownBlock.parse(source)){block in render(block)}
            }.font(.body).lineSpacing(5).textSelection(.enabled).padding(18)
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .environment(\.openURL,OpenURLAction{url in
            ["https","http","mailto"].contains(url.scheme?.lowercased() ?? "") ? .systemAction:.discarded
        })
    }
}

struct MarkdownDesk:View {
    @ObservedObject var store:Store
    @AppStorage("noteDisplay") private var display=0
    @State private var selected:UUID?
    @State private var query=""
    @State private var deleting:MarkdownNote?
    private var rows:[MarkdownNote]{
        store.data.notesList.filter{query.isEmpty || $0.name.localizedStandardContains(query) || $0.source.localizedStandardContains(query)}
            .sorted{a,b in a.pinned==b.pinned ? a.modified>b.modified:a.pinned}
    }
    private func add(_ note:MarkdownNote){
        var db=store.data
        db.putNote(note)
        if store.commit(db){if note.source.isEmpty {display=0};query="";selected=note.id}
    }
    private func load(){
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[UTType(filenameExtension:"md") ?? .plainText,UTType(filenameExtension:"markdown") ?? .plainText,.plainText]
        guard panel.runModal() == .OK,let url=panel.url else{return}
        do {add(MarkdownNote(title:url.deletingPathExtension().lastPathComponent,source:try String(contentsOf:url,encoding:.utf8)))}
        catch {store.message="无法读取 UTF-8 笔记 · "+error.localizedDescription}
    }
    var body:some View {
        let list=rows
        let active=selected.flatMap{id in store.data.notesList.first{$0.id==id}} ?? list.first
        HSplitView{
            VStack(alignment:.leading,spacing:12){
                HStack{
                    StudyHeading("笔记","NOTES")
                    Spacer()
                    Button{load()}label:{Image(systemName:"square.and.arrow.down")}.help("导入 Markdown 副本")
                    Button{add(MarkdownNote())}label:{Image(systemName:"plus")}.buttonStyle(.borderedProminent).help("新建笔记")
                }
                TextField("搜索标题或正文",text:$query)
                List(list,selection:$selected){note in
                    VStack(alignment:.leading,spacing:5){
                        HStack{
                            if note.pinned {Image(systemName:"pin.fill").foregroundStyle(.orange)}
                            Text(note.name).font(.headline).lineLimit(1)
                        }
                        Text(String(note.source.prefix(90))).lineLimit(2).foregroundStyle(.secondary)
                        Text(note.modified.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical,6).tag(note.id)
                    .contextMenu{
                        Button(note.pinned ? "取消置顶":"置顶"){
                            var copy=note;copy.pinned.toggle();store.data.putNote(copy)
                        }
                        Button("删除笔记",role:.destructive){deleting=note}
                    }
                }.scrollContentBackground(.hidden)
            }.padding(15).frame(minWidth:235,idealWidth:265,maxWidth:360)
            if let active {
                MarkdownLeaf(store:store,note:active).id(active.id)
            } else {
                ContentUnavailableView{
                    Label("暂无笔记",systemImage:"note.text")
                } description:{Text("可直接撰写或导入 Markdown 文档。")} actions:{
                    Button("新建笔记"){add(MarkdownNote())}
                    Button("导入 Markdown"){load()}
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
        .onChange(of:query){
            if !query.isEmpty,!list.contains(where:{$0.id==selected}) {selected=list.first?.id}
        }
        .onAppear{if selected==nil {selected=list.first?.id}}
        .onChange(of:store.searchTarget,initial:true){
            if let id=store.searchTarget,store.data.notesList.contains(where:{$0.id==id}){query="";selected=id;store.searchTarget=nil}
        }
        .alert("删除这篇笔记？",isPresented:Binding(get:{deleting != nil},set:{if !$0{deleting=nil}}),presenting:deleting){note in
            Button("取消",role:.cancel){}
            Button("删除",role:.destructive){
                var db=store.data;db.markdownNotes=db.notesList.filter{$0.id != note.id}
                if store.commit(db),selected==note.id {selected=nil}
            }
        }message:{note in Text(note.name+" · 可用 ⌥⌘Z 撤销")}
    }
}
struct MarkdownLeaf:View {
    @ObservedObject var store:Store
    let note:MarkdownNote
    @State private var draft:MarkdownNote
    @State private var base:MarkdownNote
    @AppStorage("noteDisplay") private var mode=0
    @State private var failed=false
    init(store:Store,note:MarkdownNote){
        self.store=store;self.note=note
        _draft=State(initialValue:note);_base=State(initialValue:note)
    }
    private var dirty:Bool {draft.source != base.source || draft.title != base.title}
    private func save(){
        guard dirty else{return}
        var db=store.data
        guard var row=db.notesList.first(where:{$0.id==draft.id}) else{return}
        if row.source != base.source || row.title != base.title {
            row=MarkdownNote(title:draft.name+" · 本地副本")
            store.message="笔记已在其他位置更新，编辑内容另存为本地副本。"
        } else {row.title=draft.title}
        row.source=draft.source;row.modified=Date()
        db.putNote(row)
        if store.commit(db){failed=false;base=row.id==note.id ? row:note;draft=base}
        else {failed=true}
    }
    var body:some View {
        VStack(spacing:12){
            HStack{
                TextField("笔记标题",text:$draft.title).textFieldStyle(.plain).font(.folio(22))
                Picker("视图",selection:$mode){
                    Text("编辑").tag(0);Text("分栏").tag(1);Text("预览").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width:192)
                JournalExport(store:store,name:draft.name.replacingOccurrences(of:"/",with:"-"),text:draft.source)
            }
            HStack(spacing:0){
                if mode != 2 {
                    TextEditor(text:$draft.source).font(.system(size:15,design:.monospaced)).lineSpacing(5)
                        .scrollContentBackground(.hidden).padding(12).frame(maxWidth:.infinity)
                }
                if mode==1 {Divider()}
                if mode != 0 {MarkdownPreview(source:draft.source)}
            }.studySurface()
            HStack{
                Text("Markdown · \(draft.source.count) 字符")
                Spacer()
                Text(failed ? "保存失败":dirty ? "待保存":"已保存")
                Button("保存"){save()}.keyboardShortcut("s").disabled(!dirty)
            }.foregroundStyle(.secondary)
        }.padding(20).frame(minWidth:520,maxWidth:.infinity,maxHeight:.infinity)
        .task(id:draft){
            guard dirty else{return}
            try? await Task.sleep(for:.milliseconds(450))
            if !Task.isCancelled {save()}
        }
        .onChange(of:note){if !dirty {draft=note;base=note}}
        .onDisappear{save()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)){_ in save()}
    }
}

func notebookCountdownChecks()throws{
    let body="# 第一章\n\n**写作**\n- [x] 读书\n> 引文\n~~~swift\nlet a = 1\n~~~"
    let note=MarkdownNote(title:"读书记录",source:body)
    let blocks=MarkdownBlock.parse(body)
    precondition(blocks.map(\.style)==["# ","gap","body","- [x] ","quote","code"])
    precondition(blocks.last?.content=="let a = 1")
    let raw=try JournalFile.make(body,"md")
    precondition(String(data:raw,encoding:.utf8)==body)
    var library=Archive();library.putNote(note)
    let saved=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(library)).validated()
    precondition(saved.notesList==[note] && SearchEntry.find("读书 引文",in:saved).first?.target == .notes)
    var local=library,other=library
    local.markdownNotes?[0].source="本地";other.markdownNotes?[0].source="远程"
    var merge=ArchiveMerge()
    let result=try merge.combine(library,local,other)
    precondition(!merge.conflicts.isEmpty && result.notesList.first?.source=="本地")
    let day=Recess.date(20270104)!
    var run=CountdownState()
    run.start(90,title:"讨论",now:day)
    run.toggle(day.addingTimeInterval(30))
    precondition(run.paused==60 && run.remaining(day.addingTimeInterval(100))==60)
    run.toggle(day.addingTimeInterval(100))
    let restored=try JSONDecoder().decode(CountdownState.self,from:JSONEncoder().encode(run))
    precondition(restored.remaining(day.addingTimeInterval(159))==1 && restored.remaining(day.addingTimeInterval(160))==0)
    run.reset()
    precondition(!run.started && run.remaining(day)==90 && CountdownState.label(90061)=="1 天 01:01:01")
    print("Notebook and countdown checks passed: Markdown, UTF-8, archive, search, merge, pause, resume, finish, reset")
}
