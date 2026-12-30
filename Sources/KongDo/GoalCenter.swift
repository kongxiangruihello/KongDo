import SwiftUI

struct GoalCenter:View {
    @ObservedObject var store:Store
    @AppStorage("goalReview") private var review=false
    @State private var editing:LongGoal?
    @State private var selected:UUID?
    @State private var archived=false
    var list:[LongGoal]{store.data.objectives.filter{$0.archived==archived}}
    var body:some View {
        VStack(spacing:0){
            HStack{
                StudyHeading("目标与回顾","REVIEW")
                Spacer()
                Picker("视图",selection:$review){
                    Text("长期目标").tag(false)
                    Text("工作回顾").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width:250)
                Spacer()
                Button("新建目标",systemImage:"plus"){editing=LongGoal()}.buttonStyle(.borderedProminent)
            }.padding(18)
            Divider()
            if review {ReportPage(store:store)}
            else {
                HStack(spacing:0){
                    VStack {
                        Picker("状态",selection:$archived){
                            Text("进行中").tag(false)
                            Text("已归档").tag(true)
                        }.labelsHidden().pickerStyle(.segmented)
                        ScrollView {
                            ForEach(list){g in
                                let tasks=g.tasks(store.data.items)
                                let done=tasks.filter{$0.completed != nil}.count
                                Button{selected=g.id}label:{
                                    VStack(alignment:.leading,spacing:8){
                                        Text(g.name).font(.headline).lineLimit(2)
                                        ProgressView(value:Double(done),total:Double(max(1,tasks.count)))
                                        Text("\(done) / \(tasks.count) 项已完成").font(.caption).foregroundStyle(.secondary)
                                    }.padding(12).background((list.first{$0.id==selected} ?? list.first)?.id==g.id ? Color.teal.opacity(0.12):.clear,in:RoundedRectangle(cornerRadius:12))
                                }.buttonStyle(.plain)
                            }
                        }
                    }.padding(14).frame(width:240).background(.regularMaterial)
                    Divider()
                    if let g=list.first(where:{$0.id==selected}) ?? list.first {
                        GoalDetail(store:store,goal:g,edit:{editing=g}).id(g.id)
                    } else {
                        ContentUnavailableView(archived ? "暂无已归档目标":"规划一个长期目标",systemImage:"target",description:Text("新建目标，划分阶段，再关联任务。例如将书稿写作分为资料搜集、撰写、校订。"))
                    }
                }
            }
        }.onChange(of:store.searchTarget,initial:true){
            if let g=store.data.objectives.first(where:{$0.id==store.searchTarget}) {review=false;archived=g.archived;selected=g.id;store.searchTarget=nil}
        }.sheet(item:$editing){g in
            GoalEditor(goal:g,existing:store.data.objectives.contains{$0.id==g.id}){v in
                store.data.updateGoal(v);selected=v.id;archived=v.archived;review=false
            }
        }
    }
}

struct GoalEditor:View {
    @State var goal:LongGoal
    let existing:Bool
    let save:(LongGoal)->Void
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack {
            Text(existing ? "编辑目标":"新建目标").font(.title2.bold())
            Form{
                TextField("名称",text:$goal.name)
                Toggle("列入科研项目",isOn:Binding(get:{goal.research==true},set:{goal.research=$0}))
                TextField("说明",text:$goal.note,axis:.vertical).lineLimit(2...5)
                Toggle("设置目标日期",isOn:Binding(get:{goal.deadline != nil},set:{goal.deadline=$0 ? Date():nil}))
                if let date=Binding($goal.deadline) {DatePicker("目标日期",selection:date,displayedComponents:.date)}
                Section("阶段"){
                    ForEach($goal.phases){$p in
                        HStack{
                            TextField("阶段名称",text:$p.title)
                            Button{let id=p.id;goal.phases.removeAll{$0.id==id}}label:{Image(systemName:"minus.circle")}.disabled(goal.phases.count==1)
                        }
                    }
                    Button("添加阶段"){goal.phases.append(GoalPhase(title:""))}
                    Text("移除阶段仅解除任务关联。归档后仍可在已归档列表中恢复。").foregroundStyle(.secondary).font(.caption)
                }
                if existing {Toggle("归档目标",isOn:$goal.archived)}
            }.formStyle(.grouped)
            HStack{
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){save(goal);dismiss()}.keyboardShortcut(.defaultAction)
                    .disabled(goal.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || goal.phases.contains{$0.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty})
            }
        }.padding(20).frame(width:490,height:540)
    }
}

struct GoalDetail:View {
    @ObservedObject var store:Store
    let goal:LongGoal
    let edit:()->Void
    @State private var item:Todo?
    @State private var phase:GoalPhase?
    @State private var title=""
    @State private var query=""
    var body:some View {
        let tasks=goal.tasks(store.data.items)
        let completed=tasks.filter{$0.completed != nil}.count
        return ScrollView {
            VStack(alignment:.leading,spacing:17){
                HStack{
                    Text(goal.name).font(.title.bold())
                    Spacer()
                    Button("编辑目标",action:edit)
                }
                if !goal.note.isEmpty {Text(goal.note).textSelection(.enabled)}
                HStack{
                    Text("\(100*completed/max(1,tasks.count))%").font(.largeTitle.bold()).foregroundStyle(.teal)
                    Text("已完成 \(completed) / \(tasks.count) 项")
                    Spacer()
                    if let date=goal.deadline {
                        Label(date.formatted(date:.abbreviated,time:.omitted),systemImage:"calendar")
                            .foregroundStyle(date<Civil.cal.startOfDay(for:Date()) && completed<tasks.count ? Color.orange:.secondary)
                    }
                }.padding(18).background(.teal.opacity(0.09),in:RoundedRectangle(cornerRadius:14))
                if !tasks.isEmpty {ProjectChart(store:store,tasks:tasks)}
                ForEach(goal.phases){p in
                    section(p,tasks.filter{$0.phase==p.id})
                }
            }.padding(24)
        }
        .sheet(item:$item){t in TaskSheet(store:store,original:t)}
        .sheet(item:$phase){p in
            VStack(alignment:.leading,spacing:16){
                Text(p.title).font(.title2.bold())
                HStack{
                    TextField("新任务名称",text:$title)
                    Button("创建并关联"){
                        var task=Todo.parse(title)
                        task.phase=p.id
                        store.data.items.insert(task,at:0)
                        phase=nil
                    }.disabled(title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
                Divider()
                TextField("搜索未关联目标的任务",text:$query)
                List(store.data.items.filter{!$0.trashed && $0.phase==nil && (query.isEmpty || $0.title.localizedStandardContains(query))}){t in
                    HStack{
                        Text(t.title).strikethrough(t.completed != nil)
                        Spacer()
                        Button("关联"){if let i=store.data.items.firstIndex(where:{$0.id==t.id}){store.data.items[i].phase=p.id}}
                    }
                }
                Button("完成"){phase=nil}.keyboardShortcut(.cancelAction)
            }.padding(22).frame(width:500,height:450)
        }
    }
    private func section(_ p:GoalPhase,_ tasks:[Todo])->some View {
        VStack(alignment:.leading,spacing:12){
            HStack{
                Text(p.title).font(.title3.bold())
                Text("\(tasks.filter{$0.completed != nil}.count) / \(tasks.count)").foregroundStyle(.secondary)
                Spacer()
                if !goal.archived {Button("添加任务",systemImage:"plus"){title="";query="";phase=p}}
            }
            Divider()
            if tasks.isEmpty {Text("尚未关联任务").foregroundStyle(.secondary)}
            ForEach(tasks){t in
                HStack{
                    Button{store.data.setCompleted([t.id],t.completed==nil)}label:{Image(systemName:t.completed==nil ? "circle":"checkmark.circle.fill").foregroundStyle(.teal)}
                    Button{item=t}label:{Text(t.title).strikethrough(t.completed != nil).lineLimit(2)}
                    Spacer()
                    if let due=t.due {Text(due.formatted(date:.abbreviated,time:.omitted)).foregroundStyle(.secondary)}
                    Button{if let i=store.data.items.firstIndex(where:{$0.id==t.id}){store.data.items[i].phase=nil}}label:{Image(systemName:"minus.circle")}.help("解除关联，保留任务")
                }.buttonStyle(.plain)
            }
        }.padding(16).background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:14))
    }
}
