import SwiftUI

struct ProjectAgenda {
    struct Entry:Identifiable {
        let goal:LongGoal
        let task:Todo
        let phase:String
        let issue:String?
        var id:UUID {task.id}
    }
    var week=[Entry]()
    var milestones=[Entry]()
    var risks=[Entry]()
    init(_ summaries:[ProjectSummary],_ items:[Todo],now:Date){
        let today=Civil.cal.startOfDay(for:now)
        let limit=Civil.plus(today,7)
        let groups=Dictionary(grouping:items.filter{!$0.trashed && $0.phase != nil},by:{$0.phase!})
        for summary in summaries where !summary.goal.archived && !["已完成","已暂停"].contains(summary.status) {
            let goal=summary.goal
            let tasks=goal.phases.flatMap{groups[$0.id] ?? []}
            let names=Dictionary(uniqueKeysWithValues:goal.phases.map{($0.id,goal.phaseName($0))})
            let problems=Dictionary(uniqueKeysWithValues:ScheduleRisk.scan(goal,tasks,now:now).map{($0.id,$0.reasons)})
            for task in tasks where task.completed==nil {
                var reasons=problems[task.id] ?? []
                if task.milestone==true && task.due==nil {reasons.append("里程碑未排期")}
                let entry=Entry(goal:goal,task:task,phase:task.phase.flatMap{names[$0]} ?? "",issue:reasons.isEmpty ? nil:reasons.joined(separator:" · "))
                if let d=task.due,d>=today && d<limit {week.append(entry)}
                if task.milestone==true {milestones.append(entry)}
                if !reasons.isEmpty {risks.append(entry)}
            }
        }
        func ordered(_ a:Entry,_ b:Entry)->Bool {
            if a.task.due != b.task.due {return (a.task.due ?? .distantFuture)<(b.task.due ?? .distantFuture)}
            return a.task.priority<b.task.priority
        }
        week.sort(by:ordered);milestones.sort(by:ordered);risks.sort(by:ordered)
    }
    func rows(_ index:Int)->[Entry] {index==0 ? week:index==1 ? milestones:risks}
}

struct ProjectAgendaStrip:View {
    @ObservedObject var store:Store
    let summaries:[ProjectSummary]
    let now:Date
    let visit:(UUID)->Void
    @State private var mode=0
    @State private var expanded=false
    @State private var edit:Todo?
    var body:some View {
        let agenda=ProjectAgenda(summaries,store.data.items,now:now)
        let rows=agenda.rows(mode)
        VStack(alignment:.leading,spacing:10){
            HStack{
                Text("近期安排").font(.folio(18))
                Spacer()
                Picker("近期安排",selection:$mode){
                    Text("七日内 \(agenda.week.count)").tag(0)
                    Text("里程碑 \(agenda.milestones.count)").tag(1)
                    Text("风险 \(agenda.risks.count)").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width:340)
                Button(expanded ? "收起":"展开"){expanded.toggle()}.disabled(rows.count<2)
            }
            if rows.isEmpty {
                Text(["七日内暂无到期任务","暂无未完成的里程碑","暂无逾期、排期冲突或未排期的里程碑"][mode]).foregroundStyle(.secondary)
            } else if expanded {
                ScrollView{
                    LazyVStack(spacing:6){ForEach(rows){entry in line(entry)}}
                }.frame(height:min(155,CGFloat(rows.count)*54))
            } else if let row=rows.first {line(row)}
        }.padding(14).studySurface()
        .sheet(item:$edit){t in TaskSheet(store:store,original:t)}
    }
    private func line(_ row:ProjectAgenda.Entry)->some View{
        HStack(spacing:10){
            Button{edit=row.task}label:{
                HStack{
                    Image(systemName:row.task.milestone==true ? "diamond.fill":"circle").foregroundStyle(row.goal.projectColor)
                    VStack(alignment:.leading,spacing:3){
                        Text(row.task.title).font(.headline).lineLimit(1)
                        Text(row.issue ?? row.phase).font(.caption).lineLimit(1).foregroundStyle(row.issue==nil ? Color.secondary:Color.orange)
                    }
                    Spacer()
                    Text(row.task.due.map{ProjectReview.date($0)} ?? "未排期").monospacedDigit()
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(row.task.title+" · "+(row.issue ?? row.phase))
            Button{visit(row.goal.id)}label:{
                HStack{Text(row.goal.name).lineLimit(1);Image(systemName:"chevron.right")}.frame(maxWidth:160,alignment:.trailing)
            }.buttonStyle(.borderless).help("打开项目 · "+row.goal.name)
        }.padding(.vertical,4)
    }
}

struct ProjectFinish:View {
    @ObservedObject var store:Store
    let goal:LongGoal
    var body:some View {
        HStack{
            Image(systemName:"checkmark.seal.fill").foregroundStyle(goal.projectColor)
            Text("项目已完成").font(.headline)
            Text("可按项目名称登记成果，保存后在「教学与成果」查看。").foregroundStyle(.secondary)
            Spacer()
            ProjectOutputMenu(store:store,goal:goal)
        }.padding(14).studySurface()
    }
}

func projectAgendaChecks()throws {
    let day=Recess.date(20270104)!
    var goal=LongGoal(name:"书稿",deadline:Civil.plus(day,6))
    let child=goal.addChild(goal.phases[0].id,title:"校订")!
    var late=Todo(title:"核对史料",due:Civil.plus(day,-1))
    late.phase=child
    var milestone=Todo(title:"交稿",due:Civil.plus(day,6))
    milestone.phase=child;milestone.milestone=true
    var missing=Todo(title:"复审")
    missing.phase=goal.phases[0].id;missing.milestone=true
    var finished=Todo(title:"导论",due:day,completed:day);finished.phase=child
    let tasks=[late,milestone,missing,finished]
    let db=Archive(items:tasks,goals:[goal])
    let view=ProjectAgenda(db.projectIndex(now:day),tasks,now:day)
    precondition(view.week.map(\.id)==[milestone.id] && view.milestones.count==2 && view.risks.count==2)
    precondition(view.week.first?.phase.contains("校订")==true)
    let grid=GanttGrid(goal,tasks,.week,[],now:day)
    precondition(grid.risk(milestone)==nil && grid.risk(milestone.rescheduled(.body,1)!)=="超出项目期限")
    goal.archived=true
    precondition(ProjectAgenda([ProjectSummary(goal,tasks,day)],tasks,now:day).risks.isEmpty)
    let chapter=Chapter(name:"第一章",target:5000,words:100)
    var book=Manuscript(name:"书稿",baseline:100,daily:600,log:[20270104:200],chapters:[chapter])
    precondition(book.addWords(400,to:chapter.id,on:day,now:day))
    precondition(book.total==700 && book.chapters?.first?.words==500 && book.writingStats(day).met==1)
    let saved=book
    precondition(!book.addWords(1000000,to:chapter.id,on:day,now:day))
    precondition(!book.addWords(1,to:chapter.id,on:Civil.plus(day,1),now:day) && book==saved)
    let record=book.outputDraft()
    precondition(record.link==book.id && record.valid && !record.credited)
    let restored=try JSONDecoder().decode(Manuscript.self,from:JSONEncoder().encode(book))
    precondition(restored==book)
    print("Project agenda checks passed: deadlines, risk, subphases, milestones, writing totals and output drafts")
}
