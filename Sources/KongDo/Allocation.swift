import Foundation

struct WorkBlock:Identifiable,Codable,Equatable {
    var id=UUID()
    var start:Date
    var minutes:Int
    var locked=false
    var done=false
    var end:Date {start.addingTimeInterval(Double(minutes)*60)}
    var valid:Bool {(1...1440).contains(minutes)}
    func display(_ task:Todo)->Todo{
        var entry=Todo(id:id,title:(done ? "✓ ":locked ? "▣ ":"◷ ")+task.title,list:task.list,priority:task.priority,notes:"时间块 · "+task.title,labels:task.labels,workArea:task.workArea)
        entry.phase=task.phase;entry.pages=task.pages
        entry.schedule(start,minutes:minutes)
        return entry
    }
}

extension Todo {
    var work:[WorkBlock]{blocks ?? []}
    var planned:Int {work.reduce(0){$0+$1.minutes}}
    var estimateMinutes:Int {estimate ?? 60}
    var schedulable:Bool {!trashed && completed==nil && termID==nil && !timed}
    var openMinutes:Int {max(0,estimateMinutes-planned)}
    func replaceable(_ block:WorkBlock,now:Date)->Bool {
        !block.done && !block.locked && (block.end<=now || block.start>now)
    }
}
extension Archive {
    var calendarRows:[Todo]{
        var result=[Todo]()
        for t in items where !t.trashed && t.completed==nil {
            if t.due != nil {result.append(t)}
            for block in t.work {result.append(block.display(t))}
        }
        return result
    }
    var validBlocks:Bool {
        let tasks=items+school.terms.flatMap{$0.suspended}
        var ids=Set(tasks.map(\.id))
        for task in tasks {
            guard (1...100800).contains(task.estimateMinutes) else{return false}
            for block in task.work where !block.valid || !ids.insert(block.id).inserted {return false}
        }
        return true
    }
    func blockIndex(_ id:UUID)->(Int,Int)?{
        for i in items.indices {
            if let j=items[i].blocks?.firstIndex(where:{$0.id==id}){return (i,j)}
        }
        return nil
    }
    mutating func moveBlock(_ id:UUID,to date:Date,minutes:Int?=nil,copy:Bool=false)->Bool {
        guard let (i,j)=blockIndex(id),!items[i].trashed,items[i].completed==nil else{return false}
        var b=items[i].work[j]
        guard copy || (!b.locked && !b.done) else{return false}
        b.start=date
        if let minutes {b.minutes=min(1440,max(1,minutes))}
        if copy {b.id=UUID();b.done=false;b.locked=false;items[i].blocks?.append(b)}
        else {items[i].blocks?[j]=b}
        return true
    }
    func actualSeconds(_ id:UUID)->Int{
        Int((focus?.history ?? []).filter{$0.taskID==id && !$0.kind.rest}.reduce(0.0){$0+$1.seconds})
    }
}
struct PlanRules:Equatable {
    var first:Date
    var days=7
    var begin=8
    var end=18
    var chunk=60
    var gap=15
    var weekends=false
    var lunch=true
    var replan=false
    var estimates=[UUID:Int]()
}
struct Allocation {
    let source:[Todo]
    var additions=[UUID:[WorkBlock]]()
    var replacements=[UUID:Set<UUID>]()
    var missing=[UUID:Int]()
    var options:PlanRules
    var count:Int {additions.values.reduce(0){$0+$1.count}}
    var minutes:Int {additions.values.flatMap{$0}.reduce(0){$0+$1.minutes}}
    static func ordered(_ a:Todo,_ b:Todo)->Bool {
        if a.priority != b.priority {return a.priority<b.priority}
        if a.due != b.due {return (a.due ?? .distantFuture)<(b.due ?? .distantFuture)}
        return a.id.uuidString<b.id.uuidString
    }
    init(_ items:[Todo],chosen:Set<UUID>,rules:PlanRules,now:Date){
        source=items;options=rules
        let c=Civil.cal
        let first=c.startOfDay(for:rules.first)
        let horizon=Civil.plus(first,rules.days)
        let gap=Double(rules.gap)*60
        var occupied=[DateInterval]()
        let jobs=items.filter{$0.schedulable && chosen.contains($0.id)}.sorted(by:Self.ordered)
        let pending=Set(items.filter{!$0.trashed && $0.completed==nil}.map(\.id))
        for task in items where !task.trashed && task.completed==nil {
            if task.timed,let start=task.blockStart,let end=task.due, start<horizon && end>=first {
                occupied.append(DateInterval(start:start,end:end))
            }
            for block in task.work {
                if rules.replan && task.schedulable && chosen.contains(task.id) && task.replaceable(block,now:now) && block.start<horizon && (block.start>=first || block.end<=now) {
                    replacements[task.id,default:[]].insert(block.id)
                } else if block.start<horizon && block.end>=first {
                    occupied.append(DateInterval(start:block.start,end:block.end))
                }
            }
        }
        occupied.sort{$0.start<$1.start}
        var free=[DateInterval]()
        for i in 0..<rules.days {
            let d=Civil.plus(first,i)
            if !rules.weekends && Habit.weekday(d)>5 {continue}
            func hour(_ h:Int)->Date {h==24 ? Civil.plus(d,1):c.date(bySettingHour:h,minute:0,second:0,of:d) ?? d}
            let ranges=rules.lunch ? [(rules.begin,min(12,rules.end)),(max(13,rules.begin),rules.end)]:[(rules.begin,rules.end)]
            for (a,b) in ranges where a<b {
                var cursor=max(now,hour(a))
                let stop=hour(b)
                for busy in occupied where busy.end.addingTimeInterval(gap)>cursor && busy.start.addingTimeInterval(-gap)<stop {
                    let right=min(stop,busy.start.addingTimeInterval(-gap))
                    if right>cursor {free.append(DateInterval(start:cursor,end:right))}
                    cursor=max(cursor,busy.end.addingTimeInterval(gap))
                }
                if cursor<stop {free.append(DateInterval(start:cursor,end:stop))}
            }
        }
        for job in jobs {
            let removed=replacements[job.id] ?? []
            let kept=job.work.filter{!removed.contains($0.id)}.reduce(0){$0+$1.minutes}
            var left=max(0,(rules.estimates[job.id] ?? job.estimateMinutes)-kept)
            let deadline=job.finalDay.map{Civil.plus($0,1)} ?? horizon
            let earliest=job.projectStart ?? first
            if job.predecessor.map({pending.contains($0)}) != true {
                var remaining=[DateInterval]()
                for slot in free {
                    var cursor=max(slot.start,earliest)
                    let stop=min(slot.end,deadline)
                    if left==0 || cursor>=stop {remaining.append(slot);continue}
                    if cursor>slot.start {remaining.append(DateInterval(start:slot.start,end:cursor))}
                    while left>0 && cursor<stop {
                        let rounded=Date(timeIntervalSince1970:ceil(cursor.timeIntervalSince1970/300)*300)
                        let capacity=Int(stop.timeIntervalSince(rounded)/60)
                        guard capacity>=min(15,left) else{break}
                        let block=WorkBlock(start:rounded,minutes:min(capacity,rules.chunk,left))
                        additions[job.id,default:[]].append(block)
                        left-=block.minutes
                        cursor=block.end.addingTimeInterval(gap)
                    }
                    if cursor<slot.end {remaining.append(DateInterval(start:cursor,end:slot.end))}
                }
                free=remaining
            }
            if left>0 {missing[job.id]=left}
        }
    }
    var applicable:Bool {count>0 && (replacements.isEmpty || missing.isEmpty)}
    func apply(to archive:inout Archive,at now:Date)->Bool{
        guard applicable,archive.items==source,additions.values.joined().allSatisfy({$0.start>=now}) else{return false}
        for i in archive.items.indices {
            let id=archive.items[i].id
            guard additions[id] != nil || replacements[id] != nil else{continue}
            let deleted=replacements[id] ?? []
            let retained=archive.items[i].work.filter{!deleted.contains($0.id)}
            archive.items[i].blocks=(retained+(additions[id] ?? [])).sorted{$0.start<$1.start}
            if let value=options.estimates[id]{archive.items[i].estimate=value}
        }
        return true
    }
}

func allocationChecks()throws{
    let monday=Recess.date(20270308)!
    func hour(_ n:Int)->Date {monday.addingTimeInterval(Double(n*3600))}
    var course=Todo(title:"教学",termID:UUID())
    course.schedule(hour(9),minutes:90)
    let write=Todo(title:"书稿",due:Civil.plus(monday,2),priority:1,estimate:360)
    let read=Todo(title:"文献",priority:3,estimate:50)
    let source=Archive(items:[read,course,write])
    var rules=PlanRules(first:monday,days:3,begin:8,end:14,chunk:60,gap:15)
    let plan=Allocation(source.items,chosen:[read.id,write.id],rules:rules,now:monday)
    precondition(plan.applicable && plan.minutes==410 && plan.missing.isEmpty)
    let entries=plan.additions.values.joined().sorted{$0.start<$1.start}
    precondition(entries.first?.start==hour(8) && entries.first?.minutes==45)
    for b in entries {
        precondition(b.end<=hour(9) || b.start>=hour(10).addingTimeInterval(2700))
        let clock=Civil.cal.component(.hour,from:b.start)
        precondition(clock != 12 && clock>=8 && clock<14 && b.minutes<=60)
    }
    for (a,b) in zip(entries,entries.dropFirst()){precondition(b.start.timeIntervalSince(a.end)>=900)}
    var next=source
    precondition(plan.apply(to:&next,at:monday))
    precondition(source.items[2].work.isEmpty && next.items[2].planned==360 && next.items[2].due==write.due)
    precondition(!plan.apply(to:&next,at:monday))
    let saved=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(next)).validated()
    precondition(saved==next)
    let id=next.items[2].work[0].id
    next.items[2].blocks?[0].locked=true
    precondition(!next.moveBlock(id,to:hour(13)))
    precondition(next.moveBlock(id,to:hour(13),copy:true))
    precondition(next.items[2].work.last?.id != id)
    rules.replan=true
    let rep=Allocation(next.items,chosen:[write.id],rules:rules,now:monday)
    precondition(rep.replacements[write.id]?.contains(id)==false)
    var missed=write
    missed.blocks=[WorkBlock(start:Civil.plus(monday,-1),minutes:60)]
    rules.days=1
    let short=Allocation([missed],chosen:[missed.id],rules:rules,now:monday)
    precondition(!short.applicable && short.missing[missed.id] != nil)
    let weekend=PlanRules(first:Civil.plus(monday,5),days:2)
    precondition(Allocation([read],chosen:[read.id],rules:weekend,now:monday).count==0)
    var blocked=read
    blocked.predecessor=write.id
    precondition(Allocation([write,blocked],chosen:[read.id],rules:rules,now:monday).count==0)
    let period=Recess(.summer,from:monday,to:Civil.plus(monday,6))
    let pace=BreakPace(period,now:Civil.plus(monday,2))
    precondition(pace.left==3 && pace.remaining==5 && pace.total==5)
    let book=Manuscript(name:"写作",baseline:4000,log:[20270307:300,20270308:500,20270312:100])
    let goal=BreakGoal(title:"书稿",target:3000,bookID:book.id)
    precondition(goal.amount([book],period,at:Civil.plus(monday,2))==500)
    var vacation=period;vacation.targets=[goal]
    let archive=Archive(academy:Academy(recesses:[vacation]))
    let copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(archive)).validated()
    precondition(copy==archive)
    print("Allocation checks passed: preview isolation, split, gap, lunch, class, locking, duplication, stale preview, limited capacity, weekend, dependency, seasonal pace, backup")
}
