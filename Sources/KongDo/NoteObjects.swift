import SwiftUI

struct NoteImageView:View {
    let image:NSImage
    @Binding var percent:Double
    var body:some View {
        VStack(spacing:6) {
            Image(nsImage:image).resizable().aspectRatio(contentMode:.fit)
                .containerRelativeFrame(.horizontal){width,_ in max(1,width-36)*percent/100}
            HStack{
                Image(systemName:"photo")
                Slider(value:$percent,in:20...100,step:1).accessibilityLabel("图片宽度")
                Text("\(Int(percent))%").monospacedDigit()
                Button("还原"){percent=100}.disabled(percent==100)
            }.font(.caption).foregroundStyle(.secondary).frame(maxWidth:340)
        }.frame(maxWidth:.infinity)
    }
}

struct NoteGrid {
    var rows:[[String]]
    var divider:[String]
    var newline:String
    static func cells(_ row:String)->[String]{
        var text=row.trimmingCharacters(in:.whitespacesAndNewlines)
        if text.first=="|" {text.removeFirst()}
        var fields=[String](),value=""
        var escaped=false
        for ch in text {
            if escaped {
                if ch != "|" && ch != "\\" {value.append("\\")}
                value.append(ch);escaped=false
            } else if ch=="\\" {escaped=true}
            else if ch=="|" {fields.append(value.trimmingCharacters(in:.whitespaces));value=""}
            else {value.append(ch)}
        }
        if escaped {value.append("\\")}
        if !value.isEmpty || fields.isEmpty {fields.append(value.trimmingCharacters(in:.whitespaces))}
        return fields
    }
    init(_ raw:String){
        newline=raw.contains("\r\n") ? "\r\n":"\n"
        var lines=raw.replacingOccurrences(of:"\r\n",with:"\n").components(separatedBy:"\n").map(Self.cells)
        let markers=lines.count>1 ? lines.remove(at:1):["---"]
        let count=max(markers.count,lines.map(\.count).max() ?? 1)
        divider=markers+Array(repeating:"---",count:count-markers.count)
        rows=lines.map{$0+Array(repeating:"",count:count-$0.count)}
    }
    mutating func addColumn(){
        divider.append("---")
        for i in rows.indices {rows[i].append("")}
    }
    mutating func addRow(){rows.append(Array(repeating:"",count:divider.count))}
    var markdown:String {
        var all=rows
        all.insert(divider,at:1)
        return all.map{row in
            let fields=row.map{value in
                value.replacingOccurrences(of:"\\",with:"\\\\").replacingOccurrences(of:"|",with:"\\|")
                    .components(separatedBy:.newlines).joined(separator:" ")
            }
            return "| "+fields.joined(separator:" | ")+" |"
        }.joined(separator:newline)
    }
}
struct NoteTableView:View {
    let block:MarkdownBlock
    let replace:(String)->Void
    let inline:(String)->Text
    @State private var edit=false
    @State private var buffer:NoteGrid
    @State private var original=""
    init(block:MarkdownBlock,replace:@escaping(String)->Void,inline:@escaping(String)->Text){
        self.block=block;self.replace=replace;self.inline=inline
        _buffer=State(initialValue:NoteGrid(block.content))
    }
    var body:some View {
        let grid=edit ? buffer:NoteGrid(block.content)
        VStack(alignment:.leading,spacing:7){
            HStack{
                if edit {
                    Button("加行"){buffer.addRow()}
                    Button("加列"){buffer.addColumn()}
                    Spacer()
                    Button("取消"){edit=false}
                    Button("应用"){replace(buffer.markdown);edit=false}.disabled(original != block.content)
                } else {
                    Button("编辑表格",systemImage:"square.and.pencil"){
                        original=block.content;buffer=grid;edit=true
                    }
                }
            }.controlSize(.small)
            if edit && original != block.content {Text("原表格已改变，请取消后重新编辑。").foregroundStyle(.orange)}
            ScrollView(.horizontal){
                Grid(alignment:.leading,horizontalSpacing:0,verticalSpacing:0){
                    ForEach(grid.rows.indices,id:\.self){i in
                        GridRow{
                            ForEach(grid.rows[i].indices,id:\.self){j in
                                Group{
                                    if edit {
                                        TextField("内容",text:$buffer.rows[i][j]).frame(width:112)
                                    } else {inline(grid.rows[i][j]).frame(minWidth:76,maxWidth:260,alignment:.leading)}
                                }.font(i==0 ? .headline:.body).padding(7)
                                    .background(i==0 ? Color.accentColor.opacity(0.09):Color.clear)
                                    .border(Color.secondary.opacity(0.2))
                            }
                        }
                    }
                }
            }
        }.textSelection(.disabled)
    }
}

extension Archive {
    func linkedNotes(_ project:UUID)->[MarkdownNote] {
        var members=Set(objectives.first(where:{$0.id==project})?.tasks(items).map(\.id) ?? [])
        members.insert(project)
        return activeNotes.filter{!members.isDisjoint(with:$0.related ?? [])}.sorted{$0.modified>$1.modified}
    }
}
struct ProjectNotes:View {
    @ObservedObject var store:Store
    let goal:LongGoal
    @State private var showAll=false
    private func open(_ id:UUID){
        store.searchTarget=id
        store.module = .notes
    }
    var body:some View {
        let notes=store.data.linkedNotes(goal.id)
        VStack(alignment:.leading,spacing:8){
            HStack{
                Label("关联笔记 · \(notes.count)",systemImage:"note.text").font(.headline)
                Spacer()
                if !goal.archived {
                    Button("新建笔记",systemImage:"plus"){
                        let n=MarkdownNote(related:[goal.id])
                        var db=store.data;db.putNote(n)
                        if store.commit(db){UserDefaults.standard.set(3,forKey:"noteDisplay");open(n.id)}
                    }
                }
            }
            ForEach(showAll ? notes:Array(notes.prefix(4))){n in
                Button{open(n.id)}label:{
                    HStack{
                        Text(n.name).lineLimit(1)
                        Spacer()
                        Text(n.modified,style:.date).foregroundStyle(.secondary)
                        Image(systemName:"chevron.right")
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if notes.count>4 {Button(showAll ? "收起":"全部笔记"){showAll.toggle()}.buttonStyle(.link)}
        }.padding(12).studySurface()
    }
}

extension MarkdownBlock {
    func edit(in source:String,_ replacement:String)->(range:NSRange,source:String)? {
        let text=source as NSString
        let range=NSRange(location:offset,length:content.utf16.count)
        guard style=="table",NSMaxRange(range)<=text.length,text.substring(with:range)==content else{return nil}
        return (range,text.replacingCharacters(in:range,with:replacement))
    }
}

func noteActionChecks()throws {
    let text="📚 学而\n"+MarkdownNote.table+"\n学而\n"+MarkdownNote.table+"\n尾声"
    let blocks=MarkdownBlock.parse(text).filter{$0.style=="table"}
    precondition(blocks.count==2)
    var grid=NoteGrid(blocks[1].content)
    grid.rows[1][1]="卷一|学而"
    grid.addRow();grid.addColumn()
    let updated=blocks[1].edit(in:text,grid.markdown)!
    precondition(updated.source.hasSuffix(grid.markdown+"\n尾声"))
    precondition(updated.source.contains(MarkdownNote.table))
    precondition(NoteGrid(grid.markdown).rows==grid.rows)
    precondition(blocks[1].edit(in:"变化"+text,grid.markdown)==nil)
    let empty=NoteGrid("| | 内容 | |\r\n| :--- | --- | ---: |\r\n|  | 作业 | |")
    precondition(empty.rows[0]==["","内容",""] && NoteGrid(empty.markdown).divider==empty.divider)
    let example="📚 林乐知\n林乐知 ![图](kongdo-image:林乐知)"
    let hits=NoteMatches(example,"林乐知")
    precondition(hits.ranges.count==2 && hits.replacing("传教士")=="📚 传教士\n传教士 ![图](kongdo-image:林乐知)")
    precondition(NoteMatches(example,"").ranges.isEmpty)
    let project=UUID()
    let note=MarkdownNote(source:"![图](kongdo-image:a)",related:[project],pictures:["a":Data([1])],pictureWidths:["a":55])
    var db=Archive();db.putNote(note);db.putNote(MarkdownNote())
    let restored=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(db))
    precondition(restored.linkedNotes(project)==[note] && restored.linkedNotes(UUID()).isEmpty)
    print("Notebook actions passed: scoped replacement, UTF-16, protected IDs, second table, escaped cells, image widths and project links")
}
