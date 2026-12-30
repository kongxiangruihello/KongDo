import SwiftUI
import AppKit

@MainActor final class NoteBuffer:ObservableObject {
    let editor=NSTextView()
    init(_ task:Todo){
        editor.isRichText=true
        editor.importsGraphics=false
        editor.allowsUndo=true
        editor.usesFindBar=true
        editor.isAutomaticLinkDetectionEnabled=false
        editor.drawsBackground=false
        editor.textContainerInset=NSSize(width:14,height:14)
        editor.isVerticallyResizable=true
        editor.isHorizontallyResizable=false
        editor.autoresizingMask=[.width]
        editor.textContainer?.widthTracksTextView=true
        editor.minSize=NSSize(width:0,height:1)
        editor.maxSize=NSSize(width:CGFloat.greatestFiniteMagnitude,height:CGFloat.greatestFiniteMagnitude)
        if let data=task.richNote,let note=NSAttributedString(rtf:data,documentAttributes:nil),note.string==task.notes {
            editor.textStorage?.setAttributedString(note)
        } else {
            editor.string=task.notes
            editor.font=NSFont.systemFont(ofSize:15)
        }
        editor.textColor = .labelColor
        editor.typingAttributes=[.font:NSFont.systemFont(ofSize:15),.foregroundColor:NSColor.labelColor]
    }
    func font(_ trait:NSFontTraitMask){
        let fm=NSFontManager.shared
        let ns=editor.attributedString()
        let selection=editor.selectedRange()
        let current: NSFont
        if selection.length>0 {current=ns.attribute(.font,at:selection.location,effectiveRange:nil) as? NSFont ?? .systemFont(ofSize:15)}
        else {current=editor.typingAttributes[.font] as? NSFont ?? .systemFont(ofSize:15)}
        let remove=fm.traits(of:current).contains(trait)
        let convert:(NSFont)->NSFont={f in remove ? fm.convert(f,toNotHaveTrait:trait):fm.convert(f,toHaveTrait:trait)}
        if selection.length==0 {editor.typingAttributes[.font]=convert(current)}
        else {
            let copy=NSMutableAttributedString(attributedString:ns.attributedSubstring(from:selection))
            let original=NSAttributedString(attributedString:copy)
            original.enumerateAttribute(.font,in:NSRange(location:0,length:original.length)){value,r,_ in
                copy.addAttribute(.font,value:convert(value as? NSFont ?? current),range:r)
            }
            editor.insertText(copy,replacementRange:selection)
            editor.setSelectedRange(selection)
        }
        editor.window?.makeFirstResponder(editor)
    }
    func heading(_ title:Bool){
        let f=title ? NSFont.boldSystemFont(ofSize:21):NSFont.systemFont(ofSize:15)
        let range=(editor.string as NSString).paragraphRange(for:editor.selectedRange())
        if range.length>0{
            let text=NSMutableAttributedString(attributedString:editor.attributedString().attributedSubstring(from:range))
            text.addAttribute(.font,value:f,range:NSRange(location:0,length:text.length))
            editor.insertText(text,replacementRange:range)
        }
        editor.typingAttributes[.font]=f
        editor.window?.makeFirstResponder(editor)
    }
    func bullets(){
        let range=(editor.string as NSString).paragraphRange(for:editor.selectedRange())
        let text=NSMutableAttributedString(attributedString:editor.attributedString().attributedSubstring(from:range))
        let lines=text.string as NSString
        var indices=[Int](),cursor=0
        repeat {
            indices.append(cursor)
            if cursor==lines.length {break}
            cursor=NSMaxRange(lines.lineRange(for:NSRange(location:cursor,length:0)))
        }while cursor<lines.length
        for i in indices.reversed() {
            text.insert(NSAttributedString(string:"•  ",attributes:editor.typingAttributes),at:i)
        }
        editor.insertText(text,replacementRange:range)
        editor.window?.makeFirstResponder(editor)
    }
    func encode()throws->Data?{
        let content=editor.attributedString()
        if content.length==0 {return nil}
        let range=NSRange(location:0,length:content.length)
        var embedded=false
        content.enumerateAttribute(.attachment,in:range){v,_,_ in if v != nil {embedded=true}}
        guard !embedded else{throw Failure("请将图片或文件添加到资料页。")}
        let data=try content.data(from:range,documentAttributes:[.documentType:NSAttributedString.DocumentType.rtf])
        guard let read=NSAttributedString(rtf:data,documentAttributes:nil),read.string==editor.string else{throw Failure("备注格式无法完整保存，原备注已保留。")}
        return data
    }
}
struct NoteTextView:NSViewRepresentable {
    let buffer:NoteBuffer
    func makeNSView(context:Context)->NSScrollView{
        let container=NSScrollView()
        container.hasVerticalScroller=true
        container.drawsBackground=false
        container.documentView=buffer.editor
        DispatchQueue.main.async{buffer.editor.window?.makeFirstResponder(buffer.editor)}
        return container
    }
    func updateNSView(_ view:NSScrollView,context:Context){}
}
struct NoteEditor:View {
    @ObservedObject var store:Store
    let original:Todo
    @StateObject private var buffer:NoteBuffer
    @Environment(\.dismiss) var dismiss
    @State private var warning=""
    init(store:Store,original:Todo){
        self.store=store;self.original=original
        _buffer=StateObject(wrappedValue:NoteBuffer(original))
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            StudyHeading("编辑备注","NOTES")
            Text(original.title).lineLimit(1).foregroundStyle(.secondary)
            HStack{
                Button("标题"){buffer.heading(true)}
                Button("正文"){buffer.heading(false)}
                Button{buffer.font(.boldFontMask)}label:{Image(systemName:"bold")}.help("粗体")
                Button{buffer.font(.italicFontMask)}label:{Image(systemName:"italic")}.help("斜体")
                Button{buffer.editor.underline(nil)}label:{Image(systemName:"underline")}.help("下划线")
                Button{buffer.bullets()}label:{Image(systemName:"list.bullet")}.help("项目符号")
            }
            NoteTextView(buffer:buffer).background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:10))
            HStack{
                Text(warning).foregroundStyle(.orange).lineLimit(2)
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){save()}.keyboardShortcut("s").buttonStyle(.borderedProminent)
            }
        }.padding(20).frame(width:640,height:485).background(StudyPaper())
    }
    func save(){
        var next=store.data
        guard let i=next.items.firstIndex(where:{$0.id==original.id && !$0.trashed}),
              next.items[i].notes==original.notes,next.items[i].richNote==original.richNote else{warning="备注已在别处修改，请复制当前文字后重新打开。";return}
        do{
            next.items[i].richNote=try buffer.encode()
            next.items[i].notes=buffer.editor.string
            if store.commit(next){dismiss()} else {warning=store.message ?? "保存失败"}
        } catch{warning=error.localizedDescription}
    }
}
