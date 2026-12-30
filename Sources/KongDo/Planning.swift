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
        var extra=[Todo]()
        for i in items.indices where ids.contains(items[i].id) && !items[i].trashed && (items[i].completed == nil) == done {
            let t=items[i]
            if done,let due=t.due,let next=t.nextSlot(due,now:now) {
                var copy=t
                copy.id=UUID();copy.todayPin=nil;copy.later=nil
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
                extra.append(copy)
                items[i].cycle=nil
                items[i].extraRule=nil
                items[i].occurrencesLeft=nil;items[i].followingDays=nil
                items[i].anchor=nil
            }
            if done {items[i].later=nil;if let pages=items[i].pages {items[i].readPages=pages}}
            items[i].completed=done ? now:nil
        }
        items.append(contentsOf:extra)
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
        guard let due,let minutes=lead,completed==nil,!trashed else{return nil}
        let base=timed ? (remindAtStart==true ? blockStart:due):Calendar.current.date(bySettingHour:Self.wholeHour,minute:0,second:0,of:due)
        return base?.addingTimeInterval(-Double(minutes)*60)
    }
    var scheduleText:String {
        var parts=[String]()
        if let due {parts.append(due.formatted(date:.abbreviated,time:timed ? .shortened:.omitted))}
        if repeatingSchedule {parts.append(repeatName)}
        if let lead {parts.append(remindAtStart==true && timed ? "开始时提醒":lead==0 ? "到时提醒":"提前 \(lead) 分钟")}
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
        let notice=take("提前(5分钟|10分钟|15分钟|30分钟|半小时|一小时|1小时|一天|1天)提醒|到时提醒|到期提醒")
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
        if var clock=take(#"(?<![0-9])(?:早上|上午|中午|下午|晚上)?(?:2[0-3]|1[0-9]|0?[0-9]|十二|十一|[一二三四五六七八九十两])(?:[:：][0-5][0-9]|点(?:半|[0-5]?[0-9]分?)?)(?![0-9])"#) {
            let pm=["下午","晚上","中午"].contains{clock.hasPrefix($0)}
            let morning=clock.hasPrefix("上午")
            for prefix in ["早上","上午","中午","下午","晚上"] {clock=clock.replacingOccurrences(of:prefix,with:"")}
            let split=clock.components(separatedBy:CharacterSet(charactersIn:"点:："))
            let h=split[0]
            var hour=Int(h) ?? nums.firstIndex(of:h) ?? 2
            if pm && hour<12 {hour+=12}
            if morning && hour==12{hour=0}
            let minute=split.last=="半" ? 30:Int(split.last!.filter(\.isNumber)) ?? 0
            if let d=c.date(bySettingHour:hour,minute:minute,second:0,of:day) {
                day=d
                t.timed=true
                if d<now && !specified {day=c.date(byAdding:.day,value:1,to:d) ?? d}
                if d<now,t.cycle != nil {day=t.subsequent(d) ?? d}
            }
        }
        if specified || t.timed {
            t.due=day
            if let notice {
                if notice.contains("小时"){t.lead=notice.contains("半") ? 30:60}
                else if notice.hasPrefix("提前") && notice.contains("天"){t.lead=1440}
                else {t.lead=Int(notice.filter(\.isNumber)) ?? 0}
            }
        } else {return t}
        let title=rest.trimmingCharacters(in:CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:"，,。")))
        if !title.isEmpty {t.title=title}
        return t
    }
}

