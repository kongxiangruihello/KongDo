import SwiftUI

enum TaskScope:String,CaseIterable {
    case all="全部",open="待办",late="逾期",milestones="里程碑",done="已完成"
    func includes(_ t:Todo,_ now:Date)->Bool {
        guard !t.trashed else{return false}
        switch self {
        case .all:return true
        case .open:return t.completed==nil
        case .late:return t.completed==nil && (t.due ?? .distantFuture)<(t.timed ? now:Civil.cal.startOfDay(for:now))
        case .milestones:return t.milestone==true
        case .done:return t.completed != nil
        }
    }
}

struct PhaseResults {
    let rows:[UUID:[Todo]]
    let visible:[GoalPhase]
    let count:Int
    init(goal:LongGoal,tasks:[Todo],scope:TaskScope,query:String,folded:Set<UUID>,now:Date=Date()){
        let words=query.split(whereSeparator:{$0.isWhitespace}).map(String.init)
        let filtering = !words.isEmpty || scope != .all
        var matches=[UUID:[Todo]]()
        var shown=Set<UUID>()
        let parents=Dictionary(uniqueKeysWithValues:goal.phases.map{($0.id,$0.title)})
        let groups=Dictionary(grouping:tasks,by:{$0.phase})
        var n=0
        for phase in goal.phases {
            let name=(phase.parentID.flatMap{parents[$0]} ?? "")+" "+phase.title
            let rest=words.filter{!name.localizedStandardContains($0)}
            let hits=(groups[phase.id] ?? []).filter{scope.includes($0,now) && (rest.isEmpty || $0.containsAll(rest))}
            matches[phase.id]=hits;n+=hits.count
            if !hits.isEmpty || (rest.isEmpty && scope == .all) {
                shown.insert(phase.id)
                if let parent=phase.parentID {shown.insert(parent)}
            }
        }
        rows=matches;count=n
        visible=goal.visiblePhases(folded).filter{!filtering || shown.contains($0.id)}
    }
}

extension Archive {
    mutating func insertLines(_ raw:String,phase:UUID?,today:Bool,now:Date=Date()) throws ->[Todo] {
        if let phase,!objectives.contains(where:{!$0.archived && $0.phases.contains(where:{$0.id==phase})}) {
            throw Failure("阶段已移除或项目已归档，请重新选择。")
        }
        let lines=raw.components(separatedBy:.newlines).map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{!$0.isEmpty}
        guard !lines.isEmpty else{throw Failure("请填写任务名称。")}
        var batch=[Todo]()
        for line in lines {
            var item=Todo.parse(line,now:now)
            guard !item.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{throw Failure("任务名称不能为空。")}
            if today && item.due==nil {item.due=Civil.cal.startOfDay(for:now)}
            item.phase=phase
            batch.append(item)
        }
        items.insert(contentsOf:batch,at:0)
        return batch
    }
}
@MainActor extension Store {
    func captureLines(_ raw:String,phase:UUID?,today:Bool)throws->Int {
        var next=data
        let tasks=try next.insertLines(raw,phase:phase,today:today)
        guard commit(next) else{throw Failure("未能保存，输入内容已保留。")}
        feedback("已添加 \(tasks.count) 项任务 · ⌥⌘Z 撤销")
        return tasks.count
    }
}
struct DeskEntry:View {
    @ObservedObject var store:Store
    @Binding var text:String
    @Binding var selected:UUID?
    @Binding var phase:UUID?
    @State private var notice=""
    @FocusState private var focused:Bool
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        let projects=store.data.orderedProjects.filter{!$0.archived}
        let active=projects.first{$0.id==selected}
        return VStack(alignment:.leading,spacing:14){
            StudyHeading("快速添加","TODAY")
            TextField("例如：明天下午三点 核对书稿引文",text:$text)
                .textFieldStyle(.roundedBorder).focused($focused).onSubmit{submit()}
            Picker("项目",selection:$selected){
                Text("收集箱").tag(nil as UUID?)
                ForEach(projects){Text($0.name).tag(Optional($0.id))}
            }.onChange(of:selected){phase=projects.first{$0.id==selected}?.phases.first?.id}
            if let active {
                Picker("阶段",selection:$phase){
                    ForEach(active.phases){p in Text(p.outlineName).tag(Optional(p.id))}
                }
            }
            Text(notice.isEmpty ? "未指定日期时安排到今天。按回车保存并继续输入。":notice)
                .font(.callout).foregroundStyle(.secondary)
            HStack{
                Button("完成"){dismiss()}.keyboardShortcut(.cancelAction)
                Spacer()
                Button("添加",action:submit).buttonStyle(.borderedProminent).disabled(text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(20).frame(width:410)
        .onAppear{
            if active==nil {selected=nil;phase=nil}
            else if active?.phases.contains(where:{$0.id==phase}) != true {phase=active?.phases.first?.id}
            focused=true
        }
    }
    private func submit(){
        do {
            if let id=selected,!store.data.objectives.contains(where:{$0.id==id && $0.phases.contains(where:{$0.id==phase})}){throw Failure("请重新选择阶段。")}
            let count=try store.captureLines(text,phase:selected==nil ? nil:phase,today:true)
            notice="已添加 \(count) 项，可继续输入。";text="";focused=true
        } catch {notice=error.localizedDescription}
    }
}

struct PhaseEntry:View {
    @ObservedObject var store:Store
    let phase:GoalPhase
    @Binding var text:String
    let close:()->Void
    @FocusState private var focused:Bool
    @State private var notice=""
    var body:some View {
        VStack(alignment:.leading,spacing:6){
            HStack{
                Image(systemName:"plus.circle").foregroundStyle(Color.accentColor)
                TextField("输入任务，回车添加并继续",text:$text).textFieldStyle(.plain)
                    .focused($focused).onSubmit{add()}.onExitCommand(perform:close)
                Button("添加",action:add).disabled(text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                Button(action:close){Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).help("收起输入框，保留草稿")
            }
            if !notice.isEmpty {Text(notice).font(.caption).foregroundStyle(.orange)}
        }.padding(10).background(Color.accentColor.opacity(0.07),in:RoundedRectangle(cornerRadius:9))
            .onAppear{focused=true}
    }
    private func add(){
        do {_=try store.captureLines(text,phase:phase.id,today:false);text="";notice="";focused=true}
        catch {notice=error.localizedDescription}
    }
}

struct ProjectFindField:View {
    @Binding var text:String
    let prompt:String
    @FocusState private var focused:Bool
    var body:some View {
        HStack(spacing:7){
            Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt,text:$text).textFieldStyle(.plain).focused($focused)
                .onExitCommand{if text.isEmpty {focused=false}else{text=""}}
            if !text.isEmpty {
                Button{text="";focused=true}label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).help("清除搜索")
            } else {
                Button("⌥⌘F"){focused=true}.keyboardShortcut("f",modifiers:[.option,.command]).buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.horizontal,10).frame(height:31).background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:8))
            .overlay(RoundedRectangle(cornerRadius:8).stroke(focused ? Color.accentColor:Color.secondary.opacity(0.25)))
    }
}

func quickEntryChecks()throws {
    let day=Civil.cal.startOfDay(for:Date())
    var g=LongGoal(name:"书稿")
    let parent=g.phases[0].id
    let phase=g.addChild(parent,title:"校勘")!
    var db=Archive(goals:[g])
    let first=try db.insertLines("  今日工作 \n\n明天 核对引文",phase:nil,today:true,now:day)
    precondition(first.count==2 && first[0].finalDay==day && first[1].finalDay==Civil.plus(day,1))
    let before=db
    let rows=try db.insertLines("目录\r\n核对史料\n核对注释",phase:phase,today:false,now:day)
    precondition(rows.count==3 && rows.first?.title=="目录" && rows.allSatisfy{$0.phase==phase && $0.due==nil})
    var history=EditHistory()
    history.record(before,db)
    let undone=history.step(db,redo:false)
    precondition(undone==before)
    let saved=db
    do {_=try db.insertLines("拒绝",phase:UUID(),today:true);fatalError("stale phase accepted")}catch{}
    precondition(saved==db)
    db.items[0].completed=day
    db.items[1].due=Civil.plus(day,-1)
    db.items[2].milestone=true
    let tasks=g.tasks(db.items)
    let hits=PhaseResults(goal:g,tasks:tasks,scope:.open,query:"主要任务 校勘 核对",folded:[],now:day)
    precondition(hits.count==2 && hits.visible.map(\.id)==[parent,phase])
    let folded=PhaseResults(goal:g,tasks:tasks,scope:.late,query:"",folded:[parent],now:day)
    precondition(folded.count==1 && folded.visible.map(\.id)==[parent])
    precondition(PhaseResults(goal:g,tasks:tasks,scope:.milestones,query:"注释",folded:[]).count==1)
    precondition(PhaseResults(goal:g,tasks:tasks,scope:.done,query:"",folded:[]).count==1)
    let restored=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(db)).validated()
    precondition(restored==db)
    print("Quick entry passed: dates, multi-line order, undo, stale stage, parent-aware search, status filters, backup")
}
