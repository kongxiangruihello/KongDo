import Foundation

struct ReviewPoint {
    let start:Date
    let label:String
    let planned:Int
    let actual:Int
    let count:Int
    let seconds:Int
}
struct ProjectReview {
    let goal:LongGoal
    let period:ReviewPeriod
    let now:Date
    let total:Int
    let points:[ReviewPoint]
    let health:String
    let reason:String
    let estimate:Date?
    let variance:Int?
    let recent:Int
    let seconds:Int
    let overdue:Int
    let unscheduled:Int
    let phases:[String]
    let priorities:[Todo]
    let milestones:[Todo]
    var last:ReviewPoint {points[points.count-1]}
    var basis:String {goal.ganttPlan==nil ? "当前排期":"已保存的原计划"}
    static func date(_ d:Date)->String {
        let c=Civil.cal.dateComponents([.year,.month,.day],from:d)
        return String(format:"%04d-%02d-%02d",c.year ?? 0,c.month ?? 0,c.day ?? 0)
    }
    static func elapsed(_ seconds:Int)->String {
        seconds<60 ? "\(seconds) 秒":"\(seconds/3600) 小时 \(seconds/60%60) 分"
    }
    var forecast:String {
        guard let end=estimate else{
            if goal.archived || goal.stateName=="已暂停" || goal.stateName=="已完成" {return "不预测"}
            if total==0 {return "暂无任务"}
            if last.actual==total {return "任务已完成"}
            return "样本不足"
        }
        var result=Self.date(end)
        if let n=variance {
            result += n>0 ? " · 晚 \(n) 天":n==0 ? " · 如期":" · 早 \(-n) 天"
        }
        return result
    }
    init(_ g:LongGoal,_ db:Archive,_ range:ReviewPeriod,now:Date=Date()){
        goal=g;period=range;self.now=now
        let today=Civil.cal.startOfDay(for:now)
        let items=g.tasks(db.items)
        total=items.count
        let keys=Set(items.map(\.id))
        let plans=(g.ganttPlan ?? items.compactMap{GanttPlan($0)}).filter{keys.contains($0.id)}
        let ends=Dictionary(plans.map{($0.id,$0.end)},uniquingKeysWith:{a,_ in a})
        unscheduled=items.count-ends.count
        let closed=items.compactMap{$0.completed}.filter{$0<=now}
        let open=items.filter{$0.isPending}
        let late=open.filter{($0.finalDay ?? .distantFuture)<today}.count
        overdue=late
        let sorted=open.sorted{a,b in
            if a.finalDay != b.finalDay {return (a.finalDay ?? .distantFuture)<(b.finalDay ?? .distantFuture)}
            return a.priority<b.priority
        }
        priorities=Array(sorted.prefix(5))
        milestones=items.filter{$0.milestone==true}.sorted{($0.due ?? .distantFuture)<($1.due ?? .distantFuture)}
        var segments=[DateInterval]()
        var effort=[UUID:Double]()
        for run in db.focus?.history ?? [] where !run.kind.rest {
            guard let id=run.taskID,keys.contains(id) else{continue}
            for piece in run.pieces where piece.start<now {
                let clipped=DateInterval(start:piece.start,end:min(now,piece.end))
                segments.append(clipped)
                effort[id,default:0]+=clipped.duration
            }
        }
        seconds=Int(segments.reduce(0){$0+$1.duration})
        let groups=g.totalsByPhase(items)
        phases=g.phases.map{phase in
            let rows=groups[phase.id] ?? []
            let done=rows.filter{$0.completed != nil}.count
            let time=rows.reduce(0.0){$0+(effort[$1.id] ?? 0)}
            return "\(phase.outlineName)  ·  \(done)/\(rows.count) 项  ·  "+Self.elapsed(Int(time))
        }
        var samples=[ReviewPoint]()
        for offset in -7...0 {
            let start=range.shift(today,offset)
            let next=range.shift(start,1)
            let actual=closed.filter{$0<next}
            let label=String(Self.date(start).suffix(5))
            let duration=segments.reduce(0.0){sum,piece in
                sum+max(0,min(next,piece.end).timeIntervalSince(max(start,piece.start)))
            }
            let planned=ends.values.filter{$0<next && $0<=today}.count
            samples.append(ReviewPoint(start:start,label:range == .week ? label:String(Self.date(start).prefix(7)),
                planned:planned,actual:actual.count,count:actual.filter{$0>=start}.count,seconds:Int(duration)))
        }
        points=samples
        let windowStart=Civil.plus(today,-27)
        let completed=closed.filter{$0>=windowStart}
        recent=completed.count

        let deadline=g.deadline.map{Civil.cal.startOfDay(for:$0)}
        let canPredict=(!g.archived) && g.stateName != "已暂停" && g.stateName != "已完成"
        let predicted=canPredict ? ProjectSignal.prediction(completed,remaining:open.count,today:today):nil
        estimate=predicted
        let delta=predicted.flatMap{end in deadline.map{GanttGrid.days($0,end)}}
        variance=delta
        let gap=ends.values.filter{$0<=today}.count-closed.count
        if g.archived {health="已归档";reason="保留归档项目的任务与投入记录。"}
        else if g.stateName=="已暂停" {health="已暂停";reason="暂停期间不推算完工日期。"}
        else if g.stateName=="已完成" || (!items.isEmpty && items.allSatisfy{$0.completed != nil}) {
            health="已完成";reason=open.isEmpty ? "当前没有待办任务。":"手动结项，仍有 \(open.count) 项待办。"
        } else if items.isEmpty {health="待规划";reason="添加阶段任务后即可评估进度。"}
        else if open.isEmpty && items.contains(where:{$0.skipped != nil}) {health="待复核";reason="尚有已跳过的任务，可复核后决定是否结项。"}
        else if let d=deadline,d<today {health="已延期";reason="已超过项目截止日 \(GanttGrid.days(d,today)) 天，尚有 \(open.count) 项待办。"}
        else if (delta ?? 0)>0 {health="有延期风险";reason="按近四周的完成速度，预计超过项目截止日期。"}
        else if late>0 || gap>0 {health="需关注";reason="当前逾期 \(late) 项，累计完成数落后计划 \(max(0,gap)) 项。"}
        else if ends.isEmpty && deadline==nil {health="待排期";reason="尚无可用于对照的项目截止日或任务排期。"}
        else {health="按计划";reason="没有逾期任务，累计完成数符合当前计划要求。"}
    }
    var method:String {
        "近 28 个自然日完成 \(recent) 项。至少完成 3 项且分布在 2 个不同日期，才按剩余任务数和近 28 日平均速度估算。任务等权，未计入未来新增任务。"
    }
    var scope:String {
        "按当前关联的未删除任务回算，子任务与里程碑单独计数，父阶段含子阶段，项目汇总不重复。计划采用\(basis)，\(unscheduled) 项无计划日期。仅计已保存的任务专注时段，排除休息和正在计时的部分。"
    }
    var markdown:String {
        var lines=["# "+goal.name+" · 项目复盘","截至 "+Self.date(now),"","## 项目健康度",health+" · "+reason,
                   "项目截止日："+(goal.deadline.map{Self.date($0)} ?? "未设置"),"预计完成："+forecast,
                   "计划完成 \(last.planned) 项，实际完成 \(last.actual)/\(total) 项，逾期 \(overdue) 项。",
                   "累计专注 "+Self.elapsed(seconds),"","## 阶段投入"]
        lines+=phases.map{"- "+$0}
        lines+=["","## 近八"+period.rawValue+"趋势（本期未结束）"]
        for p in points {
            lines.append("- "+Self.date(p.start)+" 起 · 计划累计 \(p.planned) · 实际累计 \(p.actual) · 本期完成 \(p.count) · 专注 "+Self.elapsed(p.seconds))
        }
        lines+=["","## 里程碑"]
        if milestones.isEmpty {lines.append("未设置里程碑。")}
        for t in milestones {
            lines.append("- "+t.title+" · 截止 "+(t.due.map{Self.date($0)} ?? "未排期")+" · "+(t.completed.map{"完成于 "+Self.date($0)} ?? "待完成"))
        }
        lines+=["","## 优先处理（按截止日、优先级，最多五项）"]
        if priorities.isEmpty {lines.append("没有待办任务。")}
        for t in priorities {lines.append("- "+t.title+" · "+(t.due.map{Self.date($0)} ?? "未排期"))}
        lines+=["","## 统计说明",scope,method]
        return lines.joined(separator:"\n")
    }
}
