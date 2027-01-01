import SwiftUI
import UniformTypeIdentifiers

struct MarkdownNote:Identifiable,Equatable,Codable {
    var id=UUID()
    var title=""
    var source=""
    var modified=Date()
    var pinned=false
    var folder:String?
    var tags:String?
    var favorite:Bool?
    var related:[UUID]?
    var pictures:[String:Data]?
    var pictureWidths:[String:Double]?
    var deletedAt:Date?
    var versions:[NoteRevision]?
    var checkpointAt:Date?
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
    let offset:Int
    static func parse(_ source:String)->[Self]{
        var result=[Self](),code=[String]()
        var fence:String?
        var offset=0,skip=0
        func add(_ style:String,_ content:String){
            result.append(Self(id:result.count,style:style,content:content,offset:offset))
        }
        let lines=(source as NSString).components(separatedBy:"\n")
        for (index,line) in lines.enumerated() {
            defer{offset+=line.utf16.count+1}
            if index<skip {continue}
            let text=line.trimmingCharacters(in:.whitespacesAndNewlines)
            if let marker=fence {
                if text.hasPrefix(marker){add("code",code.joined(separator:"\n"));code=[];fence=nil}
                else {code.append(line)}
            } else if text.hasPrefix("~~~") || text.hasPrefix("```") {
                fence=String(text.prefix(3))
            } else if MarkdownNote.imageKey(text) != nil {add("image",text)}
            else if text.hasPrefix("|"),index+1<lines.count,lines[index+1].trimmingCharacters(in:.whitespacesAndNewlines).hasPrefix("|"),lines[index+1].contains("---"),lines[index+1].allSatisfy({$0.isWhitespace || "|-:".contains($0)}) {
                skip=index+2
                while skip<lines.count,lines[skip].trimmingCharacters(in:.whitespaces).hasPrefix("|"){
                    skip+=1
                }
                var raw=lines[index..<skip].joined(separator:"\n")
                if raw.hasSuffix("\r"){raw.removeLast()}
                add("table",raw)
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
    @AppStorage("notes.family") var family="系统字体"
    @AppStorage("notes.size") var size=16.0
    @AppStorage("notes.line") var spacing=6.0
    @AppStorage("notes.gap") var gap=4.0
    let source:String
    let pictures:[String:Data]
    @Binding var widths:[String:Double]?
    let replaceTable:(MarkdownBlock,String)->Void
    let target:Int?
    let visit:(UUID)->Void
    private func inline(_ text:String)->Text {
        let options=AttributedString.MarkdownParsingOptions(interpretedSyntax:.inlineOnlyPreservingWhitespace)
        let linked=NoteWriting.plain(text.replacingOccurrences(of:"\\[\\[([A-Fa-f0-9-]{36})\\|([^\\]]+)\\]\\]",with:"[$2](kongnote://$1)",options:.regularExpression))
        return Text((try? AttributedString(markdown:linked,options:options)) ?? AttributedString(text))
    }
    @ViewBuilder private func render(_ block:MarkdownBlock)->some View {
        let style=block.style
        if style=="image",let key=MarkdownNote.imageKey(block.content),let data=pictures[key],let image=NSImage(data:data) {
            NoteImageView(image:image,percent:Binding(get:{min(100,max(20,widths?[key] ?? 100))},set:{value in
                var map=widths ?? [:];map[key]=value;widths=map
            }))
        } else if style=="table" {
            NoteTableView(block:block,replace:{replaceTable(block,$0)},inline:inline)
        } else if style=="code" {
            Text(verbatim:block.content).font(.system(.body,design:.monospaced)).padding(12)
                .frame(maxWidth:.infinity,alignment:.leading).background(Color.secondary.opacity(0.09),in:RoundedRectangle(cornerRadius:8))
        } else if style=="rule" {Divider()}
        else if style=="gap" {Color.clear.frame(height:3)}
        else if style.hasPrefix("#") {
            inline(block.content).font(.folio(max(size,size+15-Double(style.count)*2))).padding(.top,5)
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
        ScrollViewReader{proxy in
        ScrollView{
            LazyVStack(alignment:.leading,spacing:gap+3){
                ForEach(MarkdownBlock.parse(source)){block in render(block)}
            }.font(Font(NoteType(family:family,size:size).font)).lineSpacing(spacing).textSelection(.enabled).padding(18)
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .onChange(of:target){if let target {proxy.scrollTo(target,anchor:.top)}}
        }
        .environment(\.openURL,OpenURLAction{url in
            if url.scheme=="kongnote",let id=UUID(uuidString:url.host ?? "") {visit(id);return .handled}
            return ["https","http","mailto"].contains(url.scheme?.lowercased() ?? "") ? .systemAction:.discarded
        })
    }
}

struct MarkdownDesk:View {
    @ObservedObject var store:Store
    @AppStorage("noteDisplay") private var display=0
    @State private var selected:UUID?
    @State private var query=""
    @State private var folder=""
    @State private var tag=""
    @State private var stars=false
    @State private var bin=false
    @AppStorage("noteTree") private var tree=true
    private func visit(_ id:UUID){
        guard store.data.activeNotes.contains(where:{$0.id==id}) else{store.message="关联笔记已不存在";return}
        folder="";tag="";stars=false;query="";selected=id
    }
    private var filters:some View {
        let all=store.data.activeNotes
        return HStack{
            if !tree {Menu{
                Button("全部文件夹"){folder=""}
                ForEach(Set(all.flatMap(\.parents)).sorted(),id:\.self){f in Button(f){folder=f}}
            }label:{Text(folder.isEmpty ? "文件夹":folder).lineLimit(1)}}
            Menu{
                Button("全部标签"){tag=""}
                ForEach(Set(all.flatMap(\.keywords)).sorted(),id:\.self){t in Button(t){tag=t}}
            }label:{Text(tag.isEmpty ? "标签":tag).lineLimit(1)}
            if !tree {Button{bin=true}label:{Image(systemName:"trash")}.help("回收站")}
            Button{stars.toggle()}label:{Image(systemName:stars ? "star.fill":"star")}.help("只看收藏")
        }
    }
    @State private var deleting:MarkdownNote?
    private var rows:[MarkdownNote]{
        store.data.activeNotes.filter{n in
            (!stars || n.favorite==true) && (folder.isEmpty || n.parents.contains(folder)) && (tag.isEmpty || n.keywords.contains(tag)) &&
            (query.isEmpty || n.name.localizedStandardContains(query) || n.searchable.localizedStandardContains(query))
        }
            .sorted{a,b in a.pinned==b.pinned ? a.modified>b.modified:a.pinned}
    }
    private func add(_ note:MarkdownNote){
        var db=store.data
        var note=note
        note.unpack()
        note.folder=folder;note.tags=tag;note.favorite=stars
        db.putNote(note)
        if store.commit(db){if note.source.isEmpty {display=3};query="";selected=note.id}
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
        let active=selected.flatMap{id in store.data.activeNotes.first{$0.id==id}} ?? list.first
        HSplitView{
            if !store.noteRoom {
            if tree {
                NoteShelves(store:store,folder:$folder,stars:$stars,tag:$tag,trash:{bin=true})
            }
            VStack(alignment:.leading,spacing:12){
                HStack{
                    Button{tree.toggle()}label:{Image(systemName:"sidebar.left")}.buttonStyle(.plain).help("显示或隐藏文件夹")
                    Text("笔记").font(.folio(23))
                    Spacer()
                    Button{load()}label:{Image(systemName:"square.and.arrow.down")}.help("导入 Markdown 副本")
                    Button{add(MarkdownNote())}label:{Image(systemName:"plus")}.buttonStyle(.borderedProminent).help("新建笔记")
                }
                TextField("搜索标题、正文、标签",text:$query)
                filters
                HStack{
                    Text(folder.isEmpty ? (stars ? "我的收藏":"全部笔记"):folder).lineLimit(1).truncationMode(.head)
                    Spacer()
                    Text("\(list.count) 篇").monospacedDigit()
                }.font(.caption).foregroundStyle(.secondary)
                List(list,selection:$selected){note in
                    VStack(alignment:.leading,spacing:5){
                        HStack{
                            if note.favorite==true {Image(systemName:"star.fill").foregroundStyle(.orange)}
                            if note.pinned {Image(systemName:"pin.fill").foregroundStyle(.orange)}
                            Text(note.name).font(.headline).lineLimit(1)
                        }
                        Text(String(note.source.prefix(90)).replacingOccurrences(of:"!\\[[^\\]]*\\]\\(kongdo-image:[^)]+\\)",with:"〔图片〕",options:.regularExpression)).lineLimit(2).foregroundStyle(.secondary)
                        if !note.path.isEmpty {Text(note.path).font(.caption).lineLimit(1)}
                        Text(note.modified.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical,9).tag(note.id).draggable("KongDoNote:"+note.id.uuidString)
                    .contextMenu{
                        Button(note.pinned ? "取消置顶":"置顶"){
                            var copy=note;copy.pinned.toggle();store.data.putNote(copy)
                        }
                        Button("删除笔记",role:.destructive){deleting=note}
                    }
                }.scrollContentBackground(.hidden)
            }.padding(12).frame(minWidth:222,idealWidth:248,maxWidth:340)
            }
            if let active {
                MarkdownLeaf(store:store,note:active,visit:visit).id(active.id)
            } else {
                ContentUnavailableView{
                    Label("暂无笔记",systemImage:"note.text")
                } description:{Text("可直接撰写或导入 Markdown 文档。")} actions:{
                    Button("新建笔记"){add(MarkdownNote())}
                    Button("导入 Markdown"){load()}
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
        .onChange(of:[query,folder,tag,String(stars)]){
            if !list.contains(where:{$0.id==selected}) {selected=list.first?.id}
        }
        .onAppear{if selected==nil {selected=list.first?.id}}
        .onChange(of:store.searchTarget,initial:true){
            if let id=store.searchTarget,store.data.activeNotes.contains(where:{$0.id==id}){visit(id);store.searchTarget=nil}
        }
        .sheet(isPresented:$bin){NoteBin(store:store,open:visit)}
        .alert("移到回收站？",isPresented:Binding(get:{deleting != nil},set:{if !$0{deleting=nil}}),presenting:deleting){note in
            Button("取消",role:.cancel){}
            Button("移到回收站",role:.destructive){
                var db=store.data;db.setDiscarded(note.id,true)
                if store.commit(db),selected==note.id {selected=nil}
            }
        }message:{note in Text(note.name+" · 可从回收站恢复")}
    }
}
struct MarkdownLeaf:View {
    @ObservedObject var store:Store
    let note:MarkdownNote
    @State private var draft:MarkdownNote
    @State private var base:MarkdownNote
    @AppStorage("noteDisplay") private var mode=0
    @State private var failed=false
    let visit:(UUID)->Void
    @StateObject private var cursor=NoteCursor()
    @State private var relations=false
    @State private var finding=false
    @State private var versionSheet=false
    @State private var settings=false
    @State private var converting=false
    @State private var citing=false
    @AppStorage("notes.family") private var family="系统字体"
    @AppStorage("notes.size") private var size=16.0
    @AppStorage("notes.line") private var spacing=6.0
    @AppStorage("notes.gap") private var gap=4.0
    @State private var target:Int?
    init(store:Store,note:MarkdownNote,visit:@escaping(UUID)->Void){
        self.visit=visit
        self.store=store;self.note=note
        _draft=State(initialValue:note);_base=State(initialValue:note)
    }
    private var dirty:Bool {draft != base}
    private func save(){
        guard dirty else{return}
        var db=store.data
        guard var row=db.notesList.first(where:{$0.id==draft.id}) else{return}
        var expected=base
        if expected.folder != row.folder && draft.folder==expected.folder {expected.folder=row.folder}
        expected.pinned=row.pinned;expected.deletedAt=row.deletedAt
        if row != expected {
            row=draft;row.id=UUID();row.title=draft.name+" · 本地副本"
            store.message="笔记已在其他位置更新，编辑内容另存为本地副本。"
        } else {row=draft;if draft.folder==base.folder {row.folder=expected.folder};row.pinned=expected.pinned;row.deletedAt=expected.deletedAt}
        row.recordChange(from:expected)
        db.putNote(row)
        if store.commit(db){failed=false;base=row.id==note.id ? row:note;draft=base}
        else {failed=true}
    }
    private func convert(_ block:MarkdownBlock,_ phase:UUID?){
        var db=store.data
        guard !dirty,let task=db.promote(base,block,phase:phase),let updated=db.activeNotes.first(where:{$0.id==base.id}) else{
            store.message="笔记或项目已变化，请重新选择待办。";return
        }
        if store.commit(db){
            draft=updated;base=updated
            store.feedback("已创建任务 · "+task.title)
        }
    }
    private func recover(_ version:NoteRevision){
        var db=store.data
        guard !dirty,db.notesList.first(where:{$0.id==base.id})==base else{
            store.message="笔记已变化，请重新打开历史版本。";return
        }
        let restored=base.restoring(version)
        db.putNote(restored)
        if store.commit(db){base=restored;draft=restored;store.feedback("已恢复历史版本")}
    }
    private func insert(_ text:String){
        relations=false
        if mode==2 {draft.source+="\n"+text;mode=1}
        else {cursor.insert(text)}
    }
    private func replaceTable(_ block:MarkdownBlock,_ markdown:String){
        guard let change=block.edit(in:draft.source,markdown) else{
            store.message="表格位置已改变，请重新打开表格。";return
        }
        if mode != 2,let view=cursor.view,view.string==draft.source {
            view.insertText(markdown,replacementRange:change.range)
        } else {draft.source=change.source}
    }
    private func photo(){
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.png,.jpeg,.heic]
        guard panel.runModal() == .OK,let url=panel.url else{return}
        guard let image=NSImage(contentsOf:url) else{store.message="无法读取图片";return}
        accept(image)
    }
    private func accept(_ image:NSImage){
        guard let raw=image.tiffRepresentation,
              let bitmap=NSBitmapImageRep(data:raw),let bytes=bitmap.representation(using:.png,properties:[:]) else{
            store.message="无法读取图片";return
        }
        let key=UUID().uuidString
        if draft.pictures==nil {draft.pictures=[:]}
        draft.pictures?[key]=bytes
        insert("\n![图片](kongdo-image:"+key+")\n");if mode==0 {mode=1}
    }
    private var findButton:some View {
        Button{
            if mode==2 {mode=1}
            finding.toggle()
        }label:{Image(systemName:"magnifyingglass")}.keyboardShortcut("f").help("查找与替换 ⌘F")
    }
    private var tools:some View {
        HStack{
            Button{draft.favorite = !(draft.favorite ?? false)}label:{Image(systemName:draft.favorite==true ? "star.fill":"star")}.help("收藏笔记")
            Button("整理与关联"){relations=true}.popover(isPresented:$relations){
                NoteRelations(store:store,draft:$draft,insert:insert,visit:{id in relations=false;save();visit(id)})
            }
            Menu("目录"){
                let headings=MarkdownBlock.parse(draft.source).filter{$0.style.hasPrefix("#")}
                if headings.isEmpty {Text("用 # 加空格创建标题")}
                ForEach(headings){h in
                    Button(String(repeating:"　",count:h.style.count-2)+h.content){
                        cursor.jump(h.offset);target=h.id
                    }
                }
            }.fixedSize()
            Button{save();if !failed {converting=true}}label:{Image(systemName:"checklist")}.help("待办转任务与关联任务")
                .popover(isPresented:$converting){NoteToTask(store:store,note:base,convert:convert)}
            Button{photo()}label:{Image(systemName:"photo")}.help("插入图片")
            Button{insert("\n"+MarkdownNote.table+"\n");if mode==0 {mode=1}}label:{Image(systemName:"tablecells")}.help("插入表格")
            Spacer()
            Button("沉浸写作"){mode=3;store.noteRoom=true}
        }
    }
    var body:some View {
        VStack(spacing:12){
            HStack{
                TextField("笔记标题",text:$draft.title).textFieldStyle(.plain).font(.folio(22))
                if store.noteRoom {findButton;Button("退出沉浸"){store.noteRoom=false}.keyboardShortcut(.cancelAction)}
                else {
                Picker("视图",selection:$mode){
                    Text("即时").tag(3)
                    Text("编辑").tag(0);Text("分栏").tag(1);Text("预览").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width:230)
                JournalExport(store:store,name:draft.name.replacingOccurrences(of:"/",with:"-"),text:draft.source,markdown:draft)
                }
            }
            if !store.noteRoom {
                tools
                HStack{
                    if mode != 2 {NoteFormatBar(cursor:cursor)}
                    Spacer()
                    Button{citing=true}label:{Image(systemName:"quote.opening")}.help("脚注、引文与参考文献").popover(isPresented:$citing){
                        NoteCitations{value,kind in
                            let end=NSRange(location:draft.source.utf16.count,length:0)
                            let range=mode==2 ? end:(cursor.view?.selectedRange() ?? end)
                            let updated=NoteWriting.annotation(draft.source,value,kind,range)
                            if mode != 2,let view=cursor.view {
                                view.insertText(updated,replacementRange:NSRange(location:0,length:view.string.utf16.count))
                                cursor.jump(min(NSMaxRange(range),updated.utf16.count))
                            }else{draft.source=updated}
                        }
                    }
                    Button{settings=true}label:{Image(systemName:"textformat.size")}.help("正文排版").popover(isPresented:$settings){NoteTypePicker()}
                    Button{save();if !failed {versionSheet=true}}label:{Image(systemName:"clock.arrow.circlepath")}.help("历史版本")
                    findButton
                }
            }
            if finding && mode != 2 {NoteSearchBar(cursor:cursor,source:draft.source,showing:$finding)}
            HStack(spacing:0){
                if mode != 2 {
                    LiveMarkdownEditor(text:$draft.source,live:mode==3,cursor:cursor,typography:NoteType(family:family,size:size,spacing:spacing,gap:gap),images:draft.pictures ?? [:],scales:$draft.pictureWidths,receive:accept,tableChange:replaceTable).frame(maxWidth:.infinity)
                }
                if mode==1 {Divider()}
                if mode==1 || mode==2 {MarkdownPreview(source:draft.source,pictures:draft.pictures ?? [:],widths:$draft.pictureWidths,replaceTable:replaceTable,target:target,visit:visit)}
            }.studySurface()
            HStack{
                let words=NoteWriting.count(draft.source)
                Text("\(words) 字 · 约 \((words+299)/300) 分钟").help("中文按字、外文按词，按每分钟 300 字估算")
                Spacer()
                Text(failed ? "保存失败":dirty ? "等待自动保存":"已保存 "+base.modified.formatted(date:.omitted,time:.standard))
                Button("保存"){save()}.keyboardShortcut("s").disabled(!dirty)
            }.foregroundStyle(.secondary)
        }.padding(20).frame(minWidth:520,maxWidth:store.noteRoom ? 840:.infinity,maxHeight:.infinity)
        .sheet(isPresented:$versionSheet){RevisionViewer(note:base,restore:recover)}
        .task(id:draft){
            guard dirty else{return}
            try? await Task.sleep(for:.milliseconds(450))
            if !Task.isCancelled {save()}
        }
        .onChange(of:mode){if mode==2 {finding=false}}
        .onChange(of:note){if !dirty {draft=note;base=note}}
        .onDisappear{save()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)){_ in save()}
    }
}

func notebookChecks()throws{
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
    var next=MarkdownNote(title:"提纲",source:"[[\(note.id.uuidString)|读书记录]]",folder:"教学/课程",tags:"读书，札记",favorite:true,related:[UUID()])
    precondition(next.parents==["教学","教学/课程"] && next.keywords==["读书","札记"] && next.refers(to:note))
    next.pictures=["abc":Data([1,2,3])]
    next.source+="\n![图](kongdo-image:abc)\n"+MarkdownNote.table
    var imported=MarkdownNote(source:next.portable)
    imported.unpack()
    precondition(imported.pictures?.values.first==Data([1,2,3]))
    precondition(MarkdownBlock.parse(imported.source).map(\.style)==["body","image","table"])
    library.putNote(next)
    let copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(library)).validated()
    precondition(copy.notesList.first==next && SearchEntry.find("札记",in:copy).first?.id==next.id)
    precondition(Module.landing("倒计时") == .anniversary && Module.anniversary.shortcut=="4")
    precondition(ClockKind.allCases.contains(.down))
    try noteArchiveChecks()
    try deskLinkChecks()
    try noteActionChecks()
    try writingChecks()
    print("Notebook checks passed: Markdown, UTF-8, archive, search, merge, folders, tags, links, images, tables and anniversary routing")
}
