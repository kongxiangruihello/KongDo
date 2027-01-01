import Foundation

struct GanttPlan:Codable,Equatable {
    let id:UUID
    let start:Date
    let end:Date
    init?(_ t:Todo){
        guard let b=t.finalDay else{return nil}
        id=t.id;end=b
        start=t.milestone==true ? b:min(t.plannedDay ?? b,b)
    }
}

enum GanttZoom:String,CaseIterable {
    case day="日",week="周",month="月",quarter="季",year="年"
    var unit:CGFloat {
        switch self {case .day:return 44;case .week:return 14;case .month:return 4;case .quarter:return 1.6;case .year:return 0.55}
    }
    func floorDate(_ date:Date)->Date {
        let c=Civil.cal
        switch self {
        case .day:return c.startOfDay(for:date)
        case .week:return Civil.week(date)
        case .month:return c.dateInterval(of:.month,for:date)?.start ?? date
        case .quarter:
            let m=c.component(.month,from:date)
            return c.date(from:DateComponents(year:c.component(.year,from:date),month:1+3*((m-1)/3),day:1)) ?? date
        case .year:return c.dateInterval(of:.year,for:date)?.start ?? date
        }
    }
    func next(_ date:Date)->Date {
        switch self {
        case .day:return Civil.plus(date,1)
        case .week:return Civil.plus(date,7)
        default:return Civil.cal.date(byAdding:.month,value:self == .year ? 12:self == .quarter ? 3:1,to:date) ?? date
        }
    }
    func label(_ date:Date)->String {
        let c=Civil.cal,y=c.component(.year,from:date),m=c.component(.month,from:date),d=c.component(.day,from:date)
        switch self {
        case .day,.week:return "\(m)/\(d)"
        case .month:return "\(y)年\(m)月"
        case .quarter:return "\(y) · Q\((m-1)/3+1)"
        case .year:return "\(y)年"
        }
    }
}
enum GanttEdge:Equatable {case left,body,right}
extension Todo {
    func rescheduled(_ edge:GanttEdge,_ days:Int)->Todo? {
        guard days != 0,completed==nil,termID==nil,let plan=GanttPlan(self),let due else{return nil}
        var t=self
        switch edge {
        case .body:t.shiftPlan(days)
        case .left:
            guard milestone != true else{return nil}
            t.projectStart=min(plan.end,Civil.plus(plan.start,days))
        case .right:
            guard milestone != true else{return nil}
            t.projectStart=plan.start
            let actual=max(days,GanttGrid.days(plan.end,plan.start))
            t.due=Civil.plus(due,actual);t.anchor=nil
            if actual != 0 {t.readThrough=nil}
        }
        if let end=t.finalDay,end != plan.end {
            if let next=followingDays?.first.flatMap({Recess.date($0)}),end>=next{return nil}
            if let until,end>Civil.cal.startOfDay(for:until){return nil}
        }
        return t==self ? nil:t
    }
}

struct GanttLine:Identifiable {
    let phase:GoalPhase
    let task:Todo?
    var id:UUID {task?.id ?? phase.id}
}
struct GanttGrid {
    let goal:LongGoal
    let zoom:GanttZoom
    let today:Date
    let origin:Date
    let unit:CGFloat
    let width:CGFloat
    let rows:[GanttLine]
    let plans:[UUID:GanttPlan]
    let tasks:[UUID:Todo]
    let positions:[UUID:Int]
    let folded:Set<UUID>
    let late:Int
    let planned:Int
    let actual:Int
    let projectLate:Bool
    var height:CGFloat {CGFloat(rows.count+1)*42}
    static func days(_ a:Date,_ b:Date)->Int {Civil.cal.dateComponents([.day],from:a,to:b).day ?? 0}
    func x(_ day:Date)->CGFloat {CGFloat(Self.days(origin,Civil.cal.startOfDay(for:day)))*unit}
    func y(_ index:Int)->CGFloat {CGFloat(index)*42+63}
    func delayed(_ t:Todo)->Bool {
        guard let due=plans[t.id]?.end ?? t.finalDay else{return false}
        return t.completed.map{Civil.cal.startOfDay(for:$0)>due} ?? (due<today)
    }
    init(_ g:LongGoal,_ items:[Todo],_ scale:GanttZoom,_ collapsed:Set<UUID>,now:Date=Date()){
        goal=g;zoom=scale;folded=collapsed
        let day=Civil.cal.startOfDay(for:now)
        today=day
        let lookup=Dictionary(uniqueKeysWithValues:items.map{($0.id,$0)})
        tasks=lookup
        let base=(g.ganttPlan ?? items.compactMap{GanttPlan($0)}).filter{lookup[$0.id] != nil}
        plans=Dictionary(base.map{($0.id,$0)},uniquingKeysWith:{a,_ in a})
        planned=base.filter{$0.end<=day}.count
        actual=items.filter{$0.completed != nil}.count
        late=items.filter{$0.completed==nil && ($0.finalDay ?? .distantFuture)<day}.count
        projectLate=(g.deadline ?? .distantFuture)<day && g.stateName != "已完成" && items.contains{$0.completed==nil}
        var dates=base.flatMap{[$0.start,$0.end]}
        for t in items {
            if let p=GanttPlan(t){dates += [p.start,p.end]}
            if let d=t.completed {dates.append(Civil.cal.startOfDay(for:d))}
        }
        if let d=g.deadline {dates.append(Civil.cal.startOfDay(for:d))}
        let first=min(dates.min() ?? day,day),last=max(dates.max() ?? day,day)
        let start=scale.floorDate(Civil.plus(first,-2))
        origin=start
        let count=max(1,Self.days(start,Civil.plus(last,4)))
        let u=min(scale.unit,12000/CGFloat(count))
        unit=u;width=max(650,CGFloat(count)*u)
        let groups=Dictionary(grouping:items,by:{$0.phase})
        var lines=[GanttLine]()
        for phase in g.visiblePhases(collapsed) {
            lines.append(GanttLine(phase:phase,task:nil))
            if !collapsed.contains(phase.id){
                for t in Todo.projectRows(groups[phase.id] ?? []){lines.append(GanttLine(phase:phase,task:t))}
            }
        }
        rows=lines
        positions=Dictionary(lines.enumerated().map{($0.element.id,$0.offset)},uniquingKeysWith:{a,_ in a})
    }
}

extension GanttGrid {
    func risk(_ row:Todo)->String?{
        guard let plan=GanttPlan(row) else{return nil}
        if let limit=goal.deadline,plan.end>Civil.cal.startOfDay(for:limit) {return "超出项目期限"}
        if let id=row.predecessor,let previous=tasks[id],previous.completed==nil,
           let due=previous.finalDay,due>plan.start {return "前置任务尚未结束"}
        if plan.end<today {return "早于今天"}
        return nil
    }
}
