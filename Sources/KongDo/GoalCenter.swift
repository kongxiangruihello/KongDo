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
    @Environment(\.narrowDesk) private var narrow
    @State private var scheduling:Todo?
    @State private var rename:TitleTarget?
    @ObservedObject var store:Store
    let goal:LongGoal
    @Binding var viewMode:Int
    @State private var libraryPhase:UUID?
    @State private var scope=TaskScope.all
    @State private var taskQuery=""
    @State private var writing:UUID?
    @State private var inputs=[UUID:String]()
    @State private var batchError=""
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
        let totals=(viewMode==0 || viewMode==1) ? goal.totalsByPhase(tasks):[:]
        let summary=ProjectSummary(goal,tasks,Civil.cal.startOfDay(for:Date()))
        return VStack(alignment:.leading,spacing:12){
                HStack{
                    ProjectMark(goal:goal)
                    InlineTitle(store:store,target:.project(goal.id),value:goal.name,enabled:!goal.archived,editing:$rename){
                        Text(goal.name).font(.folio(25)).lineLimit(2).help(goal.name)
                    }
                    Spacer()
                    Text(summary.status).font(.callout.bold()).foregroundStyle(goal.projectColor)
                        .padding(.horizontal,12).padding(.vertical,5).background(goal.projectColor.opacity(0.1),in:Capsule())
                    if summary.status != "已完成" || viewMode != 0 {ProjectOutputMenu(store:store,goal:goal)}
                    Button("编辑项目",action:edit)
                }
                Picker("项目视图",selection:$viewMode){
                    Text("概览").tag(0)
                    Text("导航树").tag(5)
                    Text("任务列表").tag(1)
                    Text("项目日历").tag(6)
                    Text("时间线").tag(2)
                    Text("资料库").tag(3)
                    Text("统计与复盘").tag(4)
                }.pickerStyle(.segmented).labelsHidden()
                ScrollView {
                VStack(alignment:.leading,spacing:16){
                if viewMode==0 {
                    if summary.status=="已完成" {ProjectFinish(store:store,goal:goal)}
                    Text("项目目标").font(.folio(18))
                    Text(goal.note.isEmpty ? "点击「编辑项目」填写预期成果与说明。" : goal.note).textSelection(.enabled)
                    ProjectMetrics(store:store,goal:goal,summary:summary){viewMode=4}
                    ProjectConnections(store:store,goal:goal,page:$viewMode)
                    if let date=goal.deadline {Label("项目截止日 "+ProjectReview.date(date),systemImage:"calendar")}
                    if !goal.archived {
                        ProjectWarnings(goal:goal,tasks:tasks,open:{scheduling=$0},edit:edit)
                    }
                    overview(tasks,totals)
                } else if viewMode==5 {
                    ProjectTree(store:store,goal:goal,tasks:tasks,open:{item=$0},library:{libraryPhase=$0.id;viewMode=3})
                } else if viewMode==6 {
                    ProjectCalendar(goal:goal,tasks:tasks,open:{item=$0},edit:edit)
                } else if viewMode==1 {
                    taskList(tasks,totals)
                } else if viewMode==4 {
                    ProjectReviewView(store:store,goal:goal)
                } else if viewMode==3 {
                    ProjectLibrary(store:store,goal:goal,phase:$libraryPhase)
                } else if tasks.isEmpty {
                    Button("先在任务列表中添加任务"){viewMode=1}
                } else {
                    ProjectChart(store:store,goal:goal,tasks:tasks)
                }
                }.padding(.bottom,22).frame(maxWidth:.infinity,alignment:.leading)
                }.id(viewMode)
        }.padding(.horizontal,24).padding(.top,14)
        .sheet(item:$scheduling){t in ProjectSchedule(store:store,task:t,tasks:tasks)}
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
                    TextField("批量添加，每行一项",text:$title,axis:.vertical).lineLimit(2...6)
                    Button("创建并关联"){
                        do {
                            _=try store.captureLines(title,phase:p.id,today:false)
                            phase=nil;title="";scope = .all;taskQuery="";folded.remove(p.id)
                        } catch {batchError=error.localizedDescription}
                    }.disabled(title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
                Divider()
                if !batchError.isEmpty {Text(batchError).foregroundStyle(.orange)}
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
                    if !goal.archived {Button("添加任务"){title="";query="";batchError="";phase=p}}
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
        }.studyPanel()
    }
    private func regroup(_ id:UUID,_ parent:UUID?)->Bool {
        var db=store.data
        guard var current=db.objectives.first(where:{$0.id==goal.id}),
              current.reparent(id,under:parent) else {
            store.feedback("请选择不同的主阶段，带子阶段的主阶段不能降级")
            return false
        }
        db.updateGoal(current)
        guard store.commit(db) else{return false}
        if let parent {folded.remove(parent)}
        folded.remove(id)
        return true
    }
    private func taskList(_ tasks:[Todo],_ totals:[UUID:[Todo]])->some View {
        let result=PhaseResults(goal:goal,tasks:tasks,scope:scope,query:taskQuery,folded:folded)
        let parents=Dictionary(uniqueKeysWithValues:tasks.map{($0.id,$0)})
        return VStack(alignment:.leading,spacing:12){
            HStack(spacing:12){
                ProjectFindField(text:$taskQuery,prompt:"搜索阶段、任务、标签和备注")
                Picker("筛选",selection:$scope){
                    ForEach(TaskScope.allCases,id:\.self){Text($0.rawValue).tag($0)}
                }.pickerStyle(.segmented).labelsHidden().frame(width:310)
                Text("\(result.count) / \(tasks.count)").monospacedDigit().foregroundStyle(.secondary)
                Button(folded.isEmpty ? "全部折叠":"全部展开"){
                    folded=folded.isEmpty ? Set(goal.phases.map(\.id)):[]
                }
            }
            if !goal.archived {
                HStack{
                    Text("拖动阶段至").foregroundStyle(.secondary)
                    PhaseDestination(label:"升为主阶段"){regroup($0,nil)}
                    ScrollView(.horizontal,showsIndicators:true){
                        HStack{
                            ForEach(goal.phases.filter{$0.parentID==nil}){root in
                                PhaseDestination(label:"归入 "+root.title){regroup($0,root.id)}
                            }
                        }.padding(2)
                    }
                }
            }
            if result.visible.isEmpty {
                ContentUnavailableView{
                    Label("未找到匹配的任务",systemImage:"magnifyingglass")
                } description:{Text("试试其他关键词或任务状态。")} actions:{
                    Button("清除筛选"){taskQuery="";scope = .all;folded=[]}
                }
            }
            LazyVStack(alignment:.leading,spacing:10){
                ForEach(result.visible){p in
                    section(p,result.rows[p.id] ?? [],totals[p.id] ?? [],parents)
                        .padding(.leading,p.parentID==nil ? 0:24)
                        .deskDrop(goal.projectColor){values,_ in
                            if let key=values.first,key.hasPrefix("project-task:"),let id=UUID(uuidString:String(key.dropFirst(13))){
                                guard store.moveProjectTask(id,goal,p) else{return false}
                                folded.remove(p.id)
                                return true
                            }
                            guard !goal.archived,let key=values.first,key.hasPrefix("phase:"),let source=UUID(uuidString:String(key.dropFirst(6))) else{return false}
                            var g=goal
                            if let row=g.phases.first(where:{$0.id==source}),row.parentID != nil,row.parentID != p.parentID {
                                return regroup(source,p.parentID ?? p.id)
                            }
                            guard g.movePhase(source,to:p.id) else{return false}
                            store.data.updateGoal(g)
                            return true
                        }
                }
            }
        }.onChange(of:taskQuery){folded=[]}.onChange(of:scope){folded=[]}
    }
    private func section(_ p:GoalPhase,_ tasks:[Todo],_ aggregate:[Todo],_ parents:[UUID:Todo])->some View {
        return VStack(alignment:.leading,spacing:12){
            HStack{
                if !goal.archived {
                    Image(systemName:"line.3.horizontal").padding(5).contentShape(Rectangle())
                        .draggable("phase:"+p.id.uuidString).help("拖至同级排序，拖至上方更改层级，主阶段携带子阶段移动")
                }
                Button{
                    if folded.contains(p.id){folded.remove(p.id)}else{folded.insert(p.id)}
                }label:{Image(systemName:folded.contains(p.id) ? "chevron.right":"chevron.down")}.buttonStyle(.plain)
                InlineTitle(store:store,target:.phase(goal.id,p.id),value:p.title,enabled:!goal.archived,editing:$rename){
                    Text(p.outlineName).font(.folio(18)).lineLimit(2).help(goal.phaseName(p))
                }
                Text("\(aggregate.filter{$0.completed != nil}.count) / \(aggregate.count)").foregroundStyle(.secondary)
                Spacer()
                if !goal.archived {
                    if p.parentID==nil {Button("添加子阶段",systemImage:"arrow.turn.down.right"){newChild=p}.labelStyle(DeskActionLabel(short:narrow)).help("添加子阶段")}
                    Button("添加任务",systemImage:"plus"){
                        scope = .all;taskQuery="";folded.remove(p.id);writing=p.id
                    }.labelStyle(DeskActionLabel(short:narrow)).buttonStyle(.borderedProminent).help("添加任务")
                    Menu{
                        if p.parentID != nil {Button("升为主阶段"){_=regroup(p.id,nil)}}
                        if !goal.phases.contains(where:{$0.parentID==p.id}) {
                            Menu("移至主阶段"){
                                ForEach(goal.phases.filter{$0.parentID==nil && $0.id != p.id && $0.id != p.parentID}){root in
                                    Button(root.title){_=regroup(p.id,root.id)}
                                }
                            }
                        }
                        Button("批量添加或关联已有任务"){title="";batchError="";query="";phase=p}
                        Button("阶段资料"){libraryPhase=p.id;viewMode=3}
                        Button("添加里程碑"){draft=Todo(title:"",due:goal.deadline ?? Date(),phase:p.id,milestone:true)}
                    }label:{Image(systemName:"ellipsis.circle")}.menuStyle(.borderlessButton).fixedSize().help("批量添加、资料与里程碑")
                }
            }
            if !folded.contains(p.id) {
            Divider()
            if writing==p.id && !goal.archived {
                PhaseEntry(store:store,phase:p,text:Binding(get:{inputs[p.id] ?? ""},set:{inputs[p.id]=$0}),close:{writing=nil})
            }
            if tasks.isEmpty && writing != p.id && scope == .all && taskQuery.isEmpty {Text(aggregate.isEmpty ? "尚未关联任务":"任务见下方子阶段").foregroundStyle(.secondary)}
            LazyVStack(spacing:8){
            ForEach(Todo.projectRows(tasks)){t in
                let parent=t.projectParent.flatMap{parents[$0]}.flatMap{$0.phase==p.id ? $0:nil}
                HStack{
                    ProjectTaskGrip(store:store,goal:goal,row:t)
                    if let parent {Image(systemName:"arrow.turn.down.right").help(parent.title).padding(.leading,20)}
                    if t.milestone==true {Image(systemName:"diamond.fill").foregroundStyle(.orange)}
                    Button{store.data.setCompleted([t.id],t.completed==nil)}label:{Image(systemName:t.completed==nil ? "circle":"checkmark.circle.fill").foregroundStyle(.teal)}
                    InlineTitle(store:store,target:.task(t.id),value:t.title,enabled:!goal.archived,editing:$rename){
                        Button{item=t}label:{Text(t.title).strikethrough(t.completed != nil).lineLimit(2).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())}.help(t.title)
                    }
                    Spacer()
                    if let due=t.due {Text(due.formatted(date:.abbreviated,time:.omitted)).foregroundStyle(TaskScope.late.includes(t,Date()) ? Color.red:Color.secondary)}
                    if !goal.archived {
                        Button{scheduling=t}label:{
                            Image(systemName:t.predecessor==nil ? "calendar.badge.clock":"link")
                                .frame(width:22,height:22)
                        }.help(t.predecessor.flatMap{parents[$0]}.map{"前置任务 · "+$0.title} ?? "设置排期与前置任务")
                    }
                    ProjectTaskActions(store:store,row:t)
                    if !goal.archived && t.projectParent==nil && t.milestone != true {
                        Button{draft=Todo(title:"",due:t.due ?? Date(),phase:p.id,projectParent:t.id)}label:{Image(systemName:"plus.circle")}.help("添加独立子任务")
                    }
                    Button{if let i=store.data.items.firstIndex(where:{$0.id==t.id}){store.data.items[i].phase=nil;store.data.items[i].projectParent=nil}}label:{Image(systemName:"minus.circle")}.help("解除关联，保留任务")
                }.buttonStyle(.plain)
            }
            }
            }
        }.studyPanel()
    }
}
