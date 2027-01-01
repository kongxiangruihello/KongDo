import SwiftUI

struct ProjectMonth {
    struct Entry:Identifiable {
        let id:UUID
        let title:String
        let task:Todo?
        let symbol:String
        let done:Bool
    }
    let first:Date
    let days:[Date]
    let unscheduled:[Todo]
    var agenda=[Date:[Entry]]()
    init(_ goal:LongGoal,_ tasks:[Todo],month:Date){
        let cal=Civil.cal
        let anchor=cal.dateInterval(of:.month,for:month)!.start
        first=anchor
        let monday=Civil.week(anchor)
        let finish=cal.date(byAdding:.month,value:1,to:anchor)!
        let count=((GanttGrid.days(monday,finish)+6)/7)*7
        days=(0..<count).map{Civil.plus(monday,$0)}
        unscheduled=tasks.filter{$0.due==nil && $0.projectStart==nil && $0.work.isEmpty}
        if let deadline=goal.deadline {
            agenda[cal.startOfDay(for:deadline),default:[]].append(Entry(id:goal.id,title:"项目截止",task:nil,symbol:"flag.fill",done:false))
        }
        let limit=Civil.plus(monday,count)
        for t in tasks {
            if let end=t.finalDay ?? t.plannedDay,end>=monday {
                let start=t.milestone==true ? end:min(t.plannedDay ?? end,end)
                var day=max(start,monday)
                while day<=end && day<limit {
                    let icon=t.milestone==true ? "diamond.fill":day==end && t.due != nil ? "calendar":"minus"
                    let label=day==end && t.due != nil ? "截止":day==start ? "开始":"进行中"
                    let time=t.timed && day==end ? t.due.map{BellPeriod.clock(BellPeriod.minute($0))+" "} ?? "":""
                    agenda[day,default:[]].append(Entry(id:t.id,title:time+label+" · "+t.title,task:t,symbol:icon,done:t.completed != nil))
                    day=cal.date(byAdding:.day,value:1,to:day) ?? limit
                }
            }
            for block in t.work where block.start<limit && block.end>monday {
                var date=max(monday,cal.startOfDay(for:block.start))
                while date<block.end && date<limit {
                    let time=BellPeriod.clock(BellPeriod.minute(block.start))+"–"+BellPeriod.clock(BellPeriod.minute(block.end))
                    agenda[date,default:[]].append(Entry(id:block.id,title:time+" · "+t.title,task:t,symbol:"clock",done:block.done))
                    date=cal.date(byAdding:.day,value:1,to:date) ?? limit
                }
            }
        }
    }
}

struct ProjectCalendar:View {
    let goal:LongGoal
    let tasks:[Todo]
    let open:(Todo)->Void
    let edit:()->Void
    @State private var selected=Civil.cal.startOfDay(for:Date())
    @State private var phase:UUID?
    private func shift(_ delta:Int){
        if let new=Civil.cal.date(byAdding:.month,value:delta,to:selected){selected=new}
    }
    var body:some View {
        let filtered=phase.map{goal.totalsByPhase(tasks)[$0] ?? []} ?? tasks
        let grid=ProjectMonth(goal,filtered,month:selected)
        let entries=grid.agenda[selected] ?? []
        VStack(alignment:.leading,spacing:12){
            HStack{
                Text(selected.formatted(.dateTime.year().month(.wide))).font(.folio(22))
                Button{shift(-1)}label:{Image(systemName:"chevron.left")}
                Button("今天"){selected=Civil.cal.startOfDay(for:Date())}
                Button{shift(1)}label:{Image(systemName:"chevron.right")}
                if let due=goal.deadline {Button("项目截止日"){selected=Civil.cal.startOfDay(for:due)}}
                Spacer()
                Picker("阶段",selection:$phase){
                    Text("全部阶段").tag(nil as UUID?)
                    ForEach(goal.phases){p in Text(p.outlineName).tag(Optional(p.id))}
                }.frame(width:230)
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:7),spacing:5){
                ForEach(Habit.labels,id:\.self){label in Text("周"+label).font(.caption).foregroundStyle(.secondary)}
                ForEach(grid.days,id:\.self){day in
                    cell(day,grid.agenda[day] ?? [],grid.first)
                }
            }
            HStack{
                Text(ProjectReview.date(selected)).font(.folio(18))
                Text("\(entries.count) 项安排").foregroundStyle(.secondary)
                Spacer()
                if !grid.unscheduled.isEmpty {
                    Menu("未排期 · "+String(grid.unscheduled.count)){
                        ForEach(grid.unscheduled){t in Button(t.title){open(t)}}
                    }.fixedSize()
                }
            }
            ForEach(entries){entry in
                Button{if let row=entry.task {open(row)}else{edit()}}label:{
                    HStack{
                        Image(systemName:entry.symbol).foregroundStyle(goal.projectColor)
                        Text(entry.title).strikethrough(entry.done)
                        Spacer()
                        if let id=entry.task?.phase,let p=goal.phases.first(where:{$0.id==id}){Text(goal.phaseName(p)).foregroundStyle(.secondary)}
                        Image(systemName:"chevron.right")
                    }.padding(8).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.onChange(of:goal.phases){if !goal.phases.contains(where:{$0.id==phase}) {phase=nil}}
    }
    private func cell(_ day:Date,_ entries:[ProjectMonth.Entry],_ first:Date)->some View {
        let same=Civil.cal.isDate(day,equalTo:first,toGranularity:.month)
        return Button{selected=day}label:{
            VStack(alignment:.leading,spacing:4){
                HStack{
                    Text(String(Civil.cal.component(.day,from:day))).bold()
                    if Civil.cal.isDateInToday(day){Text("今").foregroundStyle(Color.accentColor)}
                    Spacer()
                    if entries.count>2 {Text("+\(entries.count-2)").foregroundStyle(.secondary)}
                }
                ForEach(entries.prefix(2)){e in
                    HStack(spacing:3){
                        Image(systemName:e.symbol).foregroundStyle(e.task==nil ? Color.orange:goal.projectColor)
                        Text(e.title).lineLimit(1).strikethrough(e.done)
                    }.help(e.title)
                }
            }.font(.caption).padding(7).frame(maxWidth:.infinity,minHeight:74,alignment:.topLeading)
                .background(goal.projectColor.opacity(day==selected ? 0.17:0.045),in:RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).stroke(day==selected ? goal.projectColor:Color.clear))
                .opacity(same ? 1:0.55).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
