import SwiftUI

@MainActor final class NoteCursor:ObservableObject {
    weak var view:NSTextView?
    func insert(_ text:String){
        guard let view else{return}
        view.insertText(text,replacementRange:view.selectedRange())
        view.scrollRangeToVisible(view.selectedRange())
    }
    func jump(_ index:Int){
        guard let view else{return}
        let range=NSRange(location:min(index,view.string.utf16.count),length:0)
        view.setSelectedRange(range)
        view.scrollRangeToVisible(range)
        view.window?.makeFirstResponder(view)
    }
}
struct LiveMarkdownEditor:NSViewRepresentable {
    @Binding var text:String
    let live:Bool
    let cursor:NoteCursor
    func makeCoordinator()->Delegate{Delegate(self)}
    func makeNSView(context:Context)->NSScrollView {
        let scroll=NSTextView.scrollableTextView()
        let view=scroll.documentView as! NSTextView
        view.isRichText=false
        view.importsGraphics=false
        view.allowsUndo=true
        view.isAutomaticQuoteSubstitutionEnabled=false
        view.isAutomaticDashSubstitutionEnabled=false
        view.isAutomaticTextReplacementEnabled=false
        view.textContainerInset=NSSize(width:16,height:15)
        scroll.drawsBackground=false
        view.drawsBackground=false
        view.delegate=context.coordinator
        cursor.view=view
        return scroll
    }
    func updateNSView(_ scroll:NSScrollView,context:Context){
        guard let view=scroll.documentView as? NSTextView else{return}
        let delegate=context.coordinator
        delegate.parent=self
        guard !view.hasMarkedText() else{return}
        if view.string != text {
            let old=view.selectedRange().location
            view.string=text
            view.setSelectedRange(NSRange(location:min(old,text.utf16.count),length:0))
            delegate.line=nil
        }
        delegate.paint(view)
    }
    @MainActor final class Delegate:NSObject,NSTextViewDelegate {
        var parent:LiveMarkdownEditor
        var line:NSRange?
        var painting=false
        var styled:Bool?
        init(_ parent:LiveMarkdownEditor){self.parent=parent}
        func textDidChange(_ notification:Notification){
            guard let v=notification.object as? NSTextView,!painting,!v.hasMarkedText() else{return}
            parent.text=v.string
            line=nil
            paint(v)
        }
        func textViewDidChangeSelection(_ notification:Notification){
            if let v=notification.object as? NSTextView {paint(v)}
        }
        func paint(_ v:NSTextView){
            guard !painting,!v.hasMarkedText(),let storage=v.textStorage else{return}
            let s=v.string as NSString
            let selection=v.selectedRange()
            guard NSMaxRange(selection)<=s.length else{return}
            let active=s.lineRange(for:selection)
            let live=parent.live
            guard active != line || styled != live else{return}
            painting=true
            defer{painting=false}
            let full=NSRange(location:0,length:s.length)
            let region:NSRange
            if let line,styled==live,NSMaxRange(line)<=s.length {
                region=NSUnionRange(active,line)
            }else{region=full}
            styled=live
            line=active
            let style=NSMutableParagraphStyle()
            style.lineSpacing=6
            let font=live ? NSFont.systemFont(ofSize:16):NSFont.monospacedSystemFont(ofSize:15,weight:.regular)
            let normal:[NSAttributedString.Key:Any]=[.foregroundColor:NSColor.labelColor,.font:font,.paragraphStyle:style]
            storage.beginEditing()
            storage.setAttributes(normal,range:region)
            if live {
                func mark(_ r:NSRange){
                    if NSIntersectionRange(r,active).length>0 {storage.addAttribute(.foregroundColor,value:NSColor.secondaryLabelColor,range:r)}
                    else {storage.addAttributes([.foregroundColor:NSColor.clear,.font:NSFont.systemFont(ofSize:0.1)],range:r)}
                }
                func apply(_ pattern:String,_ handler:(NSTextCheckingResult)->Void){
                    guard let re=try? NSRegularExpression(pattern:pattern,options:.anchorsMatchLines) else{return}
                    for m in re.matches(in:v.string,options:.withTransparentBounds,range:region){handler(m)}
                }
                apply("^(#{1,6} )[^\\r\\n]*"){m in
                    storage.addAttribute(.font,value:NSFont.boldSystemFont(ofSize:30-CGFloat(m.range(at:1).length)*2),range:m.range)
                    mark(m.range(at:1))
                }
                apply("^(> )[^\\r\\n]*"){m in
                    storage.addAttribute(.foregroundColor,value:NSColor.secondaryLabelColor,range:m.range)
                    mark(m.range(at:1))
                }
                apply("(\\*\\*)([^*\\n]+)(\\*\\*)"){m in
                    storage.addAttribute(.font,value:NSFont.boldSystemFont(ofSize:16),range:m.range(at:2))
                    mark(m.range(at:1));mark(m.range(at:3))
                }
                apply("(?<!\\*)(\\*)([^*\\n]+)(\\*)(?!\\*)"){m in
                    storage.addAttribute(.obliqueness,value:0.18,range:m.range(at:2))
                    mark(m.range(at:1));mark(m.range(at:3))
                }
                apply("(~~)([^~\\n]+)(~~)"){m in
                    storage.addAttribute(.strikethroughStyle,value:NSUnderlineStyle.single.rawValue,range:m.range(at:2))
                    mark(m.range(at:1));mark(m.range(at:3))
                }
                apply("(\u{60})([^\u{60}\\n]+)(\u{60})"){m in
                    storage.addAttribute(.font,value:NSFont.monospacedSystemFont(ofSize:15,weight:.regular),range:m.range(at:2))
                    mark(m.range(at:1));mark(m.range(at:3))
                }
                apply("(\\[\\[(?:[A-Fa-f0-9-]{36}\\|)?)([^\\]\\n]+)(\\]\\])"){m in
                    storage.addAttribute(.foregroundColor,value:NSColor.linkColor,range:m.range(at:2))
                    mark(m.range(at:1));mark(m.range(at:3))
                }
            }
            storage.endEditing()
            v.typingAttributes=normal
        }
    }
}
