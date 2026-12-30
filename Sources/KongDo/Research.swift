import SwiftUI

struct Chapter:Identifiable,Codable,Equatable {
    var id=UUID()
    var name=""
    var target=5000
    var words=0
    var valid:Bool {!name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && (1...100000000).contains(target) && (0...100000000).contains(words)}
}

extension Todo {
    static let outputs=["论文","著作","课题","报告","教材","其他成果"]
    static let prep=["确定教学目标","整理阅读材料","准备讲稿与课件","设计课堂讨论"]
    var prepared:Bool {!steps.isEmpty && steps.allSatisfy{$0.done}}
    var plannedDay:Date? {(projectStart ?? blockStart).map{Civil.cal.startOfDay(for:$0)}}
    var finalDay:Date? {due.map{Civil.cal.startOfDay(for:$0)}}
    func allows(_ proposed:UUID?,in tasks:[Todo])->Bool {
        var seen:Set<UUID>=[id]
        let map=Dictionary(tasks.map{($0.id,$0)},uniquingKeysWith:{a,_ in a})
        var cursor=proposed
        while let next=cursor {
            guard seen.insert(next).inserted else{return false}
            cursor=map[next]?.predecessor
        }
        return true
    }
}
extension WorkReport {
    var outputs:[String] {
        Todo.outputs.compactMap{kind in
            let n=finished.filter{$0.outputKind==kind}.count
            return n==0 ? nil:"\(kind) \(n) 项"
        }
    }
}

struct ResearchPage:View {
    @ObservedObject var store:Store
    @State private var selection:UUID?
    @State private var editing:LongGoal?
    @State private var archived=false
    var projects:[LongGoal]{store.data.objectives.filter{$0.research==true && $0.archived==archived}}
    var body:some View {
        HStack(spacing:0){
            VStack(alignment:.leading,spacing:14){
                Button("新建科研项目",systemImage:"plus"){
                    editing=LongGoal(phases:["选题与立项","资料整理","研究与撰写","审校与结项"].map{GoalPhase(title:$0)},research:true)
                }.buttonStyle(.borderedProminent)
                Toggle("查看归档",isOn:$archived)
                ScrollView{
                    ForEach(projects){g in
                        let rows=g.tasks(store.data.items)
                        let n=rows.filter{$0.completed != nil}.count
                        Button{selection=g.id}label:{
                            VStack(alignment:.leading,spacing:8){
                                Text(g.name).font(.folio(17)).lineLimit(2)
                                ProgressView(value:Double(n),total:Double(max(1,rows.count)))
                                Text("已完成 \(n) / \(rows.count) 项").font(.caption).foregroundStyle(.secondary)
                            }.padding(12).background((projects.first{$0.id==selection} ?? projects.first)?.id==g.id ? Color.accentColor.opacity(0.12):.clear,in:RoundedRectangle(cornerRadius:8))
                        }.buttonStyle(.plain)
                    }
                }
            }.padding(18).frame(width:230)
            Divider()
            if let g=projects.first(where:{$0.id==selection}) ?? projects.first {
                GoalDetail(store:store,goal:g,edit:{editing=g}).id(g.id)
            } else {
                ContentUnavailableView("科研项目",systemImage:"books.vertical",description:Text("新建项目，或在已有目标的编辑页勾选「列入科研项目」。"))
            }
        }.sheet(item:$editing){g in
            GoalEditor(goal:g,existing:store.data.objectives.contains{$0.id==g.id}){value in
                store.data.updateGoal(value);selection=value.id;archived=value.archived
            }
        }
    }
}

struct ProjectChart:View {
    @ObservedObject var store:Store
    let tasks:[Todo]
    @State private var editing:Todo?
    @State private var expanded=true
    var body:some View {
        let start=tasks.compactMap{$0.plannedDay}.min() ?? Civil.cal.startOfDay(for:Date())
        let end=max(start,tasks.compactMap{$0.finalDay}.max() ?? start)
        let span=max(1,days(start,end)+1)
        return DisclosureGroup(isExpanded:$expanded){
            VStack(alignment:.leading,spacing:10){
                Text("点任务设置起止日期和前置任务。橙色表示前置未完成或排期冲突，日期不会自动顺延。").font(.caption).foregroundStyle(.secondary)
                HStack{
                    Text(start.formatted(date:.abbreviated,time:.omitted))
                    Spacer()
                    Text("共 \(span) 天")
                    Spacer()
                    Text(end.formatted(date:.abbreviated,time:.omitted))
                }.font(.caption.monospacedDigit()).padding(.leading,190)
                ForEach(tasks.sorted{($0.plannedDay ?? .distantFuture)<($1.plannedDay ?? .distantFuture)}){t in
                    row(t,start,span)
                }
            }.padding(.top,10)
        }label:{Text("项目甘特图").font(.folio(19))}
        .padding(16).background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:10))
        .sheet(item:$editing){t in ProjectSchedule(store:store,task:t,tasks:tasks)}
    }
    func days(_ a:Date,_ b:Date)->Int {Civil.cal.dateComponents([.day],from:a,to:b).day ?? 0}
    private func row(_ t:Todo,_ origin:Date,_ span:Int)->some View {
        let previous=tasks.first{$0.id==t.predecessor}
        let clash=(previous?.finalDay ?? .distantPast)>(t.plannedDay ?? .distantFuture)
        let waiting=t.predecessor != nil && previous?.completed==nil
        let tone:Color=t.completed != nil ? .green:waiting || clash ? .orange:.accentColor
        return Button{editing=t}label:{
            HStack(spacing:10){
                VStack(alignment:.leading,spacing:2){
                    Text(t.title).lineLimit(1).strikethrough(t.completed != nil)
                    if t.predecessor != nil {Text("前置 · "+(previous?.title ?? "已移出项目")).lineLimit(1).font(.caption).foregroundStyle(.secondary)}
                }.frame(width:180,alignment:.leading)
                if let a=t.plannedDay,let b=t.finalDay,a<=b {
                    GeometryReader{geo in
                        let unit=geo.size.width/CGFloat(span)
                        let x=unit*CGFloat(max(0,days(origin,a)))
                        ZStack(alignment:.leading){
                            Capsule().fill(Color.secondary.opacity(0.09))
                            Capsule().fill(tone).frame(width:min(geo.size.width,max(4,unit*CGFloat(days(a,b)+1)))).offset(x:min(x,max(0,geo.size.width-4)))
                        }
                    }.frame(height:10).help(a.formatted(date:.abbreviated,time:.omitted)+" — "+b.formatted(date:.abbreviated,time:.omitted))
                } else {Text("设置排期").foregroundStyle(.secondary);Spacer()}
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct ProjectSchedule:View {
    @ObservedObject var store:Store
    let task:Todo
    let tasks:[Todo]
    @State private var start:Date
    @State private var end:Date
    @State private var previous:UUID?
    @Environment(\.dismiss) var dismiss
    init(store:Store,task:Todo,tasks:[Todo]){
        self.store=store;self.task=task;self.tasks=tasks
        _start=State(initialValue:task.plannedDay ?? Date())
        _end=State(initialValue:task.finalDay ?? task.plannedDay ?? Date())
        _previous=State(initialValue:tasks.contains{$0.id==task.predecessor} ? task.predecessor:nil)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            Text(task.title).font(.folio(20)).lineLimit(2)
            DatePicker("计划开始",selection:$start,displayedComponents:.date)
            DatePicker("截止日期",selection:$end,displayedComponents:.date).disabled(task.termID != nil)
            Picker("前置任务",selection:$previous){
                Text("无").tag(nil as UUID?)
                ForEach(tasks.filter{$0.id != task.id}){t in Text(t.title).tag(Optional(t.id))}
            }
            Text("截止日期同步到清单和日历。定时任务保留原截止时刻与时长，课程请在课表调课。").font(.caption).foregroundStyle(.secondary)
            let cycle = !task.allows(previous,in:store.data.items)
            let reversed=Civil.cal.startOfDay(for:start)>Civil.cal.startOfDay(for:end)
            if cycle || reversed {Text(cycle ? "请避免循环依赖":"开始日期不能晚于截止日期").foregroundStyle(.orange)}
            HStack{
                Spacer()
                Button("取消"){dismiss()}
                Button("保存"){
                    var next=store.data
                    guard let i=next.items.firstIndex(where:{$0.id==task.id}) else{return}
                    next.items[i].projectStart=Civil.cal.startOfDay(for:start)
                    next.items[i].predecessor=previous
                    if task.termID==nil {
                        let shift=Civil.cal.dateComponents([.day],from:task.finalDay ?? Civil.cal.startOfDay(for:end),to:Civil.cal.startOfDay(for:end)).day ?? 0
                        next.items[i].due=task.due.map{Civil.plus($0,shift)} ?? Civil.cal.startOfDay(for:end)
                        if shift != 0 {next.items[i].anchor=nil}
                    }
                    if store.commit(next){dismiss()}
                }.disabled(cycle || reversed).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width:440)
    }
}
