import Foundation

// The interval is half-open. A class ending at midnight belongs only to the previous day.
struct VisibleSchedule {
    let rows:[Todo]
    var byDay=[Date:[Todo]]()
    init(_ data:Archive,days:[Date],lessonsOnly:Bool=false,list:UUID?=nil) {
        guard let first=days.first,let last=days.last else{rows=[];return}
        let calendar=Civil.cal,limit=Civil.plus(last,1)
        var selected=[(Date,Todo)]()
        for t in data.items where !t.trashed && t.completed==nil && (list==nil || t.list==list) {
            if let end=t.due,end>=first,(!lessonsOnly || t.termID != nil) {
                if t.timed {
                    let start=end.addingTimeInterval(-Double(t.minutes*60))
                    if end>first && start<limit {selected.append((start,t))}
                } else if end<limit {selected.append((calendar.startOfDay(for:end),t))}
            }
            if !lessonsOnly,let blocks=t.blocks {
                for b in blocks where b.start<limit && b.end>first {
                    selected.append((b.start,b.display(t)))
                }
            }
        }
        selected.sort{$0.0<$1.0}
        rows=selected.map{$0.1}
        for (start,row) in selected {
            var day=max(first,calendar.startOfDay(for:start))
            byDay[day,default:[]].append(row)
            if row.timed,let end=row.due {
                while day<last {
                    day=calendar.date(byAdding:.day,value:1,to:day) ?? limit
                    if day>=end || day>=limit {break}
                    byDay[day,default:[]].append(row)
                }
            }
        }
    }
}

func workloadChecks() {
    let start=Recess.date(20270301)!
    let days=(0..<42).map{Civil.plus(start,$0)}
    let group=Grouping(name:"研究")
    let phases=(1...80).map{GoalPhase(title:"阶段 "+String($0))}
    let goal=LongGoal(name:"研究计划",phases:phases)
    var db=Archive(groups:[group],goals:[goal])
    for i in 0..<12000 {
        let date=Civil.plus(start,i%1825-900)
        var t=Todo(title:"整理史料 "+String(i),list:i%3==0 ? group.id:nil,due:date,phase:phases[i%80].id)
        if i%4==0 {t.schedule(date.addingTimeInterval(23*3600),minutes:i%8==0 ? 60:105)}
        if i%5==0 {t.blocks=[WorkBlock(start:date.addingTimeInterval(84600),minutes:75)]}
        if i%19==0 {t.completed=date}
        if i%23==0 {t.trashed=true}
        db.items.append(t)
    }
    for i in 0..<10 {
        let term=Term(name:"学期 "+String(i),first:Civil.plus(start,(i-5)*182))
        db.school.terms.append(term)
        for d in 1...6 {
            let hour=BellPeriod.date(490)
            db.items+=term.lessons("教学",room:"教室",weekday:d,hour:hour,length:90,range:1...18,strideBy:1)
        }
    }
    let clock=ProcessInfo.processInfo
    func milliseconds(_ origin:Double)->String {String(format:"%.2f",(clock.systemUptime-origin)*1000)}
    let before=clock.systemUptime
    let original=db.calendarRows.sorted{($0.blockStart ?? start)<($1.blockStart ?? start)}
    let reference=days.map{day in original.filter{$0.occurs(day)}.map(\.id)}
    let prior=milliseconds(before)
    let mark=clock.systemUptime
    let current=VisibleSchedule(db,days:days)
    let actual=days.map{(current.byDay[$0] ?? []).map(\.id)}
    let indexed=milliseconds(mark)
    precondition(reference==actual && current.rows.count==Set(actual.flatMap{$0}).count)
    let selected=VisibleSchedule(db,days:days,list:group.id)
    precondition(selected.rows.map(\.id)==current.rows.filter{$0.list==group.id}.map(\.id))
    let courses=VisibleSchedule(db,days:days,lessonsOnly:true)
    precondition(courses.rows.count==36 && courses.rows.allSatisfy{$0.termID != nil})
    let term=db.school.terms[5]
    let week=WeekSchedule(term,1,db.items)
    precondition(week.columns.flatMap{$0}.count==6 && week.conflicts.isEmpty)
    let collision=term.lessons("重叠",room:"",weekday:1,hour:BellPeriod.date(500),length:10,range:1...1,strideBy:1)
    precondition(WeekSchedule(term,1,db.items+collision).conflicts.count==2)
    let projectStart=clock.systemUptime
    let tasks=goal.tasks(db.items)
    let calendar=ProjectMonth(goal,tasks,month:start)
    let projectTime=milliseconds(projectStart)
    precondition(goal.totalsByPhase(tasks).values.reduce(0){$0+$1.count}==tasks.count)
    for date in calendar.days {
        let next=Civil.plus(date,1)
        var ids=Set<UUID>()
        for task in tasks {
            if let due=task.due,due>=date && due<next {ids.insert(task.id)}
            if task.timed,let begin=task.blockStart,let due=task.due,begin<next && due>=date {ids.insert(task.id)}
            for block in task.work where block.start<next && block.end>date {ids.insert(block.id)}
        }
        precondition(Set((calendar.agenda[date] ?? []).map(\.id))==ids)
    }
    precondition(DeskWidth(1024,compact:false).automatic && DeskWidth(1024,compact:false).narrow)
    precondition(!DeskWidth(1220,compact:false).automatic && !DeskWidth(1440,compact:false).narrow)
    precondition(!DeskWidth(1024,compact:true).automatic && !DeskWidth(1120,compact:false,immersive:true).automatic)
    print("Workload checks passed: \(db.items.count) records, 10 terms, 80 phases, 42 days. Calendar reference \(prior) ms, indexed \(indexed) ms, project month \(projectTime) ms")
}
