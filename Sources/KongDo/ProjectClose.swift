import SwiftUI

extension Archive {
    func projectReport(_ g:LongGoal,now:Date)->String {
        let review=ProjectReview(g,self,.month,now:now)
        let tasks=g.tasks(items)
        let pending=tasks.filter{$0.isPending}
        let done=tasks.filter{$0.completed != nil}.count
        let outputs=records.filter{$0.link==g.id}
        let total=resourcesFor(g.id).count+tasks.reduce(0){$0+$1.materials.count}
        let stage=Dictionary(uniqueKeysWithValues:g.phases.map{($0.id,g.phaseName($0))})
        var lines=["# "+g.name+" · 项目完成报告","统计日期 "+ProjectReview.date(now),
                   "项目截止日 "+(g.deadline.map(ProjectReview.date) ?? "未设置"),
                   "已完成 \(done) / \(tasks.count) 项，未完成 \(pending.count) 项，其中逾期 \(review.overdue) 项。",
                   "累计专注 "+ProjectReview.elapsed(review.seconds)+"，资料关联 \(total) 条。",
                   "## 阶段进度与投入"]
        lines+=review.phases
        lines.append("## 关联成果")
        if outputs.isEmpty {lines.append("暂无关联成果。")}
        for r in outputs {lines.append(dayTitle(r.day)+" · "+r.subtype+" · "+r.title+" · "+r.stage)}
        lines.append("## 里程碑")
        if review.milestones.isEmpty {lines.append("未设置里程碑。")}
        for t in review.milestones {lines.append(t.title+" · "+(t.completed.map{"完成于 "+ProjectReview.date($0)} ?? "未完成"))}
        lines.append("## 未完成事项")
        if pending.isEmpty {lines.append("没有未完成事项。")}
        for t in pending {
            let name=t.phase.flatMap{stage[$0]} ?? ""
            lines.append(name+" · "+t.title+" · "+(t.due.map(ProjectReview.date) ?? "未排期"))
        }
        lines+=["## 统计口径","父阶段包含子阶段，项目合计不重复。累计专注仅统计已保存的任务专注时段，排除休息。归档不会自动完成任务。"]
        return lines.joined(separator:"\n\n")
    }
    mutating func saveProject(_ goal:LongGoal,now:Date=Date()){
        let wasArchived=objectives.first{$0.id==goal.id}?.archived ?? false
        updateGoal(goal)
        if goal.archived && !wasArchived {
            var saved=goal
            saved.closingReport=projectReport(goal,now:now)
            updateGoal(saved)
        }
    }
}

struct ProjectMetrics:View {
    @ObservedObject var store:Store
    let goal:LongGoal
    let summary:ProjectSummary
    let review:()->Void
    var body:some View {
        TimelineView(.periodic(from:.now,by:60)){tick in
            let r=ProjectReview(goal,store.data,.week,now:tick.date)
            let days=goal.deadline.map{GanttGrid.days(Civil.cal.startOfDay(for:tick.date),Civil.cal.startOfDay(for:$0))}
            Button(action:review){
                HStack(spacing:12){
                    metric("完成率 · \(summary.done)/\(summary.total)",summary.total==0 ? "—":"\(summary.done*100/summary.total)%",goal.projectColor)
                    metric("距截止日",days.map{$0<0 ? "已过 \(-$0) 天":$0==0 ? "今天":"\($0) 天"} ?? "未设置",.primary)
                    metric("逾期任务","\(r.overdue) 项",r.overdue>0 ? .orange:.primary)
                    metric("累计专注",ProjectReview.elapsed(r.seconds),.primary)
                    Image(systemName:"chevron.right").foregroundStyle(.secondary)
                }.padding(16).background(goal.projectColor.opacity(0.075),in:RoundedRectangle(cornerRadius:14))
            }.buttonStyle(.plain).help("查看统计与复盘")
        }
    }
    private func metric(_ title:String,_ text:String,_ color:Color)->some View {
        VStack(alignment:.leading,spacing:6){
            Text(title).font(.callout).foregroundStyle(.secondary)
            Text(text).font(.folio(21)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct ClosingReport:View {
    @ObservedObject var store:Store
    let goal:LongGoal
    @State private var expanded=false
    @State private var confirm=false
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack{
                Text("项目完成报告").font(.folio(19))
                Spacer()
                if !goal.archived {
                    Button("归档并保存报告"){confirm=true}
                }
            }
            if let saved=goal.closingReport {
                HStack{
                    Button(expanded ? "收起归档报告":"查看归档报告"){expanded.toggle()}
                    Text("保留最近一次归档时的记录").foregroundStyle(.secondary)
                    Spacer()
                    JournalExport(store:store,name:goal.name+"-归档报告",text:saved)
                }
                if expanded {Text(saved).textSelection(.enabled)}
            }
            HStack{
                Text("按当前数据生成完成报告").foregroundStyle(.secondary)
                Spacer()
                JournalExport(store:store,name:goal.name+"-项目完成报告",text:store.data.projectReport(goal,now:Date()))
            }
        }.deskCard()
        .alert("归档并保存当前报告？",isPresented:$confirm){
            Button("取消",role:.cancel){}
            Button("归档"){
                var db=store.data
                guard var current=db.objectives.first(where:{$0.id==goal.id}) else{return}
                current.archived=true
                db.saveProject(current)
                if store.commit(db){expanded=true}
            }
        } message:{Text("未完成的任务将保留。再次归档会更新上次归档报告。")}
    }
}

func projectWorkspaceChecks()throws {
    let first=Recess.date(20270101)!
    let a=GoalPhase(title:"收集"),b=GoalPhase(title:"写作")
    var g=LongGoal(name:"研究",deadline:Civil.plus(first,2),phases:[a,b])
    let sub=g.addChild(b.id,title:"初稿")!
    let row=Todo(title:"起草",due:Civil.plus(first,2),phase:a.id,projectStart:first)
    var child=Todo(title:"核对",phase:a.id,predecessor:row.id,projectParent:row.id)
    child.resources=[MaterialRef(name:"引文",address:"https://example.org/source")]
    child.blocks=[WorkBlock(start:first.addingTimeInterval(23*3600),minutes:90)]
    let other=LongGoal(name:"其他")
    var db=Archive(items:[row,child],goals:[g,other])
    db.putResource(ProjectResource(project:g.id,kind:.note,title:"笔记",phase:a.id,task:child.id))
    let before=db
    let invalid=db.transferTask(row.id,in:g.id,to:other.phases[0].id)
    precondition(!invalid && db==before)
    let moved=db.transferTask(row.id,in:g.id,to:sub)
    precondition(moved && db.items.allSatisfy{$0.phase==sub})
    precondition(db.items[1].projectParent==row.id && db.items[1].predecessor==row.id && db.libraryRows[0].phase==sub)
    let linked=ProjectAttachment.collect(db.items,goal:g,phase:b.id,query:"引文",kind:.web)
    precondition(linked.count==1 && linked[0].task.id==child.id)
    let movedAgain=db.transferTask(child.id,in:g.id,to:a.id)
    precondition(movedAgain && db.items[1].projectParent==nil && db.items[1].predecessor==row.id)
    let grid=ProjectMonth(g,db.items,month:first)
    precondition(grid.days.count==35 && grid.agenda[first]?.count==2 && grid.agenda[Civil.plus(first,1)]?.count==2)
    precondition(grid.agenda[Civil.plus(first,2)]?.count==2 && grid.unscheduled.isEmpty)
    var output=OutputRecord(.paper)
    output.title="关联论文";output.note="不公开";output.link=g.id;db.put(output)
    g.archived=true
    db.saveProject(g,now:first)
    let archived=db.objectives[0]
    let snapshot=archived.closingReport ?? ""
    precondition(snapshot.contains("关联论文") && snapshot.contains("核对") && !snapshot.contains("不公开"))
    let blocked=db.transferTask(row.id,in:g.id,to:a.id)
    precondition(!blocked && ProjectPattern(archived,db.items).goal.closingReport==nil)
    db.items[0].title="修改后"
    let saved=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(db)).validated()
    precondition(saved.objectives.first?.closingReport==snapshot && !snapshot.contains("修改后"))
    try JournalFile.make(snapshot,"docx").write(to:URL(fileURLWithPath:"project-close.docx"))
    print("Project workspace passed: task families, transfers, links, calendar spans, overnight blocks, archived report")
}
