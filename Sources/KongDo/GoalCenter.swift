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
                            TextField("阶段名称",text:$p.title)
                            Button{let id=p.id;goal.phases.removeAll{$0.id==id}}label:{Image(systemName:"minus.circle")}.disabled(goal.phases.count==1)
                        }
                    }
                    Button("添加阶段"){goal.phases.append(GoalPhase(title:""))}
                    Text("移除阶段仅解除任务关联。归档后仍可在已归档列表中恢复。").foregroundStyle(.secondary).font(.caption)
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
    @State private var pendingOnly=false
    let edit:()->Void
    @State private var item:Todo?
    @State private var phase:GoalPhase?
    @State private var title=""
    @State private var query=""
    var body:some View {
        let tasks=goal.tasks(store.data.items)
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
                    overview(tasks)
                } else if viewMode==1 {
                    Toggle("仅显示未完成任务",isOn:$pendingOnly).toggleStyle(.switch)
                    ForEach(goal.phases){p in
                        section(p,tasks.filter{$0.phase==p.id})
                    }
                } else if tasks.isEmpty {
                    Button("先在任务列表中添加任务"){viewMode=1}
                } else {
                    ProjectChart(store:store,tasks:tasks)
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
    private func overview(_ tasks:[Todo])->some View {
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
                let rows=tasks.filter{$0.phase==p.id}
                let done=rows.filter{$0.completed != nil}.count
                HStack{
                    Text(p.title).frame(maxWidth:.infinity,alignment:.leading)
                    ProgressView(value:Double(done),total:Double(max(1,rows.count))).frame(width:150)
                    Text("\(done) / \(rows.count)").monospacedDigit().frame(minWidth:60)
                    if !goal.archived {Button("添加任务"){title="";query="";phase=p}}
                }
            }
            Divider()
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
            if pendingOnly && !tasks.isEmpty && tasks.allSatisfy({$0.completed != nil}) {Text("本阶段已完成").foregroundStyle(.secondary)}
            ForEach(tasks.filter{!pendingOnly || $0.completed==nil}){t in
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
