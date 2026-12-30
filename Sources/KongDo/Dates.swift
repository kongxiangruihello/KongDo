import Foundation

enum Civil {
    static var cal:Calendar {
        var c=Calendar(identifier:.gregorian)
        c.firstWeekday=2
        c.timeZone = .current
        return c
    }
    static func plus(_ date:Date,_ days:Int)->Date {cal.date(byAdding:.day,value:days,to:date) ?? date}
    static func week(_ date:Date)->Date {plus(cal.startOfDay(for:date),-((cal.component(.weekday,from:date)+5)%7))}
    static func label(_ date:Date)->String {
        var lunar=Calendar(identifier:.chinese)
        lunar.timeZone = .current
        let m=lunar.component(.month,from:date),d=lunar.component(.day,from:date)
        let words=["","一","二","三","四","五","六","七","八","九","十","冬","腊"]
        let moon:String
        if d==1 {moon=(lunar.dateComponents([.month],from:date).isLeapMonth==true ? "闰":"")+(m==1 ? "正":words[m])+"月"}
        else if d%10==0 {moon=["","初十","二十","三十"][d/10]}
        else {moon=["初","十","廿"][d/10]+words[d%10]}
        let year=cal.component(.year,from:date)
        let key=100*cal.component(.month,from:date)+cal.component(.day,from:date)
        let holidays:[ClosedRange<Int>]
        let work:[Int]
        switch year {
        case 2026:
            holidays=[101...103,215...223,404...406,501...505,619...621,925...927,1001...1007]
            work=[104,214,228,509,920,1010]
        case 2027:
            holidays=[101...103,205...213,403...405,501...505,609...609,915...915,1001...1007]
            work=[131,214,508,926,1009]
        default:return moon
        }
        if work.contains(key){return "班 · "+moon}
        if let i=holidays.firstIndex(where:{$0.contains(key)}){
            return ["元旦","春节","清明","劳动节","端午","中秋","国庆"][i]+"休 · "+moon
        }
        return moon
    }
}
extension Todo {
    var minutes:Int {min(525600,max(1,duration ?? 30))}
    var blockStart:Date? {due.map{timed ? $0.addingTimeInterval(-60*Double(minutes)):Civil.cal.startOfDay(for:$0)}}
    func occurs(_ day:Date)->Bool {
        guard let end=due,let start=blockStart,!trashed,completed==nil else{return false}
        return timed ? end>day && start<Civil.plus(day,1):start==day
    }
    func overlaps(_ other:Todo)->Bool {
        guard id != other.id,timed,other.timed,let a=blockStart,let b=other.blockStart,let x=due,let y=other.due else{return false}
        return a<y && b<x
    }
    mutating func schedule(_ start:Date,minutes length:Int){
        timed=true
        duration=min(525600,max(1,length))
        due=start.addingTimeInterval(60*Double(minutes))
        anchor=nil
    }
}
func calendarChecks(){
    let c=Civil.cal
    let day=c.date(from:DateComponents(year:2027,month:2,day:6))!
    precondition(Civil.label(day).contains("春节") && Civil.label(Civil.plus(day,8)).contains("班"))
    precondition(c.component(.weekday,from:Civil.week(day))==2)
    var a=Todo(title:"跨日"),b=Todo(title:"备课")
    a.schedule(day.addingTimeInterval(-1800),minutes:60)
    precondition(a.occurs(day) && a.occurs(Civil.plus(day,-1)))
    b.schedule(day,minutes:30)
    precondition(a.overlaps(b))
    b.schedule(a.due!,minutes:45)
    precondition(!a.overlaps(b))
    a.schedule(a.blockStart!,minutes:30)
    precondition(!a.occurs(day))
    let old=Todo(title:"旧版",due:day,timed:true)
    precondition(old.minutes==30 && old.due==day)
    print("Calendar boundaries, lunar labels, holiday overrides, resizing, overlaps and old deadlines passed")
}
