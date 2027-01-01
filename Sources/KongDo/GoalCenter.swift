import SwiftUI

struct GoalEditor:View {
    @State var goal:LongGoal
    let existing:Bool
    let folders:[ProjectFolder]
    let save:(LongGoal)->Void
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack {
            Text(existing ? "编辑项目":"新建项目").font(.title2.bold())
            Form{
                TextField("名称",text:$goal.name)
                ProjectOptions(goal:$goal,folders:folders)
                Toggle("列入科研项目",isOn:Binding(get:{goal.research==true},set:{goal.research=$0}))
                TextField("项目目标与说明",text:$goal.note,axis:.vertical).lineLimit(2...5)
                Toggle("设置目标日期",isOn:Binding(get:{goal.deadline != nil},set:{goal.deadline=$0 ? Date():nil}))
                if let date=Binding($goal.deadline) {DatePicker("目标日期",selection:date,displayedComponents:.date)}
                Section("阶段"){
                    ForEach($goal.phases){$p in
                        HStack{
                            if p.parentID != nil {Image(systemName:"arrow.turn.down.right").foregroundStyle(.secondary).padding(.leading,18)}
                            TextField(p.parentID==nil ? "阶段名称":"子阶段名称",text:$p.title)
                            if p.parentID==nil {
                                Button("添加子阶段"){goal.addChild(p.id,title:"")}.buttonStyle(.borderless)
                            }
                            Button{goal.removePhase(p.id)}label:{Image(systemName:"minus.circle")}.disabled(goal.phases.count==1)
                        }
                    }
                    HStack{
                        Button("添加阶段"){goal.phases.append(GoalPhase(title:""))}
                        Menu("添加子阶段"){
                            ForEach(goal.phases.filter{$0.parentID==nil}){root in
                                Button(root.title.isEmpty ? "未命名阶段":root.title){goal.addChild(root.id,title:"")}
                            }
                        }.fixedSize()
                    }
                    Text("移除阶段会解除直属任务的关联，子阶段升为独立阶段并保留任务。").foregroundStyle(.secondary).font(.caption)
                }
                if existing {Toggle("归档项目",isOn:$goal.archived)}
            }.formStyle(.grouped)
            HStack{
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){save(goal);dismiss()}.keyboardShortcut(.defaultAction)
                    .disabled(goal.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || goal.phases.contains{$0.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty})
            }
        }.padding(20).frame(width:540,height:600)
    }
}

struct GoalDetail:View {
    @ObservedObject var store:Store
    let goal:LongGoal
    @State private var viewMode=0
    @State private var libraryPhase:UUID?
    @State private var pendingOnly=false
    @State private var folded=Set<UUID>()
    @State private var draft:Todo?
    let edit:()->Void
    @State private var item:Todo?
    @State private var phase:GoalPhase?
    @State private var newChild:GoalPhase?
    @State private var title=""
    @State private var query=""
    var body:some View {
        let tasks=goal.tasks(store.data.items)
        let grouped=Dictionary(grouping:tasks,by:{$0.phase})
        let totals=goal.totalsByPhase(tasks)
        let completed=tasks.filter{$0.completed != nil}.count
        let summary=ProjectSummary(goal,tasks,Civil.cal.startOfDay(for:Date()))
        return ScrollView {
            VStack(alignment:.leading,spacing:17){
                HStack{
                    ProjectMark(goal:goal)
                    Text(goal.name).font(.folio(25)).lineLimit(2)
                    Spacer()
                    Text(summary.status).font(.callout.bold()).foregroundStyle(goal.projectColor)
                        .padding(.horizontal,12).padding(.vertical,5).background(goal.projectColor.opacity(0.1),in:Capsule())
                    Button("编辑项目",action:edit)
                }
                Picker("项目视图",selection:$viewMode){
                    Text("概览").tag(0)
                    Text("任务列表").tag(1)
                    Text("时间线").tag(2)
                    Text("资料库").tag(3)
                    Text("统计与复盘").tag(4)
                }.pickerStyle(.segmented).labelsHidden()
                if viewMode==0 {
                    Text("项目目标").font(.folio(18))
                    Text(goal.note.isEmpty ? "点击「编辑项目」填写预期成果与说明。" : goal.note).textSelection(.enabled)
                HStack{
                    Text("\(100*completed/max(1,tasks.count))%").font(.largeTitle.bold()).foregroundStyle(.teal)
                    VStack(alignment:.leading){
                        Text("已完成 \(completed) / \(tasks.count) 项")
                        ProgressView(value:summary.ratio).tint(goal.projectColor).frame(maxWidth:230)
                    }
                    Spacer()
                    if let date=goal.deadline {
                        Label(date.formatted(date:.abbreviated,time:.omitted),systemImage:"calendar")
                            .foregroundStyle(summary.late ? Color.orange:.secondary)
                    }
                }.padding(18).background(.teal.opacity(0.09),in:RoundedRectangle(cornerRadius:14))
                    overview(tasks,totals)
                } else if viewMode==1 {
                    Toggle("仅显示未完成任务",isOn:$pendingOnly).toggleStyle(.switch)
                    ForEach(goal.visiblePhases(folded)){p in
                        section(p,grouped[p.id] ?? [],totals[p.id] ?? [])
                            .padding(.leading,p.parentID==nil ? 0:28)
                            .dropDestination(for:String.self){values,_ in
                                guard !goal.archived,let key=values.first,key.hasPrefix("phase:"),let source=UUID(uuidString:String(key.dropFirst(6))) else{return false}
                                var g=goal
                                guard g.movePhase(source,to:p.id) else{return false}
                                store.data.updateGoal(g)
                                return true
                            }
                    }
                } else if viewMode==4 {
                    ProjectReviewView(store:store,goal:goal)
                } else if viewMode==3 {
                    ProjectLibrary(store:store,goal:goal,phase:$libraryPhase)
                } else if tasks.isEmpty {
                    Button("先在任务列表中添加任务"){viewMode=1}
                } else {
                    ProjectChart(store:store,goal:goal,tasks:tasks)
                }
            }.padding(24)
        }
        .sheet(item:$newChild){parent in
            SubphaseForm(parent:parent){name in
                var current=goal
                guard current.addChild(parent.id,title:name) != nil else{return}
                store.data.updateGoal(current)
                folded.remove(parent.id)
            }
        }
        .sheet(item:$draft){t in ProjectTaskForm(store:store,task:t)}
        .sheet(item:$item){t in TaskSheet(store:store,original:t)}
        .sheet(item:$phase){p in
            VStack(alignment:.leading,spacing:16){
                Text(goal.phaseName(p)).font(.title2.bold())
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
                TextField("搜索未关联项目的任务",text:$query)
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
    private func overview(_ tasks:[Todo],_ groups:[UUID:[Todo]])->some View {
        let pending=tasks.filter{$0.completed==nil}.sorted{($0.due ?? .distantFuture)<($1.due ?? .distantFuture)}
        let today=Civil.cal.startOfDay(for:Date())
        let late=pending.filter{($0.due ?? .distantFuture)<today}
        return VStack(alignment:.leading,spacing:14){
            HStack{
                Text("阶段进度").font(.title3.bold())
                Spacer()
                Text("待办 \(pending.count)   ·   逾期 \(late.count)").monospacedDigit()
                    .foregroundStyle(late.isEmpty ? Color.secondary : Color.orange)
                Button("管理任务"){viewMode=1}
            }
            ForEach(goal.phases){p in
                let rows=groups[p.id] ?? []
                let done=rows.filter{$0.completed != nil}.count
                HStack{
                    Text(p.outlineName).frame(maxWidth:.infinity,alignment:.leading)
                    ProgressView(value:Double(done),total:Double(max(1,rows.count))).frame(width:150)
                    Text("\(done) / \(rows.count)").monospacedDigit().frame(minWidth:60)
                    if !goal.archived {Button("添加任务"){title="";query="";phase=p}}
                }
            }
            Divider()
            if tasks.contains(where:{$0.milestone==true}) {
                Text("里程碑").font(.folio(18))
                ForEach(tasks.filter{$0.milestone==true}.sorted{($0.due ?? .distantFuture)<($1.due ?? .distantFuture)}){t in
                    Button{item=t}label:{
                        HStack{
                            Image(systemName:"diamond.fill").foregroundStyle(t.completed==nil ? Color.orange:Color.teal)
                            Text(t.title).strikethrough(t.completed != nil)
                            Spacer()
                            Text(t.due?.formatted(date:.abbreviated,time:.omitted) ?? "未排期")
                        }
                    }.buttonStyle(.plain)
                }
                Divider()
            }
            Text("待办任务 · 按截止日期").font(.headline)
            if pending.isEmpty {Text(tasks.isEmpty ? "在阶段中添加第一项任务。" : "所有任务已完成。").foregroundStyle(.secondary)}
            ForEach(Array(pending.prefix(5))){t in
                Button{item=t}label:{
                    HStack{
                        Text(t.title).lineLimit(1)
                        Spacer()
                        Text(t.due?.formatted(date:.abbreviated,time:.omitted) ?? "未排期")
                            .foregroundStyle((t.due ?? .distantFuture)<today ? Color.orange : Color.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.padding(18).background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:14))
    }
    private func section(_ p:GoalPhase,_ tasks:[Todo],_ aggregate:[Todo])->some View {
        let parents=Dictionary(uniqueKeysWithValues:tasks.map{($0.id,$0)})
        return VStack(alignment:.leading,spacing:12){
            HStack{
                if !goal.archived {
                    Image(systemName:"line.3.horizontal").padding(5).contentShape(Rectangle())
                        .draggable("phase:"+p.id.uuidString).help("拖至同级阶段排序，父阶段携带子阶段移动")
                }
                Button{
                    if folded.contains(p.id){folded.remove(p.id)}else{folded.insert(p.id)}
                }label:{Image(systemName:folded.contains(p.id) ? "chevron.right":"chevron.down")}.buttonStyle(.plain)
                Text(p.outlineName).font(.title3.bold()).lineLimit(2)
                Text("\(aggregate.filter{$0.completed != nil}.count) / \(aggregate.count)").foregroundStyle(.secondary)
                Spacer()
                if !goal.archived {
                    if p.parentID==nil {Button("添加子阶段"){newChild=p}}
                    Button("资料",systemImage:"folder"){libraryPhase=p.id;viewMode=3}
                    Button("里程碑",systemImage:"diamond"){draft=Todo(title:"",due:goal.deadline ?? Date(),phase:p.id,milestone:true)}
                }
                if !goal.archived {Button("添加任务",systemImage:"plus"){title="";query="";phase=p}}
            }
            if !folded.contains(p.id) {
            Divider()
            if tasks.isEmpty {Text(aggregate.isEmpty ? "尚未关联任务":"任务见下方子阶段").foregroundStyle(.secondary)}
            if pendingOnly && !tasks.isEmpty && tasks.allSatisfy({$0.completed != nil}) {Text("直属任务已完成").foregroundStyle(.secondary)}
            ForEach(Todo.projectRows(tasks).filter{!pendingOnly || $0.completed==nil}){t in
                let parent=t.projectParent.flatMap{parents[$0]}
                HStack{
                    if let parent {Image(systemName:"arrow.turn.down.right").help(parent.title).padding(.leading,20)}
                    if t.milestone==true {Image(systemName:"diamond.fill").foregroundStyle(.orange)}
                    Button{store.data.setCompleted([t.id],t.completed==nil)}label:{Image(systemName:t.completed==nil ? "circle":"checkmark.circle.fill").foregroundStyle(.teal)}
                    Button{item=t}label:{Text(t.title).strikethrough(t.completed != nil).lineLimit(2)}
                    Spacer()
                    if let due=t.due {Text(due.formatted(date:.abbreviated,time:.omitted)).foregroundStyle(.secondary)}
                    ProjectTaskActions(store:store,row:t)
                    if !goal.archived && parent==nil && t.milestone != true {
                        Button{draft=Todo(title:"",due:t.due ?? Date(),phase:p.id,projectParent:t.id)}label:{Image(systemName:"plus.circle")}.help("添加独立子任务")
                    }
                    Button{if let i=store.data.items.firstIndex(where:{$0.id==t.id}){store.data.items[i].phase=nil;store.data.items[i].projectParent=nil}}label:{Image(systemName:"minus.circle")}.help("解除关联，保留任务")
                }.buttonStyle(.plain)
            }
            }
        }.padding(16).background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:14))
    }
}
