import SwiftUI

enum Cycle:String,Codable,CaseIterable {
    case daily="每天",weekdays="工作日",weekly="每周",monthly="每月",yearly="每年"
    func following(_ date:Date,anchor:Date,calendar c:Calendar = .current)->Date? {
        switch self {
        case .daily:return c.date(byAdding:.day,value:1,to:date)
        case .weekly:return c.date(byAdding:.day,value:7,to:date)
        case .weekdays:
            for offset in 1...3 {
                if let d=c.date(byAdding:.day,value:offset,to:date),(2...6).contains(c.component(.weekday,from:d)){return d}
            }
            return nil
        case .monthly,.yearly:
            guard let next=c.date(byAdding:self == .monthly ? .month:.year,value:1,to:date),
                  let range=c.range(of:.day,in:.month,for:next) else{return nil}
            return c.date(byAdding:.day,value:min(range.count,c.component(.day,from:anchor))-c.component(.day,from:next),to:next)
        }
    }
}
struct Smart:Identifiable,Codable,Equatable {
    var id=UUID()
    var name=""
    var period="all"
    var tag=""
    var priority=0
    var list:UUID?
    func accepts(_ t:Todo,now:Date)->Bool {
        t.matches(period,"",now:now) && (priority==0 || priority==t.priority) &&
        (tag.isEmpty || t.tags.contains(tag)) && (list==nil || list==t.list)
    }
}
extension Archive {
    mutating func setCompleted(_ ids:Set<UUID>,_ done:Bool,now:Date=Date()){
        for i in items.indices where ids.contains(items[i].id) && !items[i].trashed && (items[i].completed == nil) == done {
            if done {
                if items[i].skipped==nil {advanceOccurrence(i,now:now)}
                items[i].skipped=nil
                items[i].later=nil
                if let pages=items[i].pages {items[i].readPages=pages}
            }
            items[i].completed=done ? now:nil
        }
    }
    mutating func advanceOccurrence(_ i:Int,now:Date){
        let t=items[i]
        if let due=t.due,let next=t.nextSlot(due,now:now) {
            var copy=t
            copy.id=UUID();copy.todayPin=nil;copy.later=nil;copy.readThrough=nil
            copy.stage=nil
            copy.changes=nil;copy.related=nil;copy.blocks=nil;copy.projectStart=nil;copy.predecessor=nil;copy.readPages=nil
            copy.manualQuadrant=nil
            copy.due=next.date
            copy.occurrencesLeft=next.left
            if let days=t.followingDays {
                let key=Habit.key(next.date)
                copy.followingDays=days.filter{$0>key}
            }
            copy.anchor=t.anchor ?? due
            for k in copy.steps.indices {copy.steps[k].done=false;copy.steps[k].id=UUID()}
            items.append(copy)
            items[i].cycle=nil
            items[i].extraRule=nil
            items[i].occurrencesLeft=nil;items[i].followingDays=nil
            items[i].anchor=nil
        }
    }
}
extension Todo {
    func nextDue(_ due:Date,now:Date)->Date? {nextSlot(due,now:now)?.date}
    func nextSlot(_ due:Date,now:Date)->(date:Date,left:Int?)? {
        var d=due
        let threshold=timed ? now:Civil.cal.startOfDay(for:now)
        var rule=self
        rule.anchor=anchor ?? due
        while let next=rule.subsequent(d),next>d {
            if let n=rule.occurrencesLeft {rule.occurrencesLeft=n-1}
            if skipMissed != true || next>=threshold {return (next,rule.occurrencesLeft)}
            d=next
        }
        return nil
    }
    static var wholeHour:Int {min(23,max(0,UserDefaults.standard.object(forKey:"wholeHour") as? Int ?? 9))}
    var alertDate:Date? {
        guard let due,let minutes=lead,isPending,!trashed else{return nil}
        let base=timed ? (remindAtStart==true ? blockStart:due):Calendar.current.date(bySettingHour:Self.wholeHour,minute:0,second:0,of:due)
        return base?.addingTimeInterval(-Double(minutes)*60)
    }
    var scheduleText:String {
        var parts=[String]()
        if let due {
            if timed,duration != nil,let start=blockStart {
                let same=Civil.cal.isDate(start,inSameDayAs:due)
                parts.append(start.formatted(date:.abbreviated,time:.shortened)+" – "+due.formatted(date:same ? .omitted:.abbreviated,time:.shortened))
            } else {parts.append(due.formatted(date:.abbreviated,time:timed ? .shortened:.omitted))}
        }
        if repeatingSchedule {parts.append(repeatName)}
        if let lead {parts.append(remindAtStart==true && timed ? (lead==0 ? "开始时提醒":"开始前 \(lead) 分钟"):lead==0 ? "到时提醒":"提前 \(lead) 分钟")}
        if lead != nil,alarmOffsets.count>1 {parts.append("共 \(alarmOffsets.count) 次提醒")}
        return parts.joined(separator:" · ")
    }
    static func parse(_ raw:String,now:Date=Date())->Todo {
        var t=Todo(title:raw)
        if raw.hasPrefix("\\") {t.title=String(raw.dropFirst());return t}
        var rest=raw.replacingOccurrences(of:"(?:隔周|每两周|每隔两周)(?:星期|周)?(?=[一二三四五六日天])",with:"隔周",options:.regularExpression)
        rest=rest.replacingOccurrences(of:"星期(?=[一二三四五六日天])",with:"周",options:.regularExpression)
        for (a,b) in [("明早","明天早上"),("明晚","明天晚上"),("今晚","今天晚上"),("后天早晨","后天早上")] {
            rest=rest.replacingOccurrences(of:a,with:b)
        }
        let c=Calendar.current
        func take(_ pattern:String)->String? {
            guard let r=rest.range(of:pattern,options:.regularExpression) else{return nil}
            let value=String(rest[r])
            rest.removeSubrange(r)
            return value
        }
        let nums=["零","一","二","三","四","五","六","七","八","九","十","十一","十二"]
        let notice=take(#"提前\s*(?:半小时|(?:[0-9]{1,6}|[一二三四五六七八九十两]{1,3})\s*(?:分钟|小时|天))\s*提醒|到时提醒|到期提醒"#)
        if let notice,TimePhrase.reminder(notice)==nil {return t}
        var day=now
        var specified=false
        if let token=take(#"每隔?[1-9][0-9]?[天周月年]"#) {
            t.interval=Int(token.filter(\.isNumber))
            t.cycle=token.hasSuffix("天") ? .daily:token.hasSuffix("周") ? .weekly:token.hasSuffix("月") ? .monthly:.yearly
            specified=true
        }
        if take("每月最后一个工作日|每月最后工作日") != nil,let end=Self.monthEnd(now,offset:0) {
            t.cycle = .monthly;t.lastWeekday=true;specified=true
            day=end<Civil.cal.startOfDay(for:now) ? Self.monthEnd(now,offset:1) ?? end:end
        } else if let token=take(#"(?:[12][0-9]{3}年)?[0-9]{1,2}月[0-9]{1,2}[日号]|[12][0-9]{3}-[0-9]{1,2}-[0-9]{1,2}"#) {
            let n=token.split(whereSeparator:{!$0.isNumber}).compactMap{Int($0)}
            guard n.count>=2 else{return Todo(title:raw)}
            let month=n[n.count-2],dom=n[n.count-1]
            var year=n.count==3 ? n[0]:c.component(.year,from:now)
            if n.count==2 && month*100+dom<c.component(.month,from:now)*100+c.component(.day,from:now){year+=1}
            guard let value=c.date(from:DateComponents(year:year,month:month,day:dom)),c.component(.month,from:value)==month,c.component(.day,from:value)==dom else{return Todo(title:raw)}
            day=value;specified=true
        } else if let relative=take(#"[1-9][0-9]{0,2}天后"#),let distance=Int(relative.filter(\.isNumber)){
            day=Civil.plus(now,distance);specified=true
        } else if let word=take("今天|明天|后天|(?:每|隔|下|本)?周[一二三四五六日天]|每天|工作日|每月|每年") {
            specified=true
            if word.contains("周") {
                let goal=nums.firstIndex(of:String(word.last!)) ?? 7
                let current=(c.component(.weekday,from:now)+5)%7+1
                let diff=goal-current
                let shift=word.hasPrefix("下") ? 7+diff:word.hasPrefix("本") ? diff:(diff+7)%7
                day=c.date(byAdding:.day,value:shift,to:now) ?? now
                if word.hasPrefix("每"){t.cycle = .weekly}
                if word.hasPrefix("隔"){t.cycle = .weekly;t.interval=2}
            } else if let repeatType=Cycle(rawValue:word) {
                t.cycle=repeatType
                if repeatType == .weekdays && !(2...6).contains(c.component(.weekday,from:now)) {
                    day=repeatType.following(now,anchor:now) ?? now
                }
            } else {
                day=c.date(byAdding:.day,value:word=="后天" ? 2:word=="明天" ? 1:0,to:now) ?? now
            }
        }
        var finish:Int?
        if let (minutes,ending)=TimePhrase.extract(&rest),
           let d=c.date(bySettingHour:minutes/60,minute:minutes%60,second:0,of:day){
            day=d;t.timed=true;finish=ending
            if d<now && !specified {day=Civil.plus(d,1)}
            if d<now,t.cycle != nil {day=t.subsequent(d) ?? d}
        }
        guard specified || t.timed else{return t}
        t.due=day
        if let finish,let end=c.date(bySettingHour:finish/60,minute:finish%60,second:0,of:day){
            let actual=end>day ? end:Civil.plus(end,1)
            t.duration=max(1,Int(actual.timeIntervalSince(day)/60))
            t.due=actual
        }
        if let notice {
            t.lead=TimePhrase.reminder(notice)
            if t.duration != nil {t.remindAtStart=true}
        }
        let title=rest.trimmingCharacters(in:CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:"，,。")))
        if !title.isEmpty {t.title=title}
        return t
    }
}

