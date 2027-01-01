import SwiftUI

extension LongGoal {
    mutating func reparent(_ id:UUID,under parent:UUID?)->Bool {
        guard !archived,validOutline,let index=phases.firstIndex(where:{$0.id==id}),
              phases[index].parentID != parent,!phases.contains(where:{$0.parentID==id}) else{return false}
        var rows=phases
        var moving=rows.remove(at:index)
        moving.parentID=parent
        if let parent {
            guard let root=rows.firstIndex(where:{$0.id==parent && $0.parentID==nil}) else{return false}
            let end=rows.dropFirst(root+1).firstIndex{$0.parentID==nil} ?? rows.count
            rows.insert(moving,at:end)
        } else {
            let end=rows.dropFirst(index).firstIndex{$0.parentID==nil} ?? rows.count
            rows.insert(moving,at:end)
        }
        phases=rows
        return true
    }
}

struct PhaseDestination:View {
    let label:String
    let receive:(UUID)->Bool
    @State private var highlighted=false
    var body:some View {
        Text(label).lineLimit(1).font(.callout).padding(.horizontal,12).padding(.vertical,6)
            .background(Color.accentColor.opacity(highlighted ? 0.24:0.07),in:Capsule())
            .overlay(Capsule().stroke(Color.accentColor.opacity(highlighted ? 1:0.35)))
            .dropDestination(for:String.self){values,_ in
                guard let key=values.first,key.hasPrefix("phase:"),let id=UUID(uuidString:String(key.dropFirst(6))) else{return false}
                return receive(id)
            } isTargeted:{highlighted=$0}
    }
}

struct ScheduleRisk:Identifiable {
    let task:Todo
    let reasons:[String]
    var id:UUID {task.id}
    static func scan(_ goal:LongGoal,_ tasks:[Todo],now:Date)->[Self] {
        let today=Civil.cal.startOfDay(for:now)
        let limit=goal.deadline.map{Civil.cal.startOfDay(for:$0)}
        let map=Dictionary(uniqueKeysWithValues:tasks.map{($0.id,$0)})
        return tasks.compactMap{row -> ScheduleRisk? in
            guard row.completed==nil,!row.trashed else{return nil}
            var reasons=[String]()
            if let end=row.finalDay {
                if end<today {reasons.append("任务已逾期")}
                if let limit,end>limit {reasons.append("超出项目期限")}
            }
            if let id=row.predecessor {
                if let prior=map[id] {
                    if prior.completed==nil {
                        if let end=prior.finalDay,let start=row.plannedDay ?? row.finalDay,end>start {
                            reasons.append("排期冲突 · "+prior.title)
                        } else if (row.plannedDay ?? row.finalDay ?? .distantFuture)<=today {
                            reasons.append("等待前置任务 · "+prior.title)
                        }
                    }
                } else {reasons.append("前置任务已移出项目或被删除")}
            }
            return reasons.isEmpty ? nil:ScheduleRisk(task:row,reasons:reasons)
        }.sorted{($0.task.due ?? .distantFuture)<($1.task.due ?? .distantFuture)}
    }
}

struct ProjectWarnings:View {
    let goal:LongGoal
    let tasks:[Todo]
    let open:(Todo)->Void
    let edit:()->Void
    @State private var expanded=false
    var body:some View {
        TimelineView(.periodic(from:.now,by:60)){tick in
            let issues=ScheduleRisk.scan(goal,tasks,now:tick.date)
            let summary=ProjectSummary(goal,tasks,Civil.cal.startOfDay(for:tick.date))
            if !issues.isEmpty || summary.late || summary.soon {
                VStack(alignment:.leading,spacing:10){
                    HStack{
                        Label("排期提醒 · "+String(issues.count)+" 项任务",systemImage:"exclamationmark.triangle")
                            .font(.headline).foregroundStyle(Color.orange)
                        Spacer()
                        if let days=summary.remaining,summary.late || summary.soon {
                            Button(days<0 ? "项目已延期 "+String(-days)+" 天":days==0 ? "项目今天到期":"项目还有 "+String(days)+" 天到期",action:edit)
                        }
                    }
                    ForEach(issues.prefix(expanded ? issues.count:3)){issue in
                        Button{open(issue.task)}label:{
                            HStack{
                                Text(issue.task.title).lineLimit(1)
                                Spacer()
                                Text(issue.reasons.joined(separator:" · ")).foregroundStyle(.secondary).lineLimit(2)
                                Image(systemName:"chevron.right")
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).help("修改排期或前置任务")
                    }
                    if issues.count>3 {Button(expanded ? "收起":"查看全部提醒"){expanded.toggle()}}
                }.padding(14).background(Color.orange.opacity(0.08),in:RoundedRectangle(cornerRadius:12))
            }
        }
    }
}

func flowChecks()throws {
    var goal=LongGoal(name:"研究",deadline:Date())
    let a=goal.phases[0].id,b=GoalPhase(title:"修订"),c=GoalPhase(title:"交稿")
    goal.phases += [b,c]
    let child=goal.addChild(a,title:"初稿")!
    let day=Civil.cal.startOfDay(for:Date())
    let t=Todo(title:"撰写",due:Civil.plus(day,2),phase:child)
    let u=Todo(title:"审稿",due:Civil.plus(day,-1),phase:b.id,predecessor:t.id)
    let tasks=[t,u]
    let rejected=goal.reparent(a,under:child)
    let moved=goal.reparent(child,under:b.id)
    let nested=goal.reparent(c.id,under:child)
    precondition(!rejected && moved && !nested && goal.validOutline)
    precondition(goal.totalsByPhase(tasks)[b.id]?.count==2 && goal.totalsByPhase(tasks)[a]==nil)
    let raised=goal.reparent(child,under:nil)
    let lowered=goal.reparent(c.id,under:child)
    precondition(raised && lowered && goal.validOutline && goal.tasks(tasks)==tasks)
    let risks=ScheduleRisk.scan(goal,tasks,now:day)
    precondition(risks.count==2 && risks.first?.reasons.count==2 && !t.allows(u.id,in:tasks))
    let saved=try JSONDecoder().decode(LongGoal.self,from:JSONEncoder().encode(goal))
    precondition(saved==goal && saved.validOutline)
    precondition(Module.goals.rawValue=="项目" && Module.landing("项目管理") == .goals)
    precondition(Module.landing("学术") == .academic && DeskCommand.choices(Archive(),"学术").first?.id == .module(.academic))
    precondition(DeskCommand.choices(Archive(),"登记成果").first?.id == .academic(7))
    precondition(DeskCommand.choices(Archive(),"工作回顾").map(\.id)==[.tool(.review)])
    print("Project flow checks passed: hierarchy, rollup, risk, dependency, academic routes")
}
