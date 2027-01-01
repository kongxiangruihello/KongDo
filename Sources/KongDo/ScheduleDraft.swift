import Foundation

enum ExtraRule:String,Codable {
    case lunar="每年农历",review="艾宾浩斯复习"
    static var chinese:Calendar {
        var c=Calendar(identifier:.chinese)
        c.timeZone = .current
        return c
    }
    static func lunarDate(after date:Date,month:Int,day:Int)->Date? {
        let c=chinese
        for offset in 1...400 {
            let candidate=Civil.plus(date,offset)
            let p=c.dateComponents([.month,.day],from:candidate)
            guard p.month==month,p.isLeapMonth != true else{continue}
            if p.day==day || (day==30 && p.day==29 && c.component(.day,from:Civil.plus(candidate,1))==1){return candidate}
        }
        return nil
    }
    func next(_ date:Date,anchor:Date)->Date? {
        switch self {
        case .review:
            for n in [1,2,4,7,15,30] {
                let next=Civil.plus(anchor,n)
                if next>date {return next}
            }
            return nil
        case .lunar:
            let c=Self.chinese
            return Self.lunarDate(after:date,month:c.component(.month,from:anchor),day:c.component(.day,from:anchor))
        }
    }
}

extension Todo {
    var repeatingSchedule:Bool {cycle != nil || extraRule != nil || followingDays != nil}
    var repeatName:String {
        if let days=followingDays {return "指定日期 · 剩余 \(days.count+1) 次"}
        if let n=occurrencesLeft {return cycleName+" · 剩余 \(n) 次"}
        return cycleName
    }
    var cycleName:String {
        if let extraRule {return extraRule.rawValue}
        if cycle == .monthly && lastWeekday==true {return "每月最后一个工作日"}
        guard let cycle else{return "不重复"}
        return (interval ?? 1)>1 ? "\(cycle.rawValue) · 间隔 \(interval ?? 1) 周期":cycle.rawValue
    }
    var reminderName:String {
        guard let lead else{return "无"}
        if alarmOffsets.count>1 {return "\(alarmOffsets.count) 次提醒"+(nagMinutes==nil ? "":" · 持续")}
        if remindAtStart==true && timed {return lead==0 ? "开始时":"开始前 \(lead) 分钟"}
        if lead==0 {return timed ? "截止时":String(format:"当天 %02d:00",Self.wholeHour)}
        return lead==1440 ? "提前一天":"提前 \(lead) 分钟"
    }
    mutating func clearSchedule(){
        moreLeads=nil;nagMinutes=nil;readThrough=nil;later=nil
        occurrencesLeft=nil;followingDays=nil
        due=nil;timed=false;duration=nil;anchor=nil;lead=nil;remindAtStart=nil
        cycle=nil;extraRule=nil;interval=nil;lastWeekday=nil;until=nil;skipMissed=nil
    }
    mutating func applySchedule(_ other:Todo){
        let previous=self
        occurrencesLeft=other.occurrencesLeft;followingDays=other.followingDays
        moreLeads=other.moreLeads;nagMinutes=other.nagMinutes
        if other.due==nil {later=nil}
        due=other.due;timed=other.timed;duration=other.duration;lead=other.lead;remindAtStart=other.remindAtStart
        cycle=other.cycle;extraRule=other.extraRule;interval=other.interval;lastWeekday=other.lastWeekday
        until=other.until;skipMissed=other.skipMissed;anchor=other.anchor
        if due != nil {alignPlan(from:previous)}
        if previous.alertDate != alertDate || previous.alarmOffsets != alarmOffsets {readThrough=nil}
    }
}

struct ScheduleDraft {
    var original:Todo
    var value:Todo
    var start:Date,end:Date
    var range:Bool,clock:Bool
    var editingEnd=false
    var active:Date {range && !editingEnd ? start:end}
    init(_ item:Todo,now:Date=Date()){
        original=item;value=item
        let c=Civil.cal
        let d=item.due ?? now
        let point=c.dateInterval(of:.minute,for:d)?.start ?? d
        let fallback=c.date(bySettingHour:9,minute:0,second:0,of:d) ?? point
        end=item.timed ? point:fallback.addingTimeInterval(3600)
        start=item.timed ? point.addingTimeInterval(-Double(item.minutes)*60):fallback
        clock=item.timed
        range=item.timed && item.duration != nil
    }
    static func combine(_ day:Date,_ time:Date)->Date {
        let c=Civil.cal
        return c.date(bySettingHour:c.component(.hour,from:time),minute:c.component(.minute,from:time),second:0,of:day) ?? day
    }
    mutating func select(_ day:Date){
        if range && !editingEnd {
            let length=end.timeIntervalSince(start)
            start=Self.combine(day,start)
            end=start.addingTimeInterval(max(60,length))
            editingEnd=true
        } else {
            end=Self.combine(day,end)
        }
    }
    mutating func setRange(_ enabled:Bool){
        if enabled && !range {
            if clock {start=end.addingTimeInterval(-Double(value.minutes)*60)}
            else {start=Self.combine(end,start);end=start.addingTimeInterval(3600)}
        }
        if !enabled {value.remindAtStart=nil}
        range=enabled;editingEnd=false
    }
    mutating func rule(_ cycle:Cycle?,extra:ExtraRule?=nil){
        value.occurrencesLeft=nil;value.followingDays=nil
        value.cycle=cycle;value.extraRule=extra;value.lastWeekday=nil;value.interval=nil
        value.skipMissed=nil;value.until=nil;value.anchor=nil
    }
    mutating func festival(_ month:Int,_ day:Int,lunar:Bool,today:Date=Date()){
        let base=Civil.cal.startOfDay(for:today)
        let target:Date?
        if lunar {
            target=ExtraRule.lunarDate(after:Civil.plus(base,-1),month:month,day:day)
        } else {
            let y=Civil.cal.component(.year,from:base)
            let k=y*10000+month*100+day
            target=Recess.date(k<Habit.key(base) ? k+10000:k)
        }
        guard let target else{return}
        let old=end
        end=Self.combine(target,old)
        start=start.addingTimeInterval(end.timeIntervalSince(old))
        rule(lunar ? nil:.yearly,extra:lunar ? .lunar:nil)
    }
    var minutes:Int {Int((end.timeIntervalSince(start)/60).rounded())}
    var problem:String? {
        if let next=value.followingDays?.first,next<=Habit.key(end){return "请在指定日期中调整首日或后续日期。"}
        if range && minutes<1 {return "结束时间须晚于开始时间，可选择次日。"}
        if range && minutes>525600 {return "时间段不能超过 365 天。"}
        if let until=value.until,Habit.key(until)<Habit.key(end){return "重复结束日期早于首次截止日期。"}
        return nil
    }
    var result:Todo {
        var t=value
        t.timed=range || clock
        t.due=t.timed ? end:Civil.cal.startOfDay(for:end)
        t.duration=range ? minutes:nil
        if !range {t.remindAtStart=nil}
        if t.remindAtStart==true && t.lead==nil {t.lead=0}
        if let old=original.due,let new=t.due {
            if Habit.key(old) != Habit.key(new) {t.anchor=nil}
            else if let anchor=t.anchor {t.anchor=Self.combine(anchor,new)}
        }
        return t
    }
}

func scheduleDraftChecks()throws {
    let c=Civil.cal
    let day=Recess.date(20261230)!
    let t=Todo(title:"备课",due:day)
    var draft=ScheduleDraft(t)
    draft.setRange(true)
    draft.start=day.addingTimeInterval(23*3600)
    draft.end=Civil.plus(day,1).addingTimeInterval(3600)
    draft.value.lead=0;draft.value.remindAtStart=true
    let range=draft.result
    precondition(range.minutes==120 && range.blockStart==draft.start && range.alertDate==draft.start)
    draft.end=draft.start
    precondition(draft.problem != nil)
    draft.setRange(false)
    draft.festival(1,1,lunar:false,today:day)
    precondition(Habit.key(draft.end)==20270101 && draft.result.cycle == .yearly)
    draft.festival(1,1,lunar:true,today:Recess.date(20260101)!)
    precondition(Habit.key(draft.end)==20260217 && draft.result.extraRule == .lunar)
    let next=draft.result.subsequent(draft.end)!
    precondition(Habit.key(next)==20270206)
    draft.rule(nil,extra:.review)
    draft.end=day
    var a=Archive(items:[draft.result])
    for offset in [1,2,4,7,15,30] {
        a.setCompleted([a.items.last!.id],true,now:day)
        precondition(a.items.last?.due==Civil.plus(day,offset))
    }
    a.setCompleted([a.items.last!.id],true,now:day)
    precondition(a.items.count==7 && a.items.allSatisfy{$0.completed != nil})
    var review=draft.result
    review.id=UUID()
    let data=try JSONEncoder().encode(Archive(items:[range,review]))
    let saved=try JSONDecoder().decode(Archive.self,from:data).validated()
    precondition(saved.items.first?.remindAtStart==true && saved.items.last?.extraRule == .review)
    var plain=range;plain.clearSchedule()
    precondition(plain.due==nil && plain.alertDate==nil && !plain.repeatingSchedule && plain.title==t.title)
    precondition(c.component(.weekday,from:Civil.week(day))==2)
    print("Schedule picker passed: overnight range, start alert, holiday, lunar new year, review intervals, clearing and archive")
}
