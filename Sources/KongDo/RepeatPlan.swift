import Foundation

extension Todo {
    var nextDisplayedAlarm:Date? {
        let now=Date()
        let dates=alarmDates()
        return dates.first{$0>=now} ?? dates.last
    }
    var validRepeatPlan:Bool {
        if let n=occurrencesLeft {
            guard (1...999).contains(n),cycle != nil || extraRule == .lunar,followingDays==nil,until==nil else{return false}
        }
        if let days=followingDays {
            guard cycle==nil,extraRule==nil,until==nil,days==Array(Set(days)).sorted(),
                  days.allSatisfy({Recess.date($0) != nil}) else{return false}
        }
        return true
    }

    // The task list still advances on completion, but finite alerts are independent of it.
    func plannedAlerts()->[Date] {
        guard let first=alertDate,let due else{return []}
        var dates=[first]
        var slot=self
        slot.anchor=anchor ?? due
        if let days=followingDays {
            let key=Habit.key(due)
            for k in days where k>key {
                if let date=Recess.date(k) {
                    slot.due=timed ? ScheduleDraft.combine(date,due):date
                    if let alert=slot.alertDate {dates.append(alert)}
                }
            }
        } else if let count=occurrencesLeft {
            var d=due
            for _ in 1..<max(1,min(count,999)) {
                if Task.isCancelled {break}
                guard let next=slot.subsequent(d),next>d else{break}
                slot.due=next
                if let alert=slot.alertDate {dates.append(alert)}
                d=next
            }
        }
        return dates
    }
}

extension ScheduleDraft {
    var selectedDays:Set<Int> {Set((value.followingDays ?? [])+[Habit.key(end)])}
    mutating func setDates(_ keys:Set<Int>){
        let sorted=keys.sorted()
        guard let k=sorted.first,let first=Recess.date(k) else{return}
        let length=end.timeIntervalSince(start)
        let notify=value.followingDays==nil
        rule(nil)
        end=Self.combine(first,end)
        start=end.addingTimeInterval(-length)
        editingEnd=false
        value.followingDays=Array(sorted.dropFirst())
        if notify && value.lead==nil {value.lead=0}
    }
    mutating func limit(_ n:Int){
        if value.cycle==nil && value.extraRule != .lunar {rule(.daily)}
        if value.occurrencesLeft==nil && value.lead==nil {value.lead=0}
        value.until=nil
        value.occurrencesLeft=min(999,max(1,n))
    }
}

struct TaskAlarm {
    let id:String
    let title:String
    let date:Date
    let taskID:UUID
    let current:Bool
    static func events(_ items:[Todo],quiet:Bool,now:Date=Date())->[Self] {
        var events=[Self]()
        for item in items where !item.trashed && item.completed==nil && (item.lead != nil || item.later != nil) {
            if Task.isCancelled {break}
            let title=quiet ? "有一项任务提醒":item.title
            let dates=item.alarmDates()
            let current=Set(item.currentDates)
            var slots=Set(dates)
            if let step=item.nagMinutes,step>0,!dates.isEmpty {
                let seconds=Double(step)*60
                var index=dates.lastIndex(where:{$0<=now}) ?? 0
                for _ in 0..<12 {
                    let last=dates[index]
                    let first=max(1,Int(floor(now.timeIntervalSince(last)/seconds))+1)
                    let next=index+1<dates.count ? dates[index+1]:Date.distantFuture
                    for n in first..<(first+12){
                        let date=last.addingTimeInterval(Double(n)*seconds)
                        if date>=next || slots.count>=dates.count+12 {break}
                        slots.insert(date)
                    }
                    index+=1
                    if index>=dates.count || slots.count>=dates.count+12 {break}
                }
            }
            let regular=Set(dates)
            var origin=dates.first ?? now
            for d in slots.sorted(){
                let key=item.id.uuidString+"."+String(Int(d.timeIntervalSince1970))
                if regular.contains(d) {origin=d}
                events.append(Self(id:key,title:title,date:d,taskID:item.id,current:current.contains(origin)))
            }
        }
        return events
    }
}

extension Todo {
    func previewSlots()->[Date] {
        guard let due else{return []}
        var dates=[due],rule=self
        rule.anchor=anchor ?? due
        while dates.count<min(5,occurrencesLeft ?? 1),let last=dates.last,let d=rule.subsequent(last),d>last {
            dates.append(d)
        }
        return dates
    }
}

func repeatPlanChecks()throws {
    let day=Recess.date(20270131)!
    var draft=ScheduleDraft(Todo(title:"月末复核",due:day,cycle:.monthly))
    draft.limit(3)
    let counted=draft.result
    precondition(counted.previewSlots().map(Habit.key)==[20270131,20270228,20270331])
    precondition(counted.plannedAlerts().map(Habit.key)==[20270131,20270228,20270331])
    var a=Archive(items:[counted])
    for i in 0..<3 {
        a.setCompleted([a.items[i].id],true,now:day)
        let alarms=TaskAlarm.events(a.items,quiet:false)
        precondition(alarms.count==2-i && Set(alarms.map(\.date)).count==alarms.count)
        if i<2 {precondition(a.items[i+1].occurrencesLeft==2-i)}
    }
    precondition(a.items.count==3 && a.items.allSatisfy{$0.completed != nil})
    draft.rule(.daily)
    draft.limit(1)
    precondition(draft.result.nextDue(day,now:day)==nil)
    draft.limit(4)
    draft.value.skipMissed=true
    precondition(draft.result.nextSlot(day,now:Civil.plus(day,3))?.left==1)
    precondition(draft.result.nextSlot(day,now:Civil.plus(day,4))==nil)
    draft.clock=true
    draft.end=day.addingTimeInterval(10*3600)
    draft.value.lead=15
    draft.setDates([20280105,20271231,20280102])
    var dates=draft.result
    precondition(dates.cycle==nil && dates.occurrencesLeft==nil && dates.validRepeatPlan)
    let alerts=TaskAlarm.events([dates],quiet:true)
    precondition(alerts.map{Habit.key($0.date)}==[20271231,20280102,20280105])
    precondition(Set(alerts.map(\.id)).count==3 && alerts.allSatisfy{$0.title != dates.title && Civil.cal.component(.hour,from:$0.date)==9 && Civil.cal.component(.minute,from:$0.date)==45})
    var b=Archive(items:[dates])
    let copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(b)).validated()
    precondition(copy==b)
    for i in 0..<3 {
        b.setCompleted([b.items[i].id],true,now:day)
        precondition(TaskAlarm.events(b.items,quiet:false).map(\.date)==Array(alerts.dropFirst(i+1)).map(\.date))
    }
    precondition(b.items.count==3)
    dates.trashed=true
    precondition(dates.plannedAlerts().isEmpty)
    dates.trashed=false;dates.lead=nil
    precondition(dates.plannedAlerts().isEmpty)
    dates.followingDays=[20270230]
    precondition(!dates.validRepeatPlan)
    dates.clearSchedule()
    precondition(!dates.repeatingSchedule && dates.validRepeatPlan)
    draft.setRange(true);draft.value.remindAtStart=true;draft.value.lead=0
    precondition(draft.result.plannedAlerts().first==draft.start)
    print("Repeat plan checks passed: month end, finite count, skipped slots, independent dates, rollover, advance alerts, completion, deduplication, privacy, persistence and cancellation")
}
