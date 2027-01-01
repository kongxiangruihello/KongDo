import SwiftUI

struct NoteShelves:View {
    let notes:[MarkdownNote]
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
    }
    var body:some View {
        let counts=notes.reduce(into:[String:Int]()){map,note in for key in note.parents {map[key,default:0]+=1}}
        VStack(alignment:.leading,spacing:8){
            Text("笔记本").font(.folio(20)).padding(.horizontal,6)
            row("全部笔记","books.vertical",notes.count,folder.isEmpty && !stars){select("")}
            row("我的收藏","star",notes.filter{$0.favorite==true}.count,stars){select("",true)}
            Divider()
            Text("文件夹").font(.caption.bold()).foregroundStyle(.secondary)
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
    }
}
