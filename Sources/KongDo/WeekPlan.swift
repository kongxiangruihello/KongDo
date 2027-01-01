import SwiftUI

struct DaySlot:Identifiable {
    let task:Todo
    var id:UUID {task.id}
    let lane:Int
    var count=1
    var conflict=false
    var span=1

    static func layout(_ items:[Todo],day:Date)->[DaySlot] {
        let ordered=items.filter{$0.timed && $0.occurs(day)}.sorted {
            let a=$0.blockStart!,b=$1.blockStart!
            return a==b ? $0.id.uuidString<$1.id.uuidString:a<b
        }
        var output=[DaySlot](),ends=[Date]()
        var first=0
        func closeGroup(){
            for i in first..<output.count {
                output[i].count=ends.count
                output[i].conflict=ends.count>1
            }
            // Expand into consecutive free lanes without covering a later event.
            if ends.count>1 && ends.count<=32 {
                let lanes=Dictionary(grouping:first..<output.count,by:{output[$0].lane})
                var cursor=Array(repeating:0,count:ends.count)
                for i in first..<output.count {
                    let start=output[i].task.blockStart!,end=output[i].task.due!
                    for j in (output[i].lane+1)..<ends.count {
                        guard let indices=lanes[j] else{break}
                        while cursor[j]<indices.count && output[indices[cursor[j]]].task.due!<=start {cursor[j]+=1}
                        if cursor[j]<indices.count && output[indices[cursor[j]]].task.blockStart!<end {break}
                        output[i].span+=1
                    }
                }
            }
            first=output.count
            ends.removeAll(keepingCapacity:true)
        }
        for task in ordered {
            let start=task.blockStart!
            if ends.allSatisfy({$0<=start}) {closeGroup()}
            let lane=ends.firstIndex(where:{$0<=start}) ?? ends.count
            if lane==ends.count {ends.append(task.due!)} else {ends[lane]=task.due!}
            output.append(DaySlot(task:task,lane:lane))
        }
        closeGroup()
        return output
    }
}

extension Todo {
    func calendarRange(on day:Date)->String {
        guard let start=blockStart,let end=due,timed else{return "全天"}
        let next=Civil.plus(day,1)
        let a=start<day ? "接前日":start.formatted(date:.omitted,time:.shortened)
        let b=end>next ? "续次日":end==next ? "24:00":end.formatted(date:.omitted,time:.shortened)
        return a+" – "+b
    }
    func movedTo(_ day:Date,offset:Int?)->Todo {
        var copy=self
        if let offset {
            let last=max(0,Int(Civil.plus(day,1).timeIntervalSince(day)/60)-1)
            copy.schedule(day.addingTimeInterval(Double(min(last,max(0,offset)))*60),minutes:minutes)
        } else if timed,let start=blockStart {
            let delta=Civil.cal.dateComponents([.day],from:Civil.cal.startOfDay(for:start),to:day).day ?? 0
            copy.schedule(Civil.plus(start,delta),minutes:minutes)
        } else {copy.due=day;copy.anchor=nil}
        return copy
    }
}

struct PlanSummary:View {
    let days:[Date]
    let tasks:[Todo]
    let terms:[Term]
    @Binding var lessonsOnly:Bool
    @Binding var snap:Int
    var body:some View {
        let first=days[0],end=Civil.plus(days.last!,1)
        let rows=tasks.filter{t in
            guard let s=t.blockStart,let e=t.due else{return false}
            return s<end && (t.timed ? e>first:s>=first)
        }
        let minutes=rows.filter{$0.timed}.reduce(0){total,t in
            total+Int(min(end,t.due!).timeIntervalSince(max(first,t.blockStart!))/60)
        }
        let term=terms.first{(1...$0.weeks).contains($0.number(first))}
        return HStack(spacing:14){
            if let term {
                Text("第 \(term.number(first)) 教学周").fontWeight(.semibold).foregroundStyle(.indigo).help(term.name)
            }
            Label("\(rows.count) 项",systemImage:"calendar")
            Label("\(rows.filter{$0.termID != nil}.count) 节课",systemImage:"graduationcap")
            Label("\(minutes/60) 小时 \(minutes%60) 分",systemImage:"clock").help("按当前日期范围逐项累计，重叠时间分别计入")
            Spacer()
            Toggle("仅课程",isOn:$lessonsOnly).toggleStyle(.button)
            Picker("排程间隔",selection:$snap){
                ForEach([5,15,30],id:\.self){n in Text("\(n) 分钟").tag(n)}
            }.fixedSize()
        }.font(.callout).padding(.horizontal,16).padding(.vertical,8).background(Color.accentColor.opacity(0.055))
    }
}

struct NowRule:View {
    let scale:CalendarScale
    let date:Date
    var body:some View {
        TimelineView(.everyMinute){context in
            if Civil.cal.isDate(date,inSameDayAs:context.date) {
                Rectangle().fill(Color.red).frame(height:1.5)
                    .overlay(alignment:.leading){Circle().fill(.red).frame(width:7,height:7)}
                    .offset(y:CGFloat(context.date.timeIntervalSince(date)/60)*scale.unit)
            }
        }.allowsHitTesting(false)
    }
}

func weekPlanChecks(){
    let day=Civil.week(Date())
    var a=Todo(title:"写作"),b=Todo(title:"研讨"),c=Todo(title:"读书")
    a.schedule(day,minutes:60)
    b.schedule(day.addingTimeInterval(1800),minutes:60)
    c.schedule(day.addingTimeInterval(3600),minutes:60)
    let slots=DaySlot.layout([c,b,a],day:day)
    precondition(slots.map{$0.lane}==[0,1,0] && slots.allSatisfy{$0.count==2 && $0.conflict})
    let term=Term(first:day)
    let lesson=term.lessons("导读",room:"教室",weekday:1,hour:day,length:90,range:1...1,strideBy:1)[0]
    let moved=lesson.movedTo(Civil.plus(day,7),offset:1410)
    precondition(moved.termID==term.id && moved.minutes==90 && moved.id==lesson.id)
    precondition(term.number(moved.blockStart!)==2)
    precondition(moved.calendarRange(on:Civil.plus(day,7)).contains("续次日"))
    precondition(moved.calendarRange(on:Civil.plus(day,8)).contains("接前日"))
    let fresh=Todo(title:"待排").movedTo(day,offset:485)
    precondition(fresh.timed && fresh.minutes==30 && fresh.occurs(day))
    print("Week planner checks passed: lane reuse, cross-day labels, unscheduled drop and lesson identity")
}
