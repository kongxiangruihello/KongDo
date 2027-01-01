import SwiftUI

struct NoteShelves:View {
    @ObservedObject var store:Store
    var notes:[MarkdownNote]{store.data.activeNotes}
    @State private var editing=false
    @State private var old=""
    @State private var name=""
    private func prompt(_ path:String,_ rename:Bool){
        old=rename ? path:"";name=rename ? path:(path.isEmpty ? "":path+"/");editing=true
    }
    private func change(_ from:String,_ to:String)->Bool{
        var db=store.data
        guard db.organize(from,to) else{store.message="文件夹名称重复或路径无效。";return false}
        guard store.commit(db) else{return false}
        folded=[];select(to);return true
    }
    private func drop(_ values:[String],_ parent:String)->Bool{
        guard let first=values.first else{return false}
        if first.hasPrefix("KongDoFolder:"){
            let path=String(first.dropFirst(13))
            let destination=(parent.isEmpty ? "":parent+"/")+String(path.split(separator:"/").last ?? "")
            return change(path,destination)
        }
        guard first.hasPrefix("KongDoNote:"),let id=UUID(uuidString:String(first.dropFirst(11))),
              var n=notes.first(where:{$0.id==id}) else{return false}
        var db=store.data
        n.folder=parent;db.putNote(n)
        return store.commit(db)
    }
    @Binding var folder:String
    @Binding var stars:Bool
    @Binding var tag:String
    @State private var folded=Set<String>()
    let trash:()->Void
    private func select(_ path:String,_ favorite:Bool=false){
        folder=path;stars=favorite;tag=""
    }
    private func row(_ name:String,_ icon:String,_ count:Int,_ active:Bool,action:@escaping()->Void)->some View{
        Button(action:action){
            HStack{
                Image(systemName:icon).foregroundStyle(Color.accentColor)
                Text(name).lineLimit(1)
                Spacer(minLength:1)
                Text("\(count)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }.padding(.horizontal,6).padding(.vertical,7).contentShape(Rectangle())
                .background(Color.accentColor.opacity(active ? 0.13:0),in:RoundedRectangle(cornerRadius:7))
        }.buttonStyle(.plain)
    }
    private func branch(_ path:String,_ counts:[String:Int])->some View {
        let parts=path.split(separator:"/")
        let nested=counts.keys.contains{$0.hasPrefix(path+"/")}
        return HStack(spacing:0){
            if nested {
                Button{
                    if folded.contains(path){folded.remove(path)}else{folded.insert(path)}
                }label:{Image(systemName:folded.contains(path) ? "chevron.right":"chevron.down").font(.caption2).frame(width:12,height:20)}
                .buttonStyle(.plain)
            }else{Spacer().frame(width:12)}
            row(String(parts.last ?? ""),"folder",counts[path] ?? 0,folder==path){select(path)}
        }.padding(.leading,CGFloat(min(4,parts.count-1))*10).help(path)
        .contextMenu{
            Button("新建子文件夹"){prompt(path,false)}
            Button("重命名或移动"){prompt(path,true)}
        }
        .draggable("KongDoFolder:"+path)
        .dropDestination(for:String.self){values,_ in drop(values,path)}
    }
    var body:some View {
        let counts=notes.reduce(into:Dictionary(uniqueKeysWithValues:store.data.directoryPaths.map{($0,0)})){map,note in for key in note.parents {map[key,default:0]+=1}}
        VStack(alignment:.leading,spacing:8){
            Text("笔记本").font(.folio(20)).padding(.horizontal,6)
            row("全部笔记","books.vertical",notes.count,folder.isEmpty && !stars){select("")}
                .dropDestination(for:String.self){values,_ in drop(values,"")}
            row("我的收藏","star",notes.filter{$0.favorite==true}.count,stars){select("",true)}
            Divider()
            HStack{
                Text("文件夹").font(.caption.bold()).foregroundStyle(.secondary)
                Spacer()
                Button{prompt("",false)}label:{Image(systemName:"folder.badge.plus")}.buttonStyle(.plain).help("新建文件夹")
            }
            ScrollView{
                LazyVStack(alignment:.leading,spacing:1){
                    if counts.isEmpty {Text("在「整理与关联」中输入文件夹路径，例如 教学/讲稿。").font(.caption).foregroundStyle(.secondary)}
                    ForEach(counts.keys.sorted(),id:\.self){path in
                        if !folded.contains(where:{path.hasPrefix($0+"/")}){branch(path,counts)}
                    }
                }
            }
            Divider()
            Button("回收站",systemImage:"trash",action:trash).buttonStyle(.plain).padding(5)
        }.padding(.horizontal,10).padding(.vertical,22).frame(minWidth:154,idealWidth:175,maxWidth:235)
            .background(Color.accentColor.opacity(0.035))
            .alert(old.isEmpty ? "新建文件夹":"重命名或移动",isPresented:$editing){
                TextField("用 / 分隔层级",text:$name)
                Button("取消",role:.cancel){}
                Button("保存"){_=change(old,MarkdownNote(folder:name).path)}
            }
    }
}

extension Archive {
    var directoryPaths:Set<String>{
        Set((noteDirectories ?? []).flatMap{MarkdownNote(folder:$0).parents}+activeNotes.flatMap(\.parents))
    }
    mutating func organize(_ old:String,_ destination:String)->Bool {
        let paths=directoryPaths
        guard !destination.isEmpty,!paths.contains(destination),old.isEmpty || (paths.contains(old) && !destination.hasPrefix(old+"/")) else{return false}
        func move(_ path:String)->String {
            guard !old.isEmpty,path==old || path.hasPrefix(old+"/") else{return path}
            return destination+String(path.dropFirst(old.count))
        }
        noteDirectories=Set(paths.map(move)).union([destination]).sorted()
        for var n in notesList where move(n.path) != n.path {
            n.folder=move(n.path);putNote(n)
        }
        return true
    }
}
