import SwiftUI

extension Archive {
    mutating func transferTask(_ id:UUID,in project:UUID,to phase:UUID)->Bool {
        guard let goal=objectives.first(where:{$0.id==project && !$0.archived}),
              goal.phases.contains(where:{$0.id==phase}),
              let row=goal.tasks(items).first(where:{$0.id==id}),row.phase != phase else{return false}
        var group:Set<UUID>=[id]
        for task in items where task.phase==row.phase && task.projectParent==id && !task.trashed {group.insert(task.id)}
        for i in items.indices where group.contains(items[i].id) {
            items[i].phase=phase
            if items[i].id==id {items[i].projectParent=nil}
        }
        if var refs=projectResources {
            for i in refs.indices where refs[i].project==project && refs[i].task.map({group.contains($0)})==true {
                refs[i].phase=phase
            }
            projectResources=refs
        }
        return true
    }
}
@MainActor extension Store {
    func moveProjectTask(_ id:UUID,_ goal:LongGoal,_ phase:GoalPhase)->Bool {
        var db=data
        guard db.transferTask(id,in:goal.id,to:phase.id),commit(db) else{return false}
        feedback("已移至 "+goal.phaseName(phase)+" · 可撤销")
        return true
    }
}
struct ProjectTaskGrip:View {
    @ObservedObject var store:Store
    let goal:LongGoal
    let row:Todo
    var body:some View {
        if !goal.archived {
            Image(systemName:"circle.grid.2x2.fill").font(.caption).foregroundStyle(.secondary)
                .frame(width:21,height:23).contentShape(Rectangle())
                .draggable("project-task:"+row.id.uuidString){Text(row.title).padding(10)}
                .help(row.projectParent==nil ? "拖到另一个阶段，子任务随之移动。右键选择目标阶段。":"单独移至其他阶段后成为独立任务，右键选择目标阶段。")
                .contextMenu{
                    TaskSkipActions(store:store,task:row)
                    Text(row.projectParent==nil ? "移至阶段（包含子任务）":"移为独立任务")
                    ForEach(goal.phases.filter{$0.id != row.phase}){p in
                        Button(goal.phaseName(p)){_=store.moveProjectTask(row.id,goal,p)}
                    }
                }
        }
    }
}

struct ProjectTree:View {
    @ObservedObject var store:Store
    let goal:LongGoal
    let tasks:[Todo]
    let open:(Todo)->Void
    let library:(GoalPhase)->Void
    @State private var collapsed=Set<UUID>()
    @State private var phaseOnly=false
    @State private var target:UUID?
    private var foldKey:String {"projectTreeFold."+goal.id.uuidString}
    var body:some View {
        let totals=goal.totalsByPhase(tasks)
        let own=Dictionary(grouping:tasks,by:{$0.phase})
        let idsByPhase=own.mapValues{Set($0.filter{$0.projectParent==nil}.map(\.id))}
        let parents=Set(tasks.compactMap(\.projectParent))
        let roots=Set(goal.phases.compactMap(\.parentID))
        VStack(alignment:.leading,spacing:10){
            HStack{
                disclosure(goal.id)
                ProjectMark(goal:goal)
                Text(goal.name).font(.folio(20))
                Spacer()
                Button("全部展开"){collapsed=[];phaseOnly=false}
                Button("只看阶段"){collapsed=Set(goal.phases.filter{$0.parentID != nil || !roots.contains($0.id)}.map(\.id));phaseOnly=true}
                Button("只看主阶段"){phaseOnly=false;collapsed=Set(goal.phases.map(\.id))}
            }
            if !goal.archived {Text("拖动任务左侧的四点图标到阶段标题，或右键选择阶段。单独移动子任务后，它将成为独立任务。").font(.callout).foregroundStyle(.secondary)}
            if !collapsed.contains(goal.id) {
                LazyVStack(alignment:.leading,spacing:5){
                    ForEach(goal.visiblePhases(collapsed)){p in
                        let rows=own[p.id] ?? []
                        let all=totals[p.id] ?? []
                        let depth:CGFloat=p.parentID==nil ? 16:42
                        HStack{
                            if !rows.isEmpty || roots.contains(p.id){disclosure(p.id)}
                            else {Color.clear.frame(width:20,height:18)}
                            Image(systemName:"folder.fill").foregroundStyle(goal.projectColor)
                            Text(p.title).font(.headline).lineLimit(2)
                            if !all.isEmpty {
                                ProgressView(value:Double(all.filter{$0.completed != nil}.count),total:Double(all.count)).frame(width:86).tint(goal.projectColor)
                            }
                            Spacer()
                            Text("\(all.filter{$0.completed != nil}.count) / \(all.count)").monospacedDigit().foregroundStyle(.secondary)
                            Button("资料"){library(p)}
                        }.padding(9).background(goal.projectColor.opacity(target==p.id ? 0.25:0.075),in:RoundedRectangle(cornerRadius:8))
                            .dropDestination(for:String.self){values,_ in
                                guard let key=values.first,key.hasPrefix("project-task:"),let id=UUID(uuidString:String(key.dropFirst(13))),
                                      store.moveProjectTask(id,goal,p) else{return false}
                                phaseOnly=false;collapsed.remove(p.id)
                                return true
                            } isTargeted:{over in if over {target=p.id}else if target==p.id {target=nil}}
                            .padding(.leading,depth)
                        if !phaseOnly && !collapsed.contains(p.id){
                            ForEach(Todo.projectRows(rows)){t in
                                let child=t.projectParent.map{idsByPhase[p.id]?.contains($0)==true} ?? false
                                if !child || !collapsed.contains(t.projectParent ?? t.id) {
                                    HStack{
                                        if parents.contains(t.id){disclosure(t.id)}
                                        else {Color.clear.frame(width:20,height:18)}
                                        ProjectTaskGrip(store:store,goal:goal,row:t)
                                        Button{open(t)}label:{
                                            HStack{
                                                Image(systemName:t.completed != nil ? "checkmark.circle.fill":t.milestone==true ? "diamond.fill":"circle").foregroundStyle(goal.projectColor)
                                                Text(t.title).strikethrough(t.completed != nil).lineLimit(2)
                                                Spacer()
                                                if !t.materials.isEmpty {Image(systemName:"paperclip")}
                                                if let due=t.due {Text(ProjectReview.date(due)).foregroundStyle(.secondary)}
                                            }.contentShape(Rectangle())
                                        }.buttonStyle(.plain)
                                    }.padding(.vertical,4).padding(.leading,depth+(child ? 56:28)).padding(.trailing,12)
                                }
                            }
                        }
                    }
                }
            }
        }
        .onAppear{
            let saved=UserDefaults.standard.stringArray(forKey:foldKey) ?? []
            let valid=Set(goal.phases.map(\.id)+tasks.map(\.id)+[goal.id])
            collapsed=Set(saved.compactMap{UUID(uuidString:$0)}).intersection(valid)
            phaseOnly=saved.contains("phases")
        }
        .onChange(of:collapsed){saveFold()}
        .onChange(of:phaseOnly){saveFold()}
    }
    private func saveFold(){
        let keys=collapsed.map(\.uuidString).sorted()+(phaseOnly ? ["phases"]:[])
        UserDefaults.standard.set(keys,forKey:foldKey)
    }
    private func disclosure(_ id:UUID)->some View{
        Button{
            phaseOnly=false
            if collapsed.contains(id){collapsed.remove(id)}else{collapsed.insert(id)}
        }label:{Image(systemName:collapsed.contains(id) ? "chevron.right":"chevron.down").frame(width:20,height:18)}
            .buttonStyle(.plain).help(collapsed.contains(id) ? "展开":"折叠")
    }
}
