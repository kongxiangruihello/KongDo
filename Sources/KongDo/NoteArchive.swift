import SwiftUI

struct NoteRevision:Codable,Identifiable,Equatable {
    var id=UUID()
    let date:Date
    let title:String
    let source:String
    let widths:[String:Double]?
    init(_ note:MarkdownNote){
        date=note.modified;title=note.title;source=note.source;widths=note.pictureWidths
    }
}
extension MarkdownNote {
    mutating func recordChange(from old:MarkdownNote,now:Date=Date(),force:Bool=false){
        var list=old.versions ?? []
        if old.source != source || old.title != title || old.pictureWidths != pictureWidths {
            let elapsed=now.timeIntervalSince(old.checkpointAt ?? .distantPast)
            let removedImage=old.pictures?.keys.contains{old.source.contains("](kongdo-image:"+$0+")") && !source.contains("](kongdo-image:"+$0+")")} ?? false
            if (force || removedImage || elapsed>=60 || list.isEmpty || elapsed<0) && (!old.source.isEmpty || !old.title.isEmpty || force) {
                list.insert(NoteRevision(old),at:0)
                versions=Array(list.prefix(30))
                checkpointAt=now
            }
        }
        let retained=versions ?? []
        pictures=pictures?.filter{key,_ in
            let marker="](kongdo-image:"+key+")"
            return source.contains(marker) || retained.contains{$0.source.contains(marker)}
        }
        pictureWidths=pictureWidths?.filter{source.contains("](kongdo-image:"+$0.key+")")}
        modified=now
    }
    func restoring(_ version:NoteRevision)->Self {
        var copy=self
        copy.title=version.title;copy.source=version.source;copy.pictureWidths=version.widths
        copy.recordChange(from:self,force:true)
        return copy
    }
}
extension Archive {
    var activeNotes:[MarkdownNote]{notesList.filter{$0.deletedAt==nil}}
    var discardedNotes:[MarkdownNote]{notesList.filter{$0.deletedAt != nil}.sorted{($0.deletedAt ?? .distantPast)>($1.deletedAt ?? .distantPast)}}
    mutating func setDiscarded(_ id:UUID,_ deleted:Bool){
        guard let i=notesList.firstIndex(where:{$0.id==id}) else{return}
        markdownNotes?[i].deletedAt=deleted ? Date():nil
    }
}
struct NoteBin:View {
    @ObservedObject var store:Store
    let open:(UUID)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var removing:UUID?
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack{StudyHeading("回收站","TRASH");Spacer();Button("完成"){dismiss()}}
            Text("笔记和历史版本会保留到你手动彻底删除。").foregroundStyle(.secondary)
            List(store.data.discardedNotes){note in
                HStack{
                    VStack(alignment:.leading){
                        Text(note.name).font(.headline).lineLimit(1)
                        Text(note.path+"  "+(note.deletedAt?.formatted() ?? "")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("恢复"){
                        var db=store.data;db.setDiscarded(note.id,false)
                        if store.commit(db){dismiss();open(note.id)}
                    }
                    Button("彻底删除",role:.destructive){removing=note.id}
                }.padding(.vertical,6)
            }.overlay{if store.data.discardedNotes.isEmpty {ContentUnavailableView("回收站为空",systemImage:"trash")}}
        }.padding(22).frame(width:580,height:420)
        .alert("从资料库中删除这篇笔记及历史版本？",isPresented:Binding(get:{removing != nil},set:{if !$0{removing=nil}}),presenting:removing){id in
            Button("取消",role:.cancel){}
            Button("彻底删除",role:.destructive){
                var db=store.data
                db.markdownNotes=db.notesList.filter{$0.id != id || $0.deletedAt==nil}
                store.commit(db)
            }
        }
    }
}

struct RevisionViewer:View {
    let note:MarkdownNote
    let restore:(NoteRevision)->Void
    @State private var selected:UUID?
    @State private var compare=false
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        let list=note.versions ?? []
        let version=list.first{$0.id==selected} ?? list.first
        VStack(alignment:.leading,spacing:14){
            HStack{StudyHeading("历史版本","VERSIONS");Spacer();Button("关闭"){dismiss()}}
            Text("保留最近 30 个版本。恢复标题、正文与配图时，当前内容也会存为一个版本。").foregroundStyle(.secondary)
            if let v=version {
                HStack{
                    List(list,selection:$selected){item in
                        VStack(alignment:.leading){
                            Text(item.date.formatted(date:.numeric,time:.standard))
                            Text("\(item.source.count) 字符").foregroundStyle(.secondary).font(.caption)
                        }.padding(.vertical,5).tag(item.id)
                    }.frame(width:194)
                    VStack(alignment:.leading){
                        Toggle("与当前稿逐行对照",isOn:$compare)
                        Text(v.title).font(.folio(20)).lineLimit(2)
                        ScrollView{
                            Text(verbatim:compare ? NoteWriting.difference(v.title+"\n"+v.source,note.title+"\n"+note.source):v.source).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(12)
                        }.studySurface()
                        Button("恢复此版本"){restore(v);dismiss()}.buttonStyle(.borderedProminent)
                    }
                }
            } else {ContentUnavailableView("尚无历史版本",systemImage:"clock.arrow.circlepath")}
        }.padding(22).frame(width:740,height:490)
    }
}

func noteArchiveChecks()throws {
    let legacy=MarkdownNote(title:"原稿",source:"![插图](kongdo-image:p)",folder:"教学/经学",pictures:["p":Data([3,4])],pictureWidths:["p":65])
    let old=try JSONDecoder().decode(MarkdownNote.self,from:JSONEncoder().encode(legacy))
    precondition(old.deletedAt==nil && old.versions==nil && old.parents==["教学","教学/经学"])
    var edited=old
    edited.source="新版正文";edited.recordChange(from:old)
    var db=Archive();db.putNote(edited);db.setDiscarded(edited.id,true)
    precondition(db.activeNotes.isEmpty && SearchEntry.find("新版正文",in:db).isEmpty)
    var copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(db)).validated()
    precondition(copy.discardedNotes.count==1)
    copy.setDiscarded(old.id,false)
    let n=copy.activeNotes[0]
    let recovered=n.restoring(n.versions![0])
    precondition(recovered.source==old.source && recovered.pictures==old.pictures && recovered.pictureWidths==old.pictureWidths)
    precondition(recovered.versions?.first?.source=="新版正文")
    var current=recovered
    for i in 0..<35 {
        let previous=current
        current.source="版本 \(i)"
        current.recordChange(from:previous,force:true)
    }
    precondition(current.versions?.count==30 && current.pictures?.isEmpty==true)
    print("Notebook archive passed: legacy, bin, search, restore, images, history retention")
}
