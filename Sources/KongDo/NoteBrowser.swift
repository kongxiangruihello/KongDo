import SwiftUI

struct NoteScope:Equatable {
    var query=""
    var folder=""
    var tag=""
    var favorites=false

    var filtered:Bool {!query.isEmpty || !folder.isEmpty || !tag.isEmpty || favorites}
    func visible(_ notes:[MarkdownNote])->[MarkdownNote]{
        let key=query.trimmingCharacters(in:.whitespacesAndNewlines)
        return notes.filter{n in
            guard n.deletedAt==nil,(!favorites || n.favorite==true),
                  folder.isEmpty || n.parents.contains(folder),
                  tag.isEmpty || n.keywords.contains(tag) else{return false}
            return key.isEmpty || n.name.localizedStandardContains(key) || n.searchable.localizedStandardContains(key)
        }.sorted{a,b in a.pinned==b.pinned ? a.modified>b.modified:a.pinned}
    }
    func prepare(_ input:MarkdownNote)->MarkdownNote{
        var note=input
        note.folder=folder;note.tags=tag;note.favorite=favorites
        return note
    }
}

extension MarkdownNote {
    var listExcerpt:String {
        var text=String(source.prefix(180))
        if text.contains("!["){
            text=text.replacingOccurrences(of:"!\\[[^\\]]*\\]\\(kongdo-image:[^)]+\\)",with:"〔图片〕",options:.regularExpression)
        }
        return NoteWriting.plain(text).split(whereSeparator:{$0.isWhitespace}).joined(separator:" ")
            .replacingOccurrences(of:"^#{1,6} ",with:"",options:.regularExpression)
            .replacingOccurrences(of:"**",with:"")
    }
}

struct NoteSummaryRow:View {
    let note:MarkdownNote
    let folder:String
    var body:some View {
        let excerpt=note.listExcerpt
        return VStack(alignment:.leading,spacing:5){
            HStack(spacing:5){
                if note.pinned {Image(systemName:"pin.fill").foregroundStyle(Color.accentColor).font(.caption)}
                if note.favorite==true {Image(systemName:"star.fill").foregroundStyle(.orange).font(.caption)}
                Text(note.name).font(.headline).lineLimit(1)
            }
            if !excerpt.isEmpty {Text(excerpt).lineLimit(2).foregroundStyle(.secondary).font(.callout)}
            HStack(spacing:6){
                Text(note.modified.formatted(date:.abbreviated,time:.omitted)).fixedSize()
                if !note.path.isEmpty && note.path != folder {
                    Text(note.path).lineLimit(1).truncationMode(.head).help(note.path)
                }
            }.font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical,5).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
    }
}

struct NoteBrowser:View {
    @ObservedObject var store:Store
    @Binding var scope:NoteScope
    @Binding var selected:UUID?
    let list:[MarkdownNote]
    let create:()->Void
    let load:()->Void
    let trash:()->Void
    let remove:(MarkdownNote)->Void
    @State private var expanded=false
    @Environment(\.narrowDesk) private var narrow
    @FocusState private var searching:Bool

    private var header:some View {
        HStack(spacing:9){
            StudyHeading("笔记","NOTES")
            Text("\(list.count)").monospacedDigit().font(.callout).foregroundStyle(.secondary)
            Spacer()
            Menu{
                Button("导入 Markdown…",systemImage:"square.and.arrow.down",action:load)
                Button("回收站",systemImage:"trash",action:trash)
            }label:{Image(systemName:"ellipsis.circle").font(.title3)}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("导入笔记与回收站")
            Button(action:create){Image(systemName:"plus")}.buttonStyle(.borderedProminent)
                .help("新建笔记 · ⌘N").keyboardShortcut("n")
        }
    }
    private var search:some View{
        HStack(spacing:6){
            Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索笔记",text:$scope.query).textFieldStyle(.plain).focused($searching)
                .help("搜索标题、正文、标签或文件夹")
            if !scope.query.isEmpty {
                Button{scope.query="";searching=true}label:{Image(systemName:"xmark.circle.fill")}
                    .buttonStyle(.plain).help("清除搜索")
            }
        }.padding(8).background(Color.secondary.opacity(0.08),in:RoundedRectangle(cornerRadius:8))
    }
    private var filters:some View{
        HStack(spacing:9){
            Button{expanded.toggle()}label:{
                HStack(spacing:5){
                    Image(systemName:expanded ? "chevron.down":"chevron.right").font(.caption2)
                    Image(systemName:expanded ? "folder.fill":"folder")
                    Text(scope.folder.isEmpty ? "全部文件夹":scope.folder).lineLimit(1).truncationMode(.head)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).keyboardShortcut("s",modifiers:[.option,.command])
                .help("展开或收起文件夹 · ⌥⌘S")
            Spacer(minLength:0)
            Menu{
                Button("全部标签"){scope.tag=""}
                Divider()
                ForEach(Set(store.data.activeNotes.flatMap(\.keywords)).sorted(),id:\.self){value in
                    Button(value){scope.tag=value}
                }
            }label:{Image(systemName:scope.tag.isEmpty ? "tag":"tag.fill")}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("按标签筛选")
            Button{scope.favorites.toggle()}label:{
                Image(systemName:scope.favorites ? "star.fill":"star")
                    .foregroundStyle(scope.favorites ? Color.orange:Color.primary)
            }.buttonStyle(.plain).help(scope.favorites ? "取消收藏筛选":"只看收藏")
        }
    }
    private var selectionBar:some View {
        HStack(spacing:5){
            if scope.favorites {Text("收藏")}
            if !scope.tag.isEmpty {Text("#"+scope.tag).lineLimit(1)}
            if scope.tag.isEmpty && !scope.favorites {Text("已筛选")}
            Spacer()
            Button("查看全部"){scope=NoteScope()}.buttonStyle(.borderless)
        }.font(.caption)
    }
    private func move(_ id:UUID,to path:String){
        var db=store.data
        if db.relocateNote(id,to:path) && store.commit(db){
            store.feedback(path.isEmpty ? "已移出文件夹":"已移至 "+path)
        }
    }
    private var results:some View {
        List(list,selection:$selected){note in
            NoteSummaryRow(note:note,folder:scope.folder).tag(note.id)
                .draggable("KongDoNote:"+note.id.uuidString)
                .contextMenu{
                    Button(note.pinned ? "取消置顶":"置顶"){
                        var copy=note;copy.pinned.toggle();store.data.putNote(copy)
                    }
                    if !store.data.directoryPaths.isEmpty {
                        Menu("移动到"){
                            Button("移出文件夹"){move(note.id,to:"")}.disabled(note.path.isEmpty)
                            Divider()
                            ForEach(store.data.directoryPaths.sorted(),id:\.self){path in
                                Button(path){move(note.id,to:path)}.disabled(note.path==path)
                            }
                        }
                    }
                    Button("删除笔记",role:.destructive){remove(note)}
                }
        }.listStyle(.plain).scrollContentBackground(.hidden)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:9){
            header
            search
            filters
            if scope.filtered {selectionBar}
            if expanded {
                NoteShelves(store:store,folder:$scope.folder).frame(height:store.data.directoryPaths.isEmpty ? 76:166)
            }
            Divider()
            results
        }.padding(12).frame(minWidth:234,idealWidth:260,maxWidth:narrow ? 274:335)
    }
}

extension Archive {
    mutating func relocateNote(_ id:UUID,to path:String)->Bool {
        guard path.isEmpty || directoryPaths.contains(path),
              var note=activeNotes.first(where:{$0.id==id}),note.path != path else{return false}
        note.folder=path
        putNote(note)
        return true
    }
}
func noteBrowserChecks(){
    let a=MarkdownNote(title:"讲稿",source:"# 导论\n**思想史**",folder:"教学/讲稿",tags:"备课",favorite:true)
    let b=MarkdownNote(title:"读书",source:"资料",pinned:true,folder:"研究",tags:"史料")
    let c=MarkdownNote(title:"已删除",source:"",deletedAt:Date())
    let notes=[a,b,c]
    var scope=NoteScope()
    precondition(scope.visible(notes)==[b,a])
    scope=NoteScope(query:"思想史",folder:"教学",tag:"备课",favorites:true)
    precondition(scope.visible(notes)==[a] && a.listExcerpt=="导论 思想史")
    scope.query=""
    let created=scope.prepare(MarkdownNote())
    precondition(created.path=="教学" && scope.visible([created])==[created] && created.listExcerpt.isEmpty)
    scope.folder="研究"
    precondition(scope.visible(notes).isEmpty)
    precondition(MarkdownNote(source:"![图](kongdo-image:abc)").listExcerpt=="〔图片〕")
    var db=Archive()
    db.putNote(a);db.putNote(b);db.putNote(c)
    precondition(db.organize("","新建文件夹"))
    precondition(db.relocateNote(a.id,to:"新建文件夹"))
    precondition(!db.relocateNote(c.id,to:"研究") && !db.relocateNote(a.id,to:"不存在"))
    precondition(db.relocateNote(a.id,to:"") && db.activeNotes.first{$0.id==a.id}?.source==a.source)
    print("Note browser passed: folders, tags, favorites, search, new note, trash, image and plain excerpts")
}
