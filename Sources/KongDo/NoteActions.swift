import SwiftUI

struct NoteMatches {
    let ranges:[NSRange]
    let source:String
    init(_ source:String,_ term:String){
        self.source=source
        guard !term.isEmpty else{ranges=[];return}
        let text=source as NSString
        let regex=try? NSRegularExpression(pattern:"\\]\\(kongdo-image:[^)\\n]+\\)|\\[\\[[A-Fa-f0-9-]{36}\\|")
        let protected=regex?.matches(in:source,range:NSRange(location:0,length:text.length)).map(\.range) ?? []
        var hits=[NSRange](),start=0,index=0
        while start<text.length {
            let hit=text.range(of:term,options:.caseInsensitive,range:NSRange(location:start,length:text.length-start))
            guard hit.location != NSNotFound,hit.length>0 else{break}
            start=NSMaxRange(hit)
            while index<protected.count && NSMaxRange(protected[index])<=hit.location {index+=1}
            if index==protected.count || protected[index].location>=start {hits.append(hit)}
        }
        ranges=hits
    }
    func replacing(_ replacement:String)->String{
        let value=NSMutableString(string:source)
        for r in ranges.reversed(){value.replaceCharacters(in:r,with:replacement)}
        return value as String
    }
}

extension NoteCursor {
    func format(_ left:String,_ right:String="",line:Bool=false){
        guard let view,!view.hasMarkedText() else{return}
        let source=view.string as NSString
        let range=view.selectedRange()
        let start=line ? source.lineRange(for:range).location:range.location
        let selected=source.substring(with:range)
        let value=line ? left:left+selected+right
        let edit=line ? NSRange(location:start,length:0):range
        view.window?.makeFirstResponder(view)
        view.insertText(value,replacementRange:edit)
        let result=NSRange(location:range.location+left.utf16.count,length:range.length)
        if NSMaxRange(result)<=view.string.utf16.count {view.setSelectedRange(result);view.scrollRangeToVisible(result)}
    }
}
struct NoteFormatBar:View {
    let cursor:NoteCursor
    var body:some View {
        HStack(spacing:12){
            Menu("标题"){
                ForEach(1...6,id:\.self){i in
                    Button("\(i) 级标题"){cursor.format(String(repeating:"#",count:i)+" ",line:true)}
                }
            }.fixedSize()
            Divider().frame(height:15)
            Button{cursor.format("**","**")}label:{Image(systemName:"bold")}.help("粗体")
            Button{cursor.format("*","*")}label:{Image(systemName:"italic")}.help("斜体")
            Button{cursor.format("~~","~~")}label:{Image(systemName:"strikethrough")}.help("删除线")
            Button{cursor.format("> ",line:true)}label:{Image(systemName:"text.quote")}.help("引用")
            Button{cursor.format("- ",line:true)}label:{Image(systemName:"list.bullet")}.help("无序列表")
            Button{cursor.format("- [ ] ",line:true)}label:{Image(systemName:"checklist")}.help("待办")
            Button{cursor.format("[","](https://)")}label:{Image(systemName:"link")}.help("链接")
            Button{cursor.format("\u{60}","\u{60}")}label:{Image(systemName:"chevron.left.forwardslash.chevron.right")}.help("行内代码")
        }.buttonStyle(.borderless).controlSize(.small)
    }
}
struct NoteSearchBar:View {
    let cursor:NoteCursor
    let source:String
    @Binding var showing:Bool
    @State private var term=""
    @State private var replacement=""
    @State private var current=0
    @State private var confirm=false
    @FocusState private var typing:Bool
    private func select(_ matches:NoteMatches,_ index:Int){
        guard !matches.ranges.isEmpty,let v=cursor.view,v.string==matches.source else{current=0;return}
        let count=matches.ranges.count
        current=(index%count+count)%count
        let range=matches.ranges[current]
        v.setSelectedRange(range)
        v.scrollRangeToVisible(range)
        v.showFindIndicator(for:range)
    }
    private func change(_ matches:NoteMatches,all:Bool){
        guard let v=cursor.view,!v.hasMarkedText(),v.string==source,!matches.ranges.isEmpty else{return}
        let hit=matches.ranges[min(current,matches.ranges.count-1)]
        let range=all ? NSRange(location:0,length:source.utf16.count):hit
        v.insertText(all ? matches.replacing(replacement):replacement,replacementRange:range)
        let fresh=NoteMatches(v.string,term)
        select(fresh,all ? 0:(fresh.ranges.firstIndex{$0.location>=hit.location+replacement.utf16.count} ?? 0))
    }
    var body:some View {
        let matches=NoteMatches(source,term)
        let count=matches.ranges.count
        VStack(spacing:6){
            HStack{
                TextField("查找当前笔记正文",text:$term).focused($typing).onSubmit{select(matches,current+1)}
                Text(count==0 ? "0 项":"\(min(current+1,count)) / \(count)").monospacedDigit()
                Button{select(matches,current-1)}label:{Image(systemName:"chevron.up")}.disabled(count==0).help("上一处")
                Button{select(matches,current+1)}label:{Image(systemName:"chevron.down")}.disabled(count==0).help("下一处")
                Button{showing=false;cursor.view?.window?.makeFirstResponder(cursor.view)}label:{Image(systemName:"xmark")}.help("关闭查找")
            }
            HStack{
                TextField("替换为",text:$replacement)
                Button("替换"){change(matches,all:false)}.disabled(count==0)
                Button("全部替换"){confirm=true}.disabled(count==0)
            }
        }.onAppear{typing=true}
        .onChange(of:term){select(matches,0)}
        .alert("替换当前笔记中的 \(count) 处匹配？",isPresented:$confirm){
            Button("取消",role:.cancel){}
            Button("全部替换"){change(matches,all:true)}
        }
    }
}
