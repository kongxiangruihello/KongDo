import SwiftUI

extension Archive {
    func projectKeys(_ id:UUID)->Set<UUID>{
        guard let goal=objectives.first(where:{$0.id==id}) else{return []}
        var keys=Set(goal.tasks(items).map(\.id))
        keys.insert(id)
        let notes=activeNotes.filter{!keys.isDisjoint(with:$0.related ?? [])}
        keys.formUnion(notes.map(\.id))
        keys.formUnion(resourcesFor(id).map(\.id))
        keys.formUnion(records.filter{$0.link==id}.map(\.id))
        return keys
    }
    mutating func promote(_ note:MarkdownNote,_ block:MarkdownBlock,phase:UUID?)->Todo?{
        guard let existing=activeNotes.first(where:{$0.id==note.id}),existing==note,
              block.style=="- [ ] ",MarkdownBlock.parse(note.source).contains(where:{$0.offset==block.offset && $0.style==block.style && $0.content==block.content}) else{return nil}
        if let phase,!objectives.contains(where:{!$0.archived && $0.phases.contains(where:{$0.id==phase})}){return nil}
        let title=block.content.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !title.isEmpty else{return nil}
        let task=Todo(title:title,phase:phase)
        var next=note
        let text=note.source as NSString
        let line=text.lineRange(for:NSRange(location:block.offset,length:0))
        let mark=text.range(of:"- [ ] ",options:[],range:line)
        guard mark.location != NSNotFound else{return nil}
        next.source=text.replacingCharacters(in:mark,with:"- ↗ ")
        next.related=(note.related ?? [])+[task.id]
        next.recordChange(from:note,force:true)
        putNote(next);items.append(task)
        return task
    }
}
extension Todo {
    var projectMark:Bool {milestone==true && phase != nil && calendarKind != .block}
    static func monthHighlights(_ list:[Todo])->[Todo] {
        var rows=[Todo]()
        if let t=list.first(where:{$0.projectMark}){rows.append(t)}
        if let t=list.first(where:{$0.termID != nil && !rows.contains($0)}){rows.append(t)}
        for t in list where rows.count<2 && !rows.contains(where:{$0.id==t.id}) {rows.append(t)}
        return rows
    }
}

@MainActor extension Store {
    func openNotebook(_ id:UUID){
        guard data.activeNotes.contains(where:{$0.id==id}) else{return}
        searchTarget=id;module = .notes
    }
    func newTaskNote(_ task:Todo){
        guard data.items.contains(where:{$0.id==task.id && !$0.trashed}) else{return}
        var db=data
        let note=MarkdownNote(title:task.title,related:[task.id])
        db.putNote(note)
        if commit(db){UserDefaults.standard.set(3,forKey:"noteDisplay");openNotebook(note.id)}
    }
}
struct TaskNotebook:View {
    @ObservedObject var store:Store
    let task:Todo
    var body:some View {
        let notes=store.data.activeNotes.filter{$0.related?.contains(task.id)==true}
        Menu{
            Button("新建关联笔记",systemImage:"square.and.pencil"){store.newTaskNote(task)}
            if !notes.isEmpty {Divider()}
            ForEach(notes){n in Button(n.name){store.openNotebook(n.id)}}
        }label:{Label("关联笔记 · \(notes.count)",systemImage:"note.text")}.disabled(task.trashed)
    }
}
struct NoteToTask:View {
    @ObservedObject var store:Store
    let note:MarkdownNote
    let convert:(MarkdownBlock,UUID?)->Void
    @State private var phase:UUID?
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        let lines=MarkdownBlock.parse(note.source).filter{$0.style=="- [ ] " && !$0.content.isEmpty}
        let ids=Set(note.related ?? [])
        let tasks=store.data.items.filter{ids.contains($0.id) && !$0.trashed}
        VStack(alignment:.leading,spacing:12){
            Text("待办转任务").font(.folio(19))
            Picker("加入",selection:$phase){
                Text("收集箱").tag(nil as UUID?)
                ForEach(store.data.orderedProjects.filter{!$0.archived}){goal in
                    ForEach(goal.phases){p in Text(goal.name+" · "+goal.phaseName(p)).tag(Optional(p.id))}
                }
            }
            Text("转换后原行标为 ↗，完成状态在任务中管理。").font(.caption).foregroundStyle(.secondary)
            List{
                Section("未勾选的待办"){
                    if lines.isEmpty {Text("用工具栏的待办按钮插入 - [ ] 事项。").foregroundStyle(.secondary)}
                    ForEach(lines){line in
                        HStack{
                            Text(line.content).lineLimit(2)
                            Spacer()
                            Button("转为任务"){convert(line,phase);dismiss()}
                        }
                    }
                }
                if !tasks.isEmpty {
                    Section("关联任务"){
                        ForEach(tasks){t in
                            Button{dismiss();store.showListTask(t.id)}label:{
                                Label(t.title,systemImage:t.completed==nil ? "circle":"checkmark.circle.fill").lineLimit(1)
                            }
                        }
                    }
                }
            }.buttonStyle(.borderless)
        }.padding(16).frame(width:390,height:390)
    }
}

struct ProjectConnections:View {
    @ObservedObject var store:Store
    let goal:LongGoal
    @Binding var page:Int
    @State private var outputs=false
    var body:some View {
        let data=store.data
        let tasks=goal.tasks(data.items)
        let results=data.records.filter{$0.link==goal.id}
        let count=data.resourcesFor(goal.id).count
        return VStack(alignment:.leading,spacing:10){
            HStack(spacing:16){
                Button("任务 \(tasks.count)",systemImage:"checklist"){page=1}
                Button("资料 \(count)",systemImage:"folder"){page=3}
                Button("成果 \(results.count)",systemImage:"graduationcap"){outputs.toggle()}.disabled(results.isEmpty)
            }.buttonStyle(.borderless).font(.callout)
            if outputs {
                ForEach(results){r in
                    Button{store.searchTarget=r.id;store.module = .academic}label:{
                        HStack{
                            Text(r.title).lineLimit(1)
                            Spacer()
                            Text(r.stage).foregroundStyle(.secondary)
                            Image(systemName:"chevron.right")
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            ProjectNotes(store:store,goal:goal)
        }
    }
}

extension Archive {
    func nextSpecialDay(_ now:Date)->Anniversary?{
        let today=Habit.key(now)
        return specialDays.filter{$0.occurrence(now)>=today}.min{$0.occurrence(now)<$1.occurrence(now)}
    }
}

func deskLinkChecks()throws{
    let phase=GoalPhase(title:"一校")
    let goal=LongGoal(name:"校勘",phases:[phase])
    let day=Recess.date(20270101)!
    var db=Archive(goals:[goal])
    let note=MarkdownNote(title:"校勘日志",source:"📚\n- [ ] 对读\n- [x] 完成\n- [ ] 对读\n~~~\n- [ ] 示例\n~~~")
    db.putNote(note)
    let lines=MarkdownBlock.parse(note.source).filter{$0.style=="- [ ] "}
    precondition(lines.count==2)
    guard let task=db.promote(note,lines[1],phase:phase.id) else{throw Failure("无法生成笔记任务")}
    precondition(task.title=="对读" && db.items.count==1 && db.linkedNotes(goal.id).first?.id==note.id)
    precondition(db.activeNotes[0].source.contains("- [ ] 对读\n- [x] 完成\n- ↗ 对读"))
    let duplicate=db.promote(note,lines[1],phase:phase.id)
    precondition(duplicate==nil && db.items.count==1)
    var output=OutputRecord(.paper);output.title="论文";output.link=goal.id
    db.put(output)
    let resource=ProjectResource(project:goal.id,kind:.note,title:"引文")
    db.putResource(resource)
    let saved=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(db)).validated()
    precondition(saved.projectKeys(goal.id)==Set([goal.id,task.id,note.id,output.id,resource.id]))
    db.setDiscarded(note.id,true)
    precondition(!db.projectKeys(goal.id).contains(note.id) && db.linkedNotes(goal.id).isEmpty)
    let mark=Todo(title:"交稿",due:day,phase:phase.id,milestone:true)
    let course=Todo(title:"课",due:day,termID:UUID())
    precondition(Todo.monthHighlights([task,course,mark]).map(\.id)==[mark.id,course.id])
    db.saveDay(Anniversary(name:"昨天",day:20261231),pin:false)
    db.saveDay(Anniversary(name:"今天",day:20270101),pin:false)
    precondition(db.nextSpecialDay(day)?.name=="今天")
    print("Desk links passed: duplicate lines, fenced code, task promotion, project scope, bin, calendar highlights and anniversary")
}
