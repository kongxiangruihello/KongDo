import SwiftUI

extension Archive {
    func owner(of task:Todo)->LongGoal? {
        guard let phase=task.phase else{return nil}
        return objectives.first{$0.phases.contains{$0.id==phase}}
    }
    func countsForTransfer()->String {
        "笔记 \(activeNotes.count) · 回收站笔记 \(discardedNotes.count) · 项目 \(objectives.count) · 模板 \(patterns.count) · 项目资料 \(libraryRows.count) · 甘特图原计划 \(objectives.filter{$0.ganttPlan != nil}.count)"
    }
}
extension Todo {
    var destinationFilter:String {
        if trashed {return "trash"}
        if skipped != nil {return "skipped"}
        if completed != nil {return "done"}
        return list?.uuidString ?? "inbox"
    }
    var calendarLink:UUID? {
        guard !trashed,isPending else{return nil}
        if due != nil {return id}
        return work.min{$0.start<$1.start}?.id
    }
}
@MainActor extension Store {
    func showProject(_ id:UUID){
        guard data.objectives.contains(where:{$0.id==id}) else{return}
        searchTarget=id
        module = .goals
    }
    func showListTask(_ id:UUID){
        guard let row=data.items.first(where:{$0.id==id}) else{return}
        taskAction=nil;listSearch="";listFilter=row.destinationFilter
        listSelection=id
        module = .tasks
    }
    func showSchedule(_ row:Todo){
        guard let target=row.calendarLink else{feedback("请先设置任务日期或时间块");return}
        calendarTarget=target;module = .calendar
    }
    func projectTimer(_ id:UUID){
        reconcileClock()
        if let live=book.active {
            if live.taskID==id {module = .focus}
            else {feedback("正在计时 · "+live.title+"，请先结束当前计时")}
            return
        }
        guard let t=data.items.first(where:{$0.id==id}),t.isPending,!t.trashed else{return}
        let minutes=UserDefaults.standard.object(forKey:"focusWork") as? Int ?? 60
        startClock(.tomato,minutes,id)
        if let active=book.active,active.taskID==id {
            focusLink=id;focusRequest=nil
            feedback("番茄计时已开始 · \(active.limit/60) 分钟")
        }
    }
}

struct ProjectRunButton:View {
    @ObservedObject var store:Store
    let row:Todo
    var body:some View {
        let current=store.book.active?.taskID==row.id
        return Button{store.projectTimer(row.id)}label:{
            Image(systemName:current ? "timer.circle.fill":"timer")
                .foregroundStyle(current ? Color.orange:Color.accentColor)
                .frame(width:23,height:23).contentShape(Rectangle())
        }.buttonStyle(.plain).help(current ? "查看当前专注":"开始番茄计时")
    }
}
struct ProjectTaskActions:View {
    @ObservedObject var store:Store
    let row:Todo
    var body:some View {
        HStack(spacing:7){
            if row.isPending {ProjectRunButton(store:store,row:row)}
            Button{store.showListTask(row.id)}label:{Image(systemName:"checklist").frame(width:22,height:22)}.help("在清单中定位")
            if row.calendarLink != nil {
                Button{store.showSchedule(row)}label:{Image(systemName:"calendar").frame(width:22,height:22)}.help("在日历中定位")
            }
        }.buttonStyle(.plain)
    }
}
struct TaskProjectStrip:View {
    @ObservedObject var store:Store
    let row:Todo
    let project:LongGoal
    var body:some View {
        HStack(spacing:9){
            Button{store.showProject(project.id)}label:{
                Label(project.name,systemImage:project.projectSymbol).lineLimit(1)
                    .foregroundStyle(project.projectColor)
            }.help("打开所属项目 · "+project.name)
            Spacer()
            if row.isPending {ProjectRunButton(store:store,row:row)}
            if store.module != .tasks {
                Button{store.showListTask(row.id)}label:{Image(systemName:"checklist")}.help("在清单中定位")
            }
            if store.module != .calendar,row.calendarLink != nil {
                Button{store.showSchedule(row)}label:{Image(systemName:"calendar")}.help("在日历中定位")
            }
        }.buttonStyle(.plain).padding(.horizontal,10).padding(.vertical,5)
            .background(project.projectColor.opacity(0.09),in:RoundedRectangle(cornerRadius:8)).padding(.horizontal,12)
    }
}

struct ProjectSignal {
    let rank:Int
    let label:String
    var color:Color {rank>=4 ? .red:rank>=2 ? .orange:.secondary}
    static func prediction(_ completed:[Date],remaining:Int,today:Date)->Date? {
        let start=Civil.plus(today,-27)
        let recent=completed.filter{$0>=start}
        guard remaining>0,recent.count>=3,Set(recent.map{Civil.cal.startOfDay(for:$0)}).count>=2 else{return nil}
        return Civil.plus(today,Int(ceil(28.0*Double(remaining)/Double(recent.count))))
    }
    static func evaluate(_ g:LongGoal,_ tasks:[Todo],today:Date)->ProjectSignal {
        let open=tasks.filter{$0.isPending}
        guard !g.archived,g.stateName != "已完成",g.stateName != "已暂停",!open.isEmpty else{return Self(rank:0,label:"")}
        let due=g.deadline.map{Civil.cal.startOfDay(for:$0)}
        if let due,due<today {return Self(rank:5,label:"项目延期 \(GanttGrid.days(due,today)) 天")}
        let tomorrow=Civil.plus(today,1)
        let closed=tasks.compactMap{$0.completed}.filter{$0<tomorrow}
        if let due,let predicted=prediction(closed,remaining:open.count,today:today),predicted>due {
            return Self(rank:4,label:"预计晚 \(GanttGrid.days(due,predicted)) 天")
        }
        let late=open.filter{($0.finalDay ?? .distantFuture)<today}.count
        if late>0 {return Self(rank:3,label:"逾期 \(late) 项")}
        if let plan=g.ganttPlan {
            let ids=Set(tasks.map(\.id))
            let gap=plan.filter{ids.contains($0.id) && $0.end<=today}.count-closed.count
            if gap>0 {return Self(rank:2,label:"落后原计划 \(gap) 项")}
        }
        if let due,due<Civil.plus(today,7) {return Self(rank:1,label:due==today ? "今日截止":"剩 \(GanttGrid.days(today,due)) 天")}
        return Self(rank:0,label:"")
    }
}

struct DashboardProjects:View {
    @ObservedObject var store:Store
    let now:Date
    @State private var expanded=false
    var body:some View {
        let rows=store.data.projectIndex(now:now).filter{!$0.goal.archived}
        let risk=rows.filter{$0.signal.rank>=2}.sorted{$0.signal.rank>$1.signal.rank}
        let ids=Set(risk.map(\.id))
        let normals=rows.filter{!ids.contains($0.id)}
        let ranked=risk+normals
        let ordered=ranked.filter{$0.goal.featured==true}+ranked.filter{$0.goal.featured != true}
        let shown=expanded ? ordered:Array(ordered.prefix(3))
        return VStack(alignment:.leading,spacing:10){
            if !risk.isEmpty {
                Label("\(risk.count) 个项目需关注",systemImage:"exclamationmark.circle").font(.callout.bold()).foregroundStyle(.orange)
            }
            ForEach(shown){row in
                Button{store.showProject(row.id)}label:{
                    HStack(spacing:12){
                        ProjectMark(goal:row.goal)
                        VStack(alignment:.leading,spacing:6){
                            HStack{
                                if row.goal.featured==true {Image(systemName:"pin.fill").foregroundStyle(.orange)}
                                Text(row.goal.name).font(.headline).lineLimit(1)
                                Spacer()
                                Text("\(row.done)/\(row.total)").font(.caption.monospacedDigit())
                            }
                            ProgressView(value:row.ratio).tint(row.goal.projectColor)
                            HStack{
                                Text(row.signal.label.isEmpty ? row.status:row.signal.label)
                                    .foregroundStyle(row.signal.color).fixedSize()
                                if let next=row.next {Text(next).lineLimit(1).foregroundStyle(.secondary)}
                            }.font(.caption)
                        }
                    }.padding(9).background(row.goal.projectColor.opacity(0.06),in:RoundedRectangle(cornerRadius:10))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).help("打开项目 · "+row.goal.name)
            }
            if rows.count>3 {Button(expanded ? "收起项目":"查看全部 \(rows.count) 个项目"){expanded.toggle()}.buttonStyle(.link)}
        }
    }
}
