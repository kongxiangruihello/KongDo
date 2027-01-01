import Foundation

struct GoalPhase:Identifiable,Codable,Equatable {
    var id=UUID()
    var title:String
    var parentID:UUID?
}
struct LongGoal:Identifiable,Codable,Equatable {
    var id=UUID()
    var name=""
    var note=""
    var deadline:Date?
    var phases=[GoalPhase(title:"主要任务")]
    var archived=false
    var research:Bool?
    var folderID:UUID?
    var emblem:String?
    var hue:String?
    var stateName:String?
    var featured:Bool?
    var position:Int?
    var ganttPlan:[GanttPlan]?
    var closingReport:String?
    func matchesProject(_ query:String)->Bool {
        let key=query.trimmingCharacters(in:.whitespacesAndNewlines)
        return key.isEmpty || name.localizedStandardContains(key) || note.localizedStandardContains(key)
            || phases.contains{$0.title.localizedStandardContains(key)}
    }
    func tasks(_ items:[Todo])->[Todo] {
        let ids=Set(phases.map(\.id))
        return items.filter{!$0.trashed && ($0.phase.map{ids.contains($0)} ?? false)}
    }
}
extension Archive {
    var objectives:[LongGoal] {goals ?? []}
    mutating func updateGoal(_ g:LongGoal){
        var list=objectives
        if let i=list.firstIndex(where:{$0.id==g.id}) {
            let removed=Set(list[i].phases.map(\.id)).subtracting(g.phases.map(\.id))
            for j in items.indices {
                if let p=items[j].phase,removed.contains(p){items[j].phase=nil}
            }
            if !removed.isEmpty,var refs=projectResources {
                for k in refs.indices where refs[k].project==g.id {
                    if let id=refs[k].phase,removed.contains(id){refs[k].phase=nil;refs[k].task=nil}
                }
                projectResources=refs
            }
            list[i]=g
        } else {list.append(g)}
        goals=list
    }
    var validGoals:Bool {
        let ids=objectives.flatMap{$0.phases.map(\.id)}
        let known=Set(ids)
        guard Set(patterns.map(\.id)).count==patterns.count,patterns.allSatisfy({$0.valid}) else{return false}
        guard Set(folders.map(\.id)).count==folders.count else{return false}
        return known.count==ids.count && Set(objectives.map(\.id)).count==objectives.count &&
          objectives.allSatisfy{$0.validOutline} && items.allSatisfy{$0.phase.map{known.contains($0)} ?? true}
    }
}
enum ReviewPeriod:String,CaseIterable {
    case week="周",month="月",year="年"
    var component:Calendar.Component {self == .week ? .weekOfYear:self == .month ? .month:.year}
    func start(_ date:Date)->Date {
        self == .week ? Civil.week(date):Civil.cal.dateInterval(of:component,for:date)!.start
    }
    func shift(_ date:Date,_ n:Int)->Date {Civil.cal.date(byAdding:component,value:n,to:start(date)) ?? date}
}
struct WorkReport {
    let start:Date
    let end:Date
    let finished:[Todo]
    let pending:[Todo]
    let scheduled:Int
    let seconds:Int
    let byList:[String:Int]
    let byGoal:[String]
    let projectTime:[String]
    let elapsedDays:Int
    init(_ a:Archive,_ period:ReviewPeriod,_ date:Date,cutoff:Date=Date()){
        let s=period.start(date)
        let e=period.shift(s,1)
        start=s;end=e
        let stop=min(e,cutoff)
        let live=a.items.filter{!$0.trashed}
        let closed=live.filter{t in t.completed.map{$0>=s && $0<stop} ?? false}
        finished=closed.sorted{($0.completed ?? s)>($1.completed ?? s)}
        let due=live.filter{t in t.due.map{$0>=s && $0<e} ?? false}
        pending=due.filter{$0.completed==nil}.sorted{($0.due ?? e)<($1.due ?? e)}
        scheduled=due.count
        var buckets=[String:Double]()
        var time=[UUID:Double]()
        let projects=a.objectives.filter{$0.research==true}
        var owners=[UUID:UUID]()
        for project in projects {for phase in project.phases {owners[phase.id]=project.id}}
        var total=0.0
        var days=Set<Date>()
        let names=Dictionary(uniqueKeysWithValues:a.groups.map{($0.id,$0.name)})
        let map=Dictionary(uniqueKeysWithValues:a.items.map{($0.id,$0)})
        for r in a.focus?.history ?? [] where !r.kind.rest {
            let task=r.taskID.flatMap{map[$0]}
            let title=task?.list.flatMap{names[$0]} ?? (task != nil ? "收集箱":r.habitID != nil ? "习惯专注":"其他专注")
            for piece in r.pieces {
                var cursor=max(piece.start,s)
                let right=min(stop,piece.end)
                guard right>cursor else{continue}
                let n=right.timeIntervalSince(cursor)
                total+=n
                if let phase=task?.phase,let owner=owners[phase]{time[owner,default:0]+=n}
                buckets[title,default:0]+=n
                while cursor<right {
                    let day=Civil.cal.startOfDay(for:cursor)
                    days.insert(day)
                    cursor=Civil.plus(day,1)
                }
            }
        }
        projectTime=projects.compactMap{g in
            guard let seconds=time[g.id] else{return nil}
            return g.name+" · "+clockText(Int(seconds))
        }
        byList=buckets.mapValues{Int($0)}
        seconds=Int(total)
        elapsedDays=days.count
        byGoal=a.objectives.compactMap{g in
            let n=g.tasks(closed).count
            return n>0 ? "\(g.name) · 完成 \(n) 项":nil
        }
    }
    var title:String {
        start.formatted(date:.abbreviated,time:.omitted)+" – "+Civil.plus(end,-1).formatted(date:.abbreviated,time:.omitted)
    }
    var categories:[String] {byList.keys.sorted{(byList[$0] ?? 0)>(byList[$1] ?? 0)}}
    var markdown:String {
        var lines=["# 工作回顾 · "+title,"","完成 \(finished.count) 项，专注 \(clockText(seconds))，专注 \(elapsedDays) 天。","本期到期 \(scheduled) 项，当前仍待办 \(pending.count) 项。","","## 专注分布",""]
        lines+=categories.map{"- "+$0+" · "+clockText(byList[$0] ?? 0)}
        lines+=["","## 科研项目专注",""]+projectTime.map{"- "+$0}
        lines+=["","## 学术成果",""]+outputs.map{"- "+$0}
        lines+=["","## 项目进展",""]+byGoal.map{"- "+$0}
        lines+=["","## 本期完成",""]+finished.map{"- [x] "+$0.title}
        lines+=["","## 本期到期且当前未完成",""]+pending.map{"- [ ] "+$0.title}
        return lines.joined(separator:"\n")
    }
}
func goalChecks() throws {
    try projectDeskChecks()
    try projectPatternChecks()
    let p=GoalPhase(title:"校勘")
    let goal=LongGoal(name:"书稿",phases:[p,GoalPhase(title:"修订")])
    let s=Civil.week(Date())
    var t=Todo(title:"核对引文",due:s,completed:s)
    t.phase=p.id
    var run=FocusRun(kind:.up,taskID:t.id,title:t.title,limit:0,since:s.addingTimeInterval(-120))
    run.pause(s.addingTimeInterval(180))
    var a=Archive(items:[t,Todo(title:"待办",due:s),Todo(title:"排除",due:s,trashed:true)],focus:FocusBook(history:[run]),goals:[goal])
    let report=WorkReport(a,.week,s,cutoff:Civil.plus(s,7))
    precondition(report.seconds==180 && report.scheduled==2 && report.pending.count==1 && report.byGoal.count==1)
    precondition(report.markdown.contains("核对引文") && !report.markdown.contains("排除"))
    let copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(a)).validated()
    precondition(copy==a)
    var updated=goal
    updated.research=true
    updated.archived=true
    updated.note="完成定稿"
    a.updateGoal(updated)
    let restored=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(a)).validated()
    precondition(restored.objectives==[updated] && updated.tasks(restored.items)==[t])
    precondition(updated.matchesProject(" 定稿 ") && updated.matchesProject("修订") && !updated.matchesProject("教学"))
    updated.archived=false
    updated.phases.removeFirst()
    a.updateGoal(updated)
    precondition(a.items[0].phase==nil && a.items.count==3 && a.validGoals)
    for period in ReviewPeriod.allCases {
        precondition(period.shift(period.shift(s,1),-1)==period.start(s))
    }
    print("Goals and review passed: archived data, phase removal, period boundaries, focus splitting and report export")
}
