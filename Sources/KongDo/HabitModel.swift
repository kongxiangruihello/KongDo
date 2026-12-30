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
    let periods:[Date]
    let totals:[Date:Int]
    init(_ h:Habit,_ history:[FocusRun],now:Date=Date()){
        habit=h
        let last=Civil.cal.startOfDay(for:min(h.archivedOn ?? now,now))
        today=last
        var minutes=[Int:Int]()
        if h.byFocus {
            let runs=history.filter{$0.habitID==h.id && !$0.kind.rest}
            for (date,seconds) in FocusBook(history:runs).daily(){
                minutes[Habit.key(date)]=Int(seconds/60)
            }
        }
        auto=minutes
        var values=[Date:Int]()
        var keys=[Date]()
        var d=Civil.cal.startOfDay(for:h.start)
        while d<=last {
            if h.scheduled(d){
                let period=h.period(d)
                if values[period]==nil {keys.append(period)}
                let key=Habit.key(d)
                values[period,default:0]+=(h.manual[key] ?? 0)+(minutes[key] ?? 0)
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
    let saved=Archive(habits:[h])
    let copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(saved)).validated()
    precondition(copy==saved)
    h.archived=true
    precondition(h.reminderDays.isEmpty)
    print("Habit checks passed: backfill, undo, future exclusion, streak, week, weekdays, reminder rules, focus split and persistence")
}
