import Foundation
import UserNotifications

enum Rhythm:String,Codable,CaseIterable {
    case daily="每天", weekly="每周", chosen="指定星期"
}
struct Habit:Identifiable,Codable,Equatable {
    var id=UUID()
    var name=""
    var rhythm=Rhythm.daily
    var weekdays:Set<Int>=[1,2,3,4,5]
    var start=Civil.cal.startOfDay(for:Date())
    var target=1
    var unit="次"
    var color=0
    var reminder:Int?
    var skips:[Int:SkipRecord]?
    var manual:[Int:Int]=[:]
    var byFocus=false
    var archived=false
    var archivedOn:Date?
    static let labels=["一","二","三","四","五","六","日"]
    static func key(_ day:Date)->Int {
        let v=Civil.cal.dateComponents([.year,.month,.day],from:day)
        return (v.year ?? 0)*10000+(v.month ?? 0)*100+(v.day ?? 0)
    }
    static func weekday(_ day:Date)->Int {(Civil.cal.component(.weekday,from:day)+5)%7+1}
    func scheduled(_ date:Date)->Bool {
        date>=Civil.cal.startOfDay(for:start) && (rhythm != .chosen || weekdays.contains(Self.weekday(date)))
    }
    var countsRounds:Bool {!byFocus && unit.trimmingCharacters(in:.whitespacesAndNewlines)=="次"}
    func availableForFocus(_ date:Date)->Bool {!archived && scheduled(date) && skips?[Self.key(date)]==nil}
    func focusHint(_ kind:ClockKind)->String {
        if byFocus {return "按实际专注分钟累计"}
        if countsRounds && kind == .tomato {return "完整一轮记 1 次"}
        return "仅记录时长，进度手动填写"
    }
    func period(_ date:Date)->Date {rhythm == .weekly ? Civil.week(date):Civil.cal.startOfDay(for:date)}
    var valid:Bool {
        (1...1000000).contains(target) && (0..<7).contains(color) &&
        (0..<1440).contains(reminder ?? 0) && !weekdays.isEmpty && weekdays.isSubset(of:Set(1...7)) &&
        manual.values.allSatisfy{(0...10000000).contains($0)} && start.timeIntervalSince1970>=0
    }
    mutating func log(_ amount:Int,on date:Date,today:Date=Date()){
        let d=Civil.cal.startOfDay(for:date)
        guard !archived,d<=today,scheduled(d) else{return}
        let key=Self.key(d)
        if amount>0 {skips?.removeValue(forKey:key)}
        if amount<=0 {manual.removeValue(forKey:key)}
        else {manual[key]=min(10000000,amount)}
    }
    var reminderDays:[Int] {
        guard reminder != nil,!archived else{return []}
        return rhythm == .chosen ? weekdays.sorted():[0]
    }
}
struct HabitStats {
    let habit:Habit
    let today:Date
    let auto:[Int:Int]
    let focusMinutes:[Int:Int]
    func detail(_ key:Int)->String {
        var parts=[String]()
        if let minutes=focusMinutes[key] {parts.append(minutes>0 ? "专注 \(minutes) 分钟":"专注不足 1 分钟")}
        if habit.countsRounds,let n=auto[key] {parts.append("番茄 \(n) 次")}
        return parts.joined(separator:" · ")
    }
    let periods:[Date]
    let totals:[Date:Int]
    init(_ h:Habit,_ history:[FocusRun],now:Date=Date()){
        habit=h
        let last=Civil.cal.startOfDay(for:min(h.archivedOn ?? now,now))
        today=last
        var minutes=[Int:Int]()
        let runs=history.filter{$0.habitID==h.id && $0.taskID==nil && !$0.kind.rest}
        for (date,seconds) in FocusBook(history:runs).daily(){
            minutes[Habit.key(date)]=Int(seconds/60)
        }
        focusMinutes=minutes
        var credits=h.byFocus ? minutes:[:]
        if h.countsRounds {
            // A round belongs to the scheduled day it started, even across midnight.
            for r in runs where r.countsForHabit==true && r.fullTomato {
                if let start=r.pieces.first?.start {credits[Habit.key(start),default:0]+=1}
            }
        }
        auto=credits
        var values=[Date:Int]()
        var keys=[Date]()
        var d=Civil.cal.startOfDay(for:h.start)
        while d<=last {
            if h.scheduled(d) && (h.rhythm == .weekly || h.skips?[Habit.key(d)]==nil){
                let period=h.period(d)
                if values[period]==nil {keys.append(period)}
                let key=Habit.key(d)
                values[period,default:0]+=(h.manual[key] ?? 0)+(credits[key] ?? 0)
            }
            let next=Civil.plus(d,1)
            if next<=d {break}
            d=next
        }
        periods=keys
        totals=values
    }
    func count(_ d:Date)->Int {
        let k=Habit.key(d)
        return (habit.manual[k] ?? 0)+(auto[k] ?? 0)
    }
    func total(_ d:Date)->Int {totals[habit.period(d)] ?? 0}
    func done(_ d:Date)->Bool {total(d)>=habit.target}
    var streak:Int {
        var n=0
        for p in periods.reversed(){
            if done(p) {n+=1}
            else if p != habit.period(today) {break}
        }
        return n
    }
    var hits:Int {totals.values.filter{$0>=habit.target}.count}
    var rate:Int {100*hits/max(1,periods.count)}
}
@MainActor final class HabitNotices:ObservableObject {
    static let shared=HabitNotices()
    @Published var message=""
    var work:Task<Void,Never>?
    func update(_ habits:[Habit]){
        work?.cancel()
        let center=UNUserNotificationCenter.current()
        work=Task {
            do {
                let existing=await center.pendingNotificationRequests()
                try Task.checkCancellation()
                let old=existing.map(\.identifier).filter{$0.hasPrefix("habit.")}
                let wanted=habits.flatMap{h in h.reminderDays.map{(h,$0,"habit."+h.id.uuidString+".\($0)")}}
                let keys=Set(wanted.map{$0.2})
                center.removePendingNotificationRequests(withIdentifiers:old.filter{!keys.contains($0)})
                message=""
                guard !wanted.isEmpty else{return}
                guard try await center.requestAuthorization(options:[.sound,.alert]) else{message="请在系统设置里允许 KongDo 发送通知。";return}
                for (h,weekday,key) in wanted {
                    try Task.checkCancellation()
                    guard let time=h.reminder else{continue}
                    var date=DateComponents()
                    date.hour=time/60
                    date.minute=time%60
                    if weekday>0 {date.weekday=weekday%7+1}
                    let content=UNMutableNotificationContent()
                    content.title="KongDo · 习惯提醒"
                    content.body=h.name+" · "+h.rhythm.rawValue+" \(h.target) "+h.unit
                    content.sound = .default
                    let trigger=UNCalendarNotificationTrigger(dateMatching:date,repeats:true)
                    try await center.add(UNNotificationRequest(identifier:key,content:content,trigger:trigger))
                }
            } catch is CancellationError {} catch {message=error.localizedDescription}
        }
    }
}
func habitChecks() throws {
    let monday=Civil.week(Date())
    let tue=Civil.plus(monday,1),wed=Civil.plus(monday,2)
    var h=Habit(name:"阅读",start:monday,target:2,reminder:540)
    h.log(2,on:monday,today:wed)
    h.log(2,on:wed,today:wed)
    h.log(5,on:Civil.plus(wed,1),today:wed)
    precondition(h.manual.count==2 && HabitStats(h,[],now:wed).streak==1)
    h.log(2,on:tue,today:wed)
    let full=HabitStats(h,[],now:wed)
    precondition(full.streak==3 && full.rate==100)
    h.log(0,on:tue,today:wed)
    h.rhythm = .weekly
    let week=HabitStats(h,[],now:wed)
    precondition(week.total(wed)==4 && week.periods.count==1)
    h.rhythm = .chosen
    h.weekdays=[1,3]
    precondition(HabitStats(h,[],now:wed).streak==2 && h.reminderDays==[1,3])
    h.rhythm = .daily
    h.byFocus=true
    h.unit="分钟"
    var run=FocusRun(kind:.up,title:"阅读",limit:0,since:tue.addingTimeInterval(-60))
    run.habitID=h.id
    run.pause(tue.addingTimeInterval(120))
    let linked=HabitStats(h,[run],now:wed)
    precondition(linked.count(monday)==3 && linked.count(tue)==2)
    var writing=Habit(name:"写作",start:monday,target:2)
    writing.log(1,on:monday,today:wed)
    var timer=FocusBook(active:FocusRun(kind:.tomato,habitID:writing.id,title:writing.name,limit:120,since:tue.addingTimeInterval(-90),countsForHabit:true))
    timer.active?.pause(tue.addingTimeInterval(-30))
    timer.active?.since=tue
    timer.finish(tue.addingTimeInterval(90))
    timer.finish(wed)
    let round=timer.history[0]
    var old=round
    old.id=UUID()
    old.countsForHabit=nil
    timer.history.append(old)
    for kind in [ClockKind.tomato,.up,.down,.short,.long] {
        timer.active=FocusRun(kind:kind,habitID:writing.id,title:"写作",limit:120,since:tue,countsForHabit:true)
        timer.finish(tue.addingTimeInterval(kind == .tomato ? 59:120))
    }
    timer.active=round
    timer.finish(wed,save:false)
    let result=HabitStats(writing,timer.history+[run],now:wed)
    precondition(result.total(monday)==2 && result.total(tue)==0 && result.hits==1)
    precondition(result.focusMinutes[Habit.key(monday)]==2 && result.focusMinutes[Habit.key(tue)]==6)
    writing.unit="页"
    precondition(HabitStats(writing,timer.history,now:wed).total(monday)==1)
    writing.rhythm = .chosen
    writing.weekdays=[1]
    precondition(writing.availableForFocus(monday) && !writing.availableForFocus(tue))
    writing.archived=true
    precondition(!writing.availableForFocus(monday))
    var daily=Habit(name:"日课",start:monday)
    daily.log(1,on:monday,today:wed)
    daily.log(1,on:wed,today:wed)
    daily.skips=[Habit.key(tue):SkipRecord("出差")]
    let stats=HabitStats(daily,[],now:wed)
    precondition(stats.rate==100 && stats.streak==2 && stats.hits==2 && !daily.availableForFocus(tue))
    var recurring=Todo(title:"备课",due:monday,cycle:.daily,lead:0)
    recurring.occurrencesLeft=2
    var saved=Archive(items:[recurring],focus:timer,habits:[h,writing,daily])
    saved.skipTask(recurring.id,"  临时会议 ",now:monday)
    saved.skipTask(recurring.id,"改期",now:monday)
    precondition(saved.items.count==2 && saved.items[1].due==tue && saved.items[1].isPending)
    precondition(saved.items[0].skipped?.reason=="改期" && saved.items[0].alertDate==nil)
    precondition(saved.badges(wed)["skipped"]==1 && saved.badges(wed)["done"]==nil)
    precondition(TodayPlan(saved,now:wed).overdue.count==1)
    var restored=saved
    restored.items[0].skipped=nil
    restored.setCompleted([recurring.id],true,now:wed)
    precondition(restored.items.count==2 && restored.items[0].completed==wed)
    let copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(saved)).validated()
    precondition(copy==saved)
    h.archived=true
    precondition(h.reminderDays.isEmpty)
    print("Habit checks passed: backfill, undo, future exclusion, streak, week, weekdays, reminder rules, focus split, complete habit tomatoes, partial rounds, manual units and persistence")
}
