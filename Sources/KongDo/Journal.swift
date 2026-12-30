import SwiftUI

func dayTitle(_ k:Int)->String {String(format:"%04d-%02d-%02d",k/10000,k/100%100,k%100)}

struct DayLog:Codable,Equatable {
    var id=UUID()
    var priorities=["","",""]
    var done=[false,false,false]
    var morning="",research="",teaching="",reading="",writing="",review="",reflection="",tomorrow=""
    func lines(_ personal:Bool)->[String] {
        var result=[String]()
        func add(_ label:String,_ value:String){
            let trimmed=value.trimmingCharacters(in:.whitespacesAndNewlines)
            if !trimmed.isEmpty {result.append(label+"　"+trimmed)}
        }
        add("晨间计划",morning)
        for i in priorities.indices {add(done[i] ? "☑":"☐",priorities[i])}
        add("科研",research);add("教学",teaching);add("阅读",reading);add("写作",writing)
        add("晚间回顾",review)
        if personal {add("个人反思",reflection)}
        add("明日计划",tomorrow)
        return result
    }
    var empty:Bool {priorities.allSatisfy{$0.isEmpty} && [morning,research,teaching,reading,writing,review,reflection,tomorrow].allSatisfy{$0.isEmpty}}
}

extension Archive {
    var logs:[Int:DayLog] {journals ?? [:]}
    var validJournals:Bool {
        Set(logs.values.map(\.id)).count==logs.count && logs.allSatisfy{date,log in
            Recess.date(date) != nil && log.priorities.count==3 && log.done.count==3
        }
    }
    mutating func setLog(_ entry:DayLog,_ key:Int){
        if entry.empty {journals?[key]=nil}
        else {
            if journals==nil {journals=[:]}
            journals?[key]=entry
        }
    }
    func words(_ start:Int,_ end:Int)->Int {
        school.books.reduce(0){n,b in n+b.log.filter{$0.key>=start && $0.key<end}.values.reduce(0,+)}
    }
    func journalSummary(_ report:WorkReport,_ personal:Bool)->String {
        let first=Habit.key(report.start),end=Habit.key(report.end)
        let entries=logs.keys.sorted().filter{$0>=first && $0<end}.compactMap{d -> String? in
            let lines=logs[d]?.lines(personal) ?? []
            return lines.isEmpty ? nil:"### "+dayTitle(d)+"\n"+lines.joined(separator:"\n")
        }
        return (["## 工作日志 · \(entries.count) 天 · 写作 \(words(first,end)) 字"]+entries).joined(separator:"\n\n")
    }
}

struct JournalDay {
    let key:Int,words:Int,seconds:Int
    let completed:[Todo]
    let entry:DayLog
    init(_ a:Archive,_ date:Date){
        let start=Civil.cal.startOfDay(for:date),end=Civil.plus(start,1)
        let k=Habit.key(start)
        key=k;entry=a.logs[k] ?? DayLog()
        words=a.words(k,Habit.key(end))
        seconds=Int(HourTotals(a,start:start,end:end).total)
        completed=a.items.filter{!$0.trashed && ($0.completed.map{$0>=start && $0<end} ?? false)}
    }
    var totals:String {"完成 \(completed.count) 项　专注 \(clockText(seconds))　写作 \(words) 字"}
    func text(_ personal:Bool)->String {
        var lines=["# 工作日志 · "+dayTitle(key),totals]
        lines+=entry.lines(personal)
        if !completed.isEmpty {lines+=["## 已完成"]+completed.map{"- "+$0.title}}
        return lines.joined(separator:"\n\n")
    }
}
