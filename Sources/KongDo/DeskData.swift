import SwiftUI

enum DeskBlock:String,CaseIterable,Identifiable {
    case today="今日任务",schedule="今日时间轴",writing="项目与写作",recent="最近笔记",late="已逾期",focus="今日专注",habits="今日习惯",year="年度足迹",hours="专注分布"
    var id:String {rawValue}
    static func order(_ value:String)->[Self]{
        var list=[Self]()
        for key in value.split(separator:"|"){
            if let block=Self(rawValue:key=="目标与写作" ? "项目与写作":String(key)),!list.contains(block){list.append(block)}
        }
        return list+allCases.filter{!list.contains($0)}
    }
    static func encode(_ blocks:[Self])->String {blocks.map(\.rawValue).joined(separator:"|")}
    var symbol:String {
        switch self {
        case .today:return "checklist"
        case .focus:return "timer"
        case .writing:return "book"
        case .hours:return "chart.bar"
        case .year:return "calendar"
        case .habits:return "leaf"
        case .schedule:return "clock"
        case .recent:return "note.text"
        case .late:return "exclamationmark.circle"
        }
    }
}

enum WorkArea:String,CaseIterable,Identifiable {
    case teaching="教学",research="科研",writing="写作",reading="阅读",other="其他"
    var id:String {rawValue}
    var tone:Color {
        switch self{
        case .teaching:return Color(red:0.31,green:0.48,blue:0.72)
        case .research:return Color(red:0.10,green:0.55,blue:0.49)
        case .writing:return Color(red:0.78,green:0.43,blue:0.27)
        case .reading:return Color(red:0.59,green:0.45,blue:0.69)
        case .other:return .secondary
        }
    }
    static func resolve(_ item:Todo,phases:Set<UUID>,lists:[UUID:String])->Self {
        if let name=item.workArea,let value=Self(rawValue:name){return value}
        if item.termID != nil {return .teaching}
        if item.pages != nil {return .reading}
        for tag in item.tags {
            if let area=Self(rawValue:tag){return area}
        }
        if let id=item.phase,phases.contains(id){return .research}
        if let list=item.list,let name=lists[list],let value=Self(rawValue:name){return value}
        return .other
    }
}

struct HourTotals {
    var byArea=[WorkArea:Double]()
    var total:Double {byArea.values.reduce(0,+)}
    init(_ archive:Archive,start:Date,end:Date){
        let groups=Dictionary(uniqueKeysWithValues:archive.groups.map{($0.id,$0.name)})
        let phases=Set(archive.objectives.filter{$0.research==true}.flatMap{$0.phases.map(\.id)})
        let tasks=Dictionary(uniqueKeysWithValues:archive.items.map{($0.id,$0)})
        for run in archive.focus?.history ?? [] where !run.kind.rest {
            let sum=run.pieces.reduce(0.0){partial,p in
                partial+max(0,min(end,p.end).timeIntervalSince(max(start,p.start)))
            }
            if sum<=0 {continue}
            let task=run.taskID.flatMap{tasks[$0]}
            let area=task.map{WorkArea.resolve($0,phases:phases,lists:groups)} ?? .other
            byArea[area,default:0]+=sum
        }
    }
}

struct YearRecord {
    let year:Int
    let lengths:[Int]
    var days=[Int:[Todo]]()
    var count=0
    init(_ items:[Todo],year:Int){
        self.year=year
        let c=Civil.cal
        lengths=(1...12).map{m in
            let first=c.date(from:DateComponents(year:year,month:m,day:1))!
            return c.range(of:.day,in:.month,for:first)!.count
        }
        for t in items where !t.trashed {
            guard let d=t.completed else{continue}
            let date=c.dateComponents([.year,.month,.day],from:d)
            if date.year==year,let month=date.month,let day=date.day {
                days[month*100+day,default:[]].append(t)
                count+=1
            }
        }
    }
}

func deskChecks()throws{
    let initial=DeskBlock.order("今日专注|今日专注|无效")
    precondition(initial.first == .focus && initial.count==DeskBlock.allCases.count && DeskBlock.order(DeskBlock.encode(initial))==initial)
    let date=Civil.cal.date(from:DateComponents(year:2024,month:2,day:29))!
    let t=Todo(title:"课程",completed:date,termID:UUID())
    let read=Todo(title:"阅读",completed:date,pages:20)
    let write=Todo(title:"写作",labels:"写作")
    let override=Todo(title:"归类",labels:"阅读",workArea:"科研")
    let record=YearRecord([t,read,write,Todo(title:"已删除",completed:date,trashed:true)],year:2024)
    precondition(record.count==2 && record.days[229]?.count==2 && record.lengths[1]==29)
    precondition(YearRecord([t],year:2025).count==0 && YearRecord([],year:2025).lengths[1]==28)
    var book=FocusBook()
    for id in [t.id,read.id,write.id,override.id,nil] {
        let piece=DateInterval(start:date.addingTimeInterval(-60),duration:180)
        book.history.append(FocusRun(kind:.up,taskID:id,title:"专注",limit:0,pieces:[piece]))
    }
    book.history.append(FocusRun(kind:.short,title:"休息",limit:300,pieces:[DateInterval(start:date,duration:60)]))
    let archive=Archive(items:[t,read,write,override],focus:book)
    let totals=HourTotals(archive,start:date,end:date.addingTimeInterval(90))
    precondition(totals.total==450 && WorkArea.allCases.allSatisfy{totals.byArea[$0]==90})
    let copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(archive))
    precondition(copy==archive)
    print("Desk checks passed: layout persistence, leap year, completion dates, trash, manual classification, clipped sessions and rest exclusion")
}
