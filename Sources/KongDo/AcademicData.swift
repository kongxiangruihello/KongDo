import Foundation

struct Term:Identifiable,Codable,Equatable {
    var id=UUID()
    var name=""
    var first=Civil.week(Date())
    var weeks=18
    var suspended:[Todo]=[]
    var periods:[BellPeriod]?
    var revisions:[LessonRevision]?
    func number(_ d:Date)->Int {
        let days=Civil.cal.dateComponents([.day],from:first,to:Civil.week(d)).day ?? 0
        return days/7+1
    }
    func lessons(_ name:String,room:String,weekday:Int,hour:Date,length:Int,range:ClosedRange<Int>,strideBy:Int)->[Todo] {
        let c=Civil.cal
        return stride(from:range.lowerBound,through:range.upperBound,by:strideBy).compactMap{week in
            let d=Civil.plus(first,(week-1)*7+weekday-1)
            guard let start=c.date(bySettingHour:c.component(.hour,from:hour),minute:c.component(.minute,from:hour),second:0,of:d) else{return nil}
            var t=Todo(title:name,notes:room,labels:"教学")
            t.termID=id
            t.schedule(start,minutes:length)
            return t
        }
    }
}
struct Manuscript:Identifiable,Codable,Equatable {
    var id=UUID()
    var name=""
    var target=100000
    var baseline=0
    var daily=1000
    var log:[Int:Int]=[:]
    var archived=false
    var chapters:[Chapter]?
    var total:Int {baseline+log.values.reduce(0,+)}
    func estimate(_ now:Date)->Date? {
        guard target>total else{return nil}
        let day=Civil.cal.startOfDay(for:now)
        let sum=(0..<14).reduce(0){$0+(log[Habit.key(Civil.plus(day,-$1))] ?? 0)}
        guard sum>0 else{return nil}
        let count=Int(ceil(Double(target-total)*14/Double(sum)))
        return count<=36500 ? Civil.plus(day,count):nil
    }
    var valid:Bool {
        let list=chapters ?? []
        return Set(list.map{$0.id}).count==list.count && list.allSatisfy{$0.valid} && (1...100000000).contains(target) && (1...1000000).contains(daily) && (0...100000000).contains(baseline) && log.values.allSatisfy{(0...1000000).contains($0)}
    }
}
struct Academy:Codable,Equatable {
    var terms:[Term]=[]
    var books:[Manuscript]=[]
    var templates:[Todo]=[]
    var recesses:[Recess]?
    var valid:Bool {
        validBreaks && Set(terms.map(\.id)).count==terms.count && Set(books.map(\.id)).count==books.count &&
        Set(templates.map(\.id)).count==templates.count && books.allSatisfy{$0.valid} &&
        terms.allSatisfy{(1...52).contains($0.weeks) && BellPeriod.valid($0.bells)}
    }
}
extension Archive {
    var school:Academy {
        get{academy ?? Academy()}
        set{academy=newValue}
    }
    mutating func suspendLesson(_ id:UUID){
        guard let i=items.firstIndex(where:{$0.id==id}),let k=school.terms.firstIndex(where:{$0.id==items[i].termID}) else{return}
        let saved=items.remove(at:i)
        school.terms[k].suspended.append(saved)
    }
    mutating func resumeLesson(_ id:UUID,term:UUID,at start:Date?=nil){
        guard let k=school.terms.firstIndex(where:{$0.id==term}),let i=school.terms[k].suspended.firstIndex(where:{$0.id==id}) else{return}
        var t=school.terms[k].suspended.remove(at:i)
        if let start {t.schedule(start,minutes:t.minutes)}
        if !groups.contains(where:{$0.id==t.list}) {t.list=nil}
        if !objectives.contains(where:{$0.phases.contains(where:{$0.id==t.phase})}) {t.phase=nil}
        items.append(t)
    }
}
extension Todo {
    func asTemplate()->Todo {
        Todo(title:title,priority:priority,notes:notes,labels:labels,steps:steps.map{$0.fresh},richNote:richNote)
    }
    func subsequent(_ date:Date)->Date? {
        if let n=occurrencesLeft,n<=1 {return nil}
        if let days=followingDays {
            let k=Habit.key(date)
            guard let next=days.first(where:{$0>k}),let day=Recess.date(next) else{return nil}
            return timed ? ScheduleDraft.combine(day,anchor ?? date):day
        }
        if let extraRule {
            guard let next=extraRule.next(date,anchor:anchor ?? date) else{return nil}
            if let until,Civil.cal.startOfDay(for:next)>Civil.cal.startOfDay(for:until){return nil}
            return next
        }
        guard let cycle else{return nil}
        var d=date
        for _ in 0..<min(99,max(1,interval ?? 1)){
            guard let next=(cycle == .monthly && lastWeekday==true ? Self.monthEnd(d,offset:1):cycle.following(d,anchor:anchor ?? date)) else{return nil}
            d=next
        }
        if let until, Civil.cal.startOfDay(for:d)>Civil.cal.startOfDay(for:until){return nil}
        return d
    }
}
func academicChecks() throws {
    let c=Civil.cal
    let monday=Civil.week(Date())
    let term=Term(name:"春季",first:monday)
    let lessons=term.lessons("论语",room:"教室",weekday:3,hour:monday,length:90,range:1...18,strideBy:2)
    precondition(lessons.count==9 && term.number(lessons[8].blockStart!)==17)
    var a=Archive(items:lessons,academy:Academy(terms:[term]))
    a.suspendLesson(lessons[0].id)
    precondition(a.items.count==8 && a.school.terms[0].suspended.count==1)
    a.resumeLesson(lessons[0].id,term:term.id,at:monday)
    precondition(a.items.count==9 && a.items.last?.blockStart==monday)
    var b=Manuscript(name:"书稿",target:1500)
    b.log[Habit.key(monday)]=1400
    precondition(b.estimate(monday)==Civil.plus(monday,1))
    a.school.books=[b]
    let t=Todo.parse("每隔3天整理文献",now:monday)
    precondition(t.interval==3 && t.subsequent(monday)==Civil.plus(monday,3))
    var x=t
    x.until=Civil.plus(monday,2)
    precondition(x.subsequent(monday)==nil)
    let parsed=Todo.parse("2027年3月8日下午两点备课",now:monday)
    precondition(parsed.title=="备课" && c.component(.hour,from:parsed.due!)==14 && Habit.key(parsed.due!)==20270308)
    precondition(lessons[0].asTemplate().termID==nil && lessons[0].asTemplate().due==nil)
    let restored=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(a)).validated()
    precondition(restored==a)
    print("Academic tests passed: term weeks, alternate weeks, cancellation, makeup, writing projection, templates, parsing, intervals, persistence")
}
