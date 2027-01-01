import SwiftUI

enum NoteWriting {
    static func count(_ text:String)->Int{
        let clean=plain(text).replacingOccurrences(of:"!\\[[^\\]]*\\]\\(kongdo-image:[^)]+\\)",with:"",options:.regularExpression)
        let re=try? NSRegularExpression(pattern:"\\p{Han}|[\\p{L}\\p{N}&&[^\\p{Han}]]+")
        return re?.numberOfMatches(in:clean,range:NSRange(clean.startIndex...,in:clean)) ?? 0
    }
    static func plain(_ text:String)->String{
        text.replacingOccurrences(of:"\\[\\[[A-Fa-f0-9-]{36}\\|([^\\]]+)\\]\\]",with:"$1",options:.regularExpression)
            .replacingOccurrences(of:"\\[\\^([0-9]+)\\]",with:"〔$1〕",options:.regularExpression)
    }
    static func annotation(_ text:String,_ value:String,_ kind:Int,_ selection:NSRange)->String{
        let ns=text as NSString
        let range=NSMaxRange(selection)<=ns.length ? selection:NSRange(location:ns.length,length:0)
        if kind==1 {
            let lines=value.components(separatedBy:"\n").map{"> "+$0}.joined(separator:"\n")
            return ns.replacingCharacters(in:range,with:"\n"+lines+"\n")
        }
        if kind==2 {
            let header="## 参考文献"
            let entry="- "+value.replacingOccurrences(of:"\n",with:" ")
            if let r=text.range(of:"\n"+header+"\n",options:.backwards) {
                var result=text;result.insert(contentsOf:entry+"\n",at:r.upperBound);return result
            }
            return text+"\n\n"+header+"\n"+entry+"\n"
        }
        var n=1
        while text.contains("[^\(n)]"){n+=1}
        let mark="[^\(n)]"
        return ns.replacingCharacters(in:NSRange(location:NSMaxRange(range),length:0),with:mark)+"\n\n"+mark+": "+value+"\n"
    }
    static func difference(_ before:String,_ after:String)->String {
        let a=before.components(separatedBy:"\n"),b=after.components(separatedBy:"\n")
        if a==b {return "标题与正文相同"}
        let changes=b.difference(from:a)
        return changes.map{edit in
            switch edit {
            case .remove(let i,let text,_):return "− 旧稿第 \(i+1) 行　"+text
            case .insert(let i,let text,_):return "+ 当前第 \(i+1) 行　"+text
            }
        }.joined(separator:"\n")
    }
}
struct NoteCitations:View {
    @Environment(\.dismiss) private var dismiss
    @State private var kind=0
    @State private var value=""
    let apply:(String,Int)->Void
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            Picker("插入",selection:$kind){Text("脚注").tag(0);Text("引文").tag(1);Text("参考文献").tag(2)}.pickerStyle(.segmented)
            Text(["在光标处自动编号，注释放在文末。","在当前选择处插入块引用。","手动填写作者、题名、出版信息及页码。"][kind]).foregroundStyle(.secondary)
            TextEditor(text:$value).font(.body).frame(height:115)
            HStack{
                Button("取消"){dismiss()}
                Spacer()
                Button("插入"){apply(value.trimmingCharacters(in:.whitespacesAndNewlines),kind);dismiss()}.disabled(value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding().frame(width:390)
    }
}

@MainActor final class NoteInput:NSTextView {
    var receive:((NSImage)->Void)?
    private func picture(_ board:NSPasteboard)->NSImage?{
        if let urls=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL],let url=urls.first,url.isFileURL,
           ["png","jpg","jpeg","heic","tif","tiff","webp"].contains(url.pathExtension.lowercased()){
            return NSImage(contentsOf:url)
        }
        if board.availableType(from:[.png,.tiff]) != nil {return NSImage(pasteboard:board)}
        return nil
    }
    override func paste(_ sender:Any?){
        if let image=picture(.general),let receive {receive(image)}else{super.paste(sender)}
    }
    override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation{
        if picture(sender.draggingPasteboard) != nil {return .copy}
        return super.draggingEntered(sender)
    }
    override func draggingUpdated(_ sender:NSDraggingInfo)->NSDragOperation{
        if sender.draggingPasteboard.availableType(from:[.png,.tiff,.fileURL]) != nil {return .copy}
        return super.draggingUpdated(sender)
    }
    override func performDragOperation(_ sender:NSDraggingInfo)->Bool{
        guard let image=picture(sender.draggingPasteboard),let receive else{return super.performDragOperation(sender)}
        let i=characterIndexForInsertion(at:convert(sender.draggingLocation,from:nil))
        setSelectedRange(NSRange(location:min(i,string.utf16.count),length:0))
        receive(image);return true
    }
}

func writingChecks()throws {
    var db=Archive()
    db.putNote(MarkdownNote(title:"论文",folder:"研究/史料"))
    precondition(db.organize("","空目录"))
    precondition(db.organize("研究","教学/思想史"))
    precondition(db.activeNotes.first?.path=="教学/思想史/史料")
    precondition(!db.organize("教学","教学/循环"))
    let copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(db))
    precondition(copy.directoryPaths.contains("空目录"))
    let annotated=NoteWriting.annotation("正文[^1]","出处",0,NSRange(location:2,length:0))
    precondition(annotated.contains("[^2]: 出处"))
    precondition(NoteWriting.count("史料 study")==3)
    precondition(NoteWriting.difference("甲","乙").contains("乙"))
    print("Notebook writing passed: directories, notes, citations, counts and comparison")
}
