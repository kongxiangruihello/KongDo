import SwiftUI
import UniformTypeIdentifiers

extension MarkdownNote {
    var path:String {(folder ?? "").split(separator:"/").map{$0.trimmingCharacters(in:.whitespaces)}.filter{!$0.isEmpty}.joined(separator:"/")}
    var parents:[String] {
        let parts=path.split(separator:"/")
        return parts.indices.map{parts[...$0].joined(separator:"/")}
    }
    var keywords:[String] {(tags ?? "").components(separatedBy:CharacterSet(charactersIn:" ,，#、")).filter{!$0.isEmpty}}
    var searchable:String {[path,tags ?? "",source].joined(separator:" ")}
    func refers(to other:MarkdownNote)->Bool {
        source.contains("[["+other.id.uuidString+"|") || source.contains("[["+other.name+"]]")
    }
    static let table="| 项目 | 内容 |\n| --- | --- |\n| 示例 | 说明 |"
    static func imageKey(_ s:String)->String? {
        guard s.hasPrefix("!["),s.hasSuffix(")"),let r=s.range(of:"](kongdo-image:") else{return nil}
        return String(s[r.upperBound...].dropLast())
    }
    var portable:String {
        var result=source
        for (key,bytes) in pictures ?? [:] where result.contains("](kongdo-image:"+key+")") {
            result=result.replacingOccurrences(of:"](kongdo-image:"+key+")",with:"](data:image/png;base64,"+bytes.base64EncodedString()+")")
        }
        return result
    }
    mutating func unpack(){
        guard source.contains("](data:image/png;base64,") else{return}
        source=source.components(separatedBy:"\n").map{line in
            guard line.hasPrefix("!["),line.hasSuffix(")"),let range=line.range(of:"](data:image/png;base64,"),
                  let bytes=Data(base64Encoded:String(line[range.upperBound...].dropLast())) else{return line}
            let id=UUID().uuidString
            if pictures==nil {pictures=[:]}
            pictures?[id]=bytes
            return String(line[..<range.lowerBound])+"](kongdo-image:"+id+")"
        }.joined(separator:"\n")
    }
}
struct NoteRelations:View {
    @ObservedObject var store:Store
    @Binding var draft:MarkdownNote
    let insert:(String)->Void
    let visit:(UUID)->Void
    @State private var search=""
    @State private var kind=0
    @State private var item:Todo?
    private func connect(_ id:UUID,_ title:String)->some View {
        let linked=(draft.related ?? []).contains(id)
        return Button{
            var keys=draft.related ?? []
            if linked {keys.removeAll{$0==id}}else{keys.append(id)}
            draft.related=keys
        }label:{Label(title,systemImage:linked ? "checkmark.circle.fill":"plus.circle")}
    }
    private func matches(_ s:String)->Bool{search.isEmpty || s.localizedStandardContains(search)}
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            TextField("文件夹，例如 教学/论语导读",text:Binding(get:{draft.folder ?? ""},set:{draft.folder=$0}))
            TextField("标签，用逗号分隔",text:Binding(get:{draft.tags ?? ""},set:{draft.tags=$0}))
            Picker("关联",selection:$kind){
                Text("笔记").tag(0);Text("项目").tag(1);Text("课程").tag(2);Text("任务").tag(3)
            }.labelsHidden().pickerStyle(.segmented)
            TextField("搜索关联对象",text:$search)
            List{
                if kind==0 {
                    let others=store.data.activeNotes.filter{$0.id != draft.id && matches($0.name)}
                    Section("链接到"){
                        ForEach(others.filter{draft.refers(to:$0)}){n in Button(n.name){visit(n.id)}}
                    }
                    Section("反向链接"){
                        ForEach(others.filter{$0.refers(to:draft)}){n in Button(n.name){visit(n.id)}}
                    }
                    Section("插入双向链接"){
                        ForEach(others){n in Button(n.name){insert("[["+n.id.uuidString+"|"+n.name+"]]")}}
                    }
                } else if kind==1 {
                    ForEach(store.data.objectives.filter{matches($0.name)}){g in
                        HStack{connect(g.id,g.name);Spacer();Button("打开"){store.searchTarget=g.id;store.module = .goals}}
                    }
                } else {
                    ForEach(store.data.items.filter{!$0.trashed && ($0.termID != nil)==(kind==2) && matches($0.title+" "+$0.subject)}){t in
                        HStack{connect(t.id,t.title);Spacer();Button("打开"){item=t}}
                    }
                }
            }.buttonStyle(.borderless)
        }.padding().frame(width:380,height:440)
        .sheet(item:$item){t in
            if t.termID != nil {CourseFile(store:store,initial:t)} else {TaskSheet(store:store,original:t)}
        }
    }
}
