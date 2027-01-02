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
    var typography=NoteType()
    var images:[String:Data]=[:]
    var scales:Binding<[String:Double]?> = .constant(nil)
    var receive:((NSImage)->Void)?=nil
    var tableChange:((MarkdownBlock,String)->Void)?=nil
    var widths:[String:Double]? {
        get {scales.wrappedValue}
        nonmutating set {scales.wrappedValue=newValue}
    }
    func makeCoordinator()->Delegate{Delegate(self)}
    func makeNSView(context:Context)->NSScrollView {
        let scroll=NSScrollView()
        scroll.hasVerticalScroller=true
        let view=NoteInput(frame:NSRect(x:0,y:0,width:400,height:300))
        view.isVerticallyResizable=true
        view.isHorizontallyResizable=false
        view.autoresizingMask=[.width]
        view.textContainer?.widthTracksTextView=true
        view.textContainer?.containerSize=NSSize(width:400,height:CGFloat.greatestFiniteMagnitude)
        view.maxSize=NSSize(width:CGFloat.greatestFiniteMagnitude,height:CGFloat.greatestFiniteMagnitude)
        scroll.documentView=view
        view.receive=receive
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
        view.registerForDraggedTypes(view.registeredDraggedTypes+[.fileURL,.png,.tiff])
        cursor.view=view
        view.postsFrameChangedNotifications=true
        NotificationCenter.default.addObserver(context.coordinator,selector:#selector(Delegate.resized(_:)),name:NSView.frameDidChangeNotification,object:view)
        return scroll
    }
    func updateNSView(_ scroll:NSScrollView,context:Context){
        guard let view=scroll.documentView as? NSTextView else{return}
        let delegate=context.coordinator
        if delegate.parent.typography != typography || delegate.parent.images != images || delegate.lastWidths != widths {delegate.line=nil}
        (view as? NoteInput)?.receive=receive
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
        var plates=[NotePlate]()
        var tables=[NSView]()
        var lastWidths:[String:Double]?
        var width:CGFloat=0
        @objc func resized(_ notice:Notification){
            guard let view=notice.object as? NSTextView,!painting,view.bounds.width != width else{return}
            line=nil;paint(view)
        }
        private var edit:NSRange?
        private var oldLength=0
        private struct InlineMatch {
            let result:NSTextCheckingResult
            let offset:Int
            var range:NSRange {range(at:0)}
            func range(at i:Int)->NSRange{
                let r=result.range(at:i)
                return r.location==NSNotFound ? r:NSRange(location:r.location+offset,length:r.length)
            }
        }
        private var patterns=[String:NSRegularExpression]()
        private(set) var lastRegion=NSRange(location:0,length:0)
        func textView(_ textView:NSTextView,shouldChangeTextIn affectedCharRange:NSRange,replacementString:String?)->Bool {
            edit=nil
            guard let replacementString,!textView.hasMarkedText(),line != nil,plates.isEmpty,tables.isEmpty else{return true}
            let old=textView.string as NSString
            guard NSMaxRange(affectedCharRange)<=old.length else{return true}
            oldLength=old.length-affectedCharRange.length+replacementString.utf16.count
            edit=NSRange(location:affectedCharRange.location,length:replacementString.utf16.count)
            return true
        }
        var painting=false
        var styled:Bool?
        init(_ parent:LiveMarkdownEditor){self.parent=parent}
        func textDidChange(_ notification:Notification){
            guard let v=notification.object as? NSTextView,!painting,!v.hasMarkedText() else{return}
            parent.text=v.string
            line=nil
            let change=edit
            edit=nil
            paint(v,change:change)
        }
        func textViewDidChangeSelection(_ notification:Notification){
            if let v=notification.object as? NSTextView,line==nil {paint(v)}
        }
        func paint(_ v:NSTextView,change:NSRange?=nil){
            guard !painting,!v.hasMarkedText(),let storage=v.textStorage else{return}
            let s=storage.string as NSString
            let selection=v.selectedRange()
            guard NSMaxRange(selection)<=s.length else{return}
            let active=s.lineRange(for:selection)
            let live=parent.live
            guard line==nil || styled != live else{return}
            width=v.bounds.width
            lastWidths=parent.widths
            painting=true
            defer{painting=false}
            let full=NSRange(location:0,length:s.length)
            var region=full
            if let change,s.length==oldLength,NSMaxRange(change)<=s.length,plates.isEmpty,tables.isEmpty {
                let start=max(0,change.location-1)
                let end=min(s.length,NSMaxRange(change)+1)
                region=s.lineRange(for:NSRange(location:start,length:end-start))
            }
            lastRegion=region
            styled=live
            line=active
            let style=NSMutableParagraphStyle()
            let type=parent.typography
            style.lineSpacing=type.spacing
            style.paragraphSpacing=type.gap
            let font=live ? type.font:NSFont.monospacedSystemFont(ofSize:type.size,weight:.regular)
            let normal:[NSAttributedString.Key:Any]=[.foregroundColor:NSColor.labelColor,.font:font,.paragraphStyle:style]
            storage.beginEditing()
            storage.setAttributes(normal,range:region)
            if live {
                func mark(_ r:NSRange){
                    storage.addAttributes([.foregroundColor:NSColor.clear,.font:NSFont.systemFont(ofSize:0.1)],range:r)
                }
                // Inline rules are paragraph-local. Convert offsets back to TextKit UTF-16 positions.
                let fragment=s.substring(with:region)
                let local=NSRange(location:0,length:region.length)
                func apply(_ pattern:String,_ handler:(InlineMatch)->Void){
                    guard let re=patterns[pattern] ?? (try? NSRegularExpression(pattern:pattern,options:.anchorsMatchLines)) else{return}
                    patterns[pattern]=re
                    for match in re.matches(in:fragment,range:local){
                        handler(InlineMatch(result:match,offset:region.location))
                    }
                }
                apply("^(#{1,6} )[^\\r\\n]*"){m in
                    storage.addAttribute(.font,value:NSFont.boldSystemFont(ofSize:type.size+15-Double(m.range(at:1).length)*2),range:m.range)
                    mark(m.range(at:1))
                }
                apply("^(> )[^\\r\\n]*"){m in
                    storage.addAttribute(.foregroundColor,value:NSColor.secondaryLabelColor,range:m.range)
                    mark(m.range(at:1))
                }
                apply("(\\*\\*)([^*\\n]+)(\\*\\*)"){m in
                    storage.addAttribute(.font,value:NSFontManager.shared.convert(font,toHaveTrait:.boldFontMask),range:m.range(at:2))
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
                    storage.addAttribute(.font,value:NSFont.monospacedSystemFont(ofSize:type.size,weight:.regular),range:m.range(at:2))
                    mark(m.range(at:1));mark(m.range(at:3))
                }
                apply("(\\[\\[(?:[A-Fa-f0-9-]{36}\\|)?)([^\\]\\n]+)(\\]\\])"){m in
                    storage.addAttribute(.foregroundColor,value:NSColor.linkColor,range:m.range(at:2))
                    mark(m.range(at:1));mark(m.range(at:3))
                }
            }
            let rebuild=region==full || (live && (!parent.images.isEmpty || s.substring(with:region).contains("|")))
            let placements=rebuild ? place(v,storage,style):[]
            storage.endEditing()
            show(placements,in:v)
            v.typingAttributes=normal
        }
    }
}
