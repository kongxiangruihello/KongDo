import SwiftUI

struct Dashboard:View {
    @ObservedObject var store:Store
    @AppStorage("palette") private var palette=Palette.jade
    @State var now=Date()
    @State private var course:Todo?
    @State private var editing:Todo?
    @AppStorage("showSchedule") private var schedule=true
    @AppStorage("showFocus") private var focus=true
    @AppStorage("showHabits") private var habits=true
    @AppStorage("showOverdue") private var overdue=true
    @AppStorage("showToday") private var today=true
    @AppStorage("showDone") private var showDone=false
    @AppStorage("showAcademic") var showAcademic=true
    @AppStorage("deskOrder") private var order=""
    @AppStorage("deskYear") private var yearVisible=true
    @AppStorage("deskHours") private var hoursVisible=true
    @State private var arranging=false
    @State private var quick=false
    @State private var entryText=""
    @State private var entryProject:UUID?
    @State private var entryPhase:UUID?
    @State private var dayManager=false
    private func visibility(_ block:DeskBlock)->Binding<Bool>{
        switch block {
        case .today:return $today
        case .focus:return $focus
        case .writing:return $showAcademic
        case .year:return $yearVisible
        case .hours:return $hoursVisible
        case .habits:return $habits
        case .schedule:return $schedule
        case .late:return $overdue
        }
    }
    private func card(_ block:DeskBlock,_ plan:TodayPlan)->some View {
        MovableCard(block:block,order:$order){blockContent(block,plan)}
    }
    @ViewBuilder private func blockContent(_ block:DeskBlock,_ plan:TodayPlan)->some View {
        switch block {
        case .today:tasksPanel(plan)
        case .focus:focusPanel(plan)
        case .writing:academicPanel
        case .schedule:timePanel(plan)
        case .year:CompletionMap(items:store.data.items,now:now,open:{editing=$0})
        case .hours:TimeBalance(archive:store.data,now:now)
        case .habits:habitPanel(plan)
        case .late:latePanel(plan)
        }
    }
    var body:some View {
        let plan=TodayPlan(store.data,now:now)
        let blocks=DeskBlock.order(order).filter{visibility($0).wrappedValue}
        return ScrollView {
            VStack(spacing:18){
                if let d=store.data.pinned {DayRibbon(entry:d,compact:false){dayManager=true}}
                banner(plan)
                if schedule {LessonRibbon(agenda:LessonAgenda(store.data,now),now:now){course=$0}}
                HStack(spacing:0){
                    summary("待办",String(plan.due.count-plan.complete),"checklist",palette.tint){list("today")}
                    Divider().frame(height:26)
                    summary("已逾期",String(plan.overdue.count),"clock.badge.exclamationmark",.orange){list("late")}
                    Divider().frame(height:26)
                    summary("专注",clockText(plan.focus),"timer",.indigo){store.module = .focus}
                    Divider().frame(height:26)
                    summary("习惯达标","\(plan.habits.filter{$0.done($0.today)}.count) / \(plan.habits.count)","leaf",.green){store.module = .habits}
                }.background(Color(nsColor:.controlBackgroundColor).opacity(0.86),in:RoundedRectangle(cornerRadius:14))
                if today,let next=plan.due.first(where:{$0.completed==nil}){
                    HStack(spacing:16){
                        Label(next.isPinned(now) ? "今日置顶":"下一项",systemImage:next.isPinned(now) ? "pin.fill":"arrow.right.circle")
                            .font(.folio(18)).foregroundStyle(palette.tint)
                        Divider().frame(height:24)
                        taskRow(next)
                    }.padding(16).background(palette.tint.opacity(0.09),in:RoundedRectangle(cornerRadius:14))
                }
                if blocks.isEmpty {Button("恢复首页内容"){reset()}}
                else if blocks.count==1 {card(blocks[0],plan)}
                else {
                    HStack(alignment:.top,spacing:18){
                        ForEach(0..<2,id:\.self){side in
                            VStack(spacing:16){
                                ForEach(blocks.indices.filter{$0%2==side}.map{blocks[$0]}){block in card(block,plan)}
                            }.frame(minWidth:0,maxWidth:.infinity)
                        }
                    }
                }
            }.padding(24).frame(maxWidth:1320).frame(maxWidth:.infinity)
        }.background(StudyPaper())
        .onReceive(Timer.publish(every:30,on:.main,in:.common).autoconnect()){now=$0}
        .sheet(isPresented:$dayManager){DayManager(store:store){dayManager=false}.frame(width:380,height:480)}
        .sheet(isPresented:$arranging){DeskLayoutEditor(order:$order,visible:visibility,done:$showDone,reset:reset)}
        .sheet(item:$course){row in CourseFile(store:store,initial:row)}
        .sheet(item:$editing){item in TaskSheet(store:store,original:item)}
    }
    private func summary(_ label:String,_ value:String,_ symbol:String,_ tone:Color,_ action:@escaping ()->Void)->some View {
        Button(action:action){
            HStack(spacing:10){
                Image(systemName:symbol).font(.title3).foregroundStyle(tone)
                Text(label).foregroundStyle(.secondary)
                Spacer()
                Text(value).font(.system(size:19,weight:.semibold,design:.serif)).monospacedDigit()
            }.padding(15).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func reset(){order="";yearVisible=true;hoursVisible=true;showAcademic=true;today=true;schedule=true;focus=true;habits=true;overdue=true;showDone=false}
    private func banner(_ plan:TodayPlan)->some View {
        HStack(spacing:24){
            ZStack{
                Circle().stroke(.white.opacity(0.17),lineWidth:9)
                Circle().trim(from:0,to:CGFloat(plan.ratio)).stroke(Color(red:1,green:0.73,blue:0.49),style:StrokeStyle(lineWidth:9,lineCap:.round)).rotationEffect(.degrees(-90))
                Text("\(Int(plan.ratio*100))%").font(.system(size:24,weight:.medium,design:.serif))
            }.frame(width:95,height:95)
            VStack(alignment:.leading,spacing:10){
                HStack(spacing:10){
                    Text(now.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits))).monospacedDigit()
                    Rectangle().fill(.white.opacity(0.45)).frame(width:1,height:12)
                    Text(now.formatted(.dateTime.weekday(.wide)))
                    Text(store.data.school.vacation(now)?.season.rawValue ?? Civil.label(now))
                }.font(.callout).opacity(0.94)
                HStack(spacing:13){
                    Text("今日案头").font(.folio(34)).tracking(3)
                    Text("日课").font(.folio(13)).tracking(1).padding(4).background(Color(red:0.7,green:0.22,blue:0.13),in:RoundedRectangle(cornerRadius:3)).overlay(RoundedRectangle(cornerRadius:3).stroke(.white.opacity(0.55)))
                }
                Text(plan.due.isEmpty ? "今天还没有到期任务":"今日到期 \(plan.due.count) 项，已完成 \(plan.complete) 项").font(.body)
            }
            Spacer()
            VStack(alignment:.trailing,spacing:22){
                HStack(spacing:18){
                    Button{dayManager=true}label:{Label("倒数纪念日",systemImage:"calendar.badge.clock")}
                    Button{store.module = .journal}label:{Label("今日日志",systemImage:"book.pages")}
                    Button{arranging=true}label:{Label("自定义首页",systemImage:"slider.horizontal.3")}
                }.buttonStyle(.plain)
                Button{quick=true}label:{
                    Label("快速添加任务",systemImage:"plus").padding(.horizontal,14).padding(.vertical,9).background(.white.opacity(0.15),in:Capsule())
                }.buttonStyle(.plain).keyboardShortcut("n",modifiers:[.command,.shift])
                .popover(isPresented:$quick,arrowEdge:.bottom){
                    DeskEntry(store:store,text:$entryText,selected:$entryProject,phase:$entryPhase).foregroundStyle(.primary)
                }
            }
        }.padding(.horizontal,30).padding(.vertical,29).foregroundStyle(.white)
        .background(MountainScroll(tint:palette.tint)).clipShape(RoundedRectangle(cornerRadius:12))
    }
    private func panel<Content:View>(_ name:String,_ icon:String,_ color:Color,_ action:@escaping ()->Void,@ViewBuilder rows:()->Content)->some View {
        VStack(alignment:.leading,spacing:14){
            Button(action:action){
                HStack{
                    Image(systemName:icon).foregroundStyle(color).frame(width:30,height:30).background(color.opacity(0.1),in:RoundedRectangle(cornerRadius:9))
                    Text(name).font(.folio(19))
                    Spacer()
                    Image(systemName:"chevron.right").foregroundStyle(.secondary).font(.caption)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Divider()
            rows()
        }.deskCard()
    }
    private func list(_ filter:String){
        store.listFilter=filter;store.listSearch="";store.listSelection=nil;store.module = .tasks
    }
    private func taskRow(_ t:Todo)->some View {
        HStack(spacing:10){
            Button{store.data.setCompleted([t.id],t.completed==nil)}label:{
                Image(systemName:t.completed==nil ? "circle":"checkmark.circle.fill").font(.title3).foregroundStyle([Color.red,.orange,.blue,.teal][t.priority-1])
            }.buttonStyle(.plain).help("切换完成状态")
            Button{editing=t}label:{
                Text(t.title).lineLimit(2).strikethrough(t.completed != nil).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if t.completed==nil {ProjectRunButton(store:store,row:t)}
            if let due=t.due {
                if due<Civil.cal.startOfDay(for:now) {Text(due.formatted(.dateTime.month().day())).font(.caption).foregroundStyle(.orange)}
                else if t.timed {Text(due.formatted(date:.omitted,time:.shortened)).monospacedDigit().foregroundStyle(.secondary)}
            }
        }
    }
    private func tasksPanel(_ plan:TodayPlan)->some View {
        let tasks=plan.due.filter{showDone || $0.completed==nil}
        return panel("今日任务","checklist",.teal,{list("today")}){
            if tasks.isEmpty {Text(plan.due.isEmpty ? "点击「快速添加任务」或按 ⇧⌘N。":"今天到期的任务已全部完成。").foregroundStyle(.secondary)}
            ForEach(Array(tasks.prefix(6))){t in taskRow(t)}
            if tasks.count>6 {Button("查看其余 \(tasks.count-6) 项"){list("today")}.buttonStyle(.borderless)}
        }
    }
    private func latePanel(_ plan:TodayPlan)->some View {
        panel("已逾期 · \(plan.overdue.count)","clock.badge.exclamationmark",.orange,{list("late")}){
            if plan.overdue.isEmpty {Text("没有逾期任务").foregroundStyle(.secondary)}
            ForEach(Array(plan.overdue.prefix(4))){t in taskRow(t)}
        }
    }
    private func timePanel(_ plan:TodayPlan)->some View {
        panel("今日时间轴","calendar",.indigo,{store.module = .calendar}){
            if plan.timeline.isEmpty {Text("在日历中安排有具体时间的任务。").foregroundStyle(.secondary)}
            ForEach(plan.timeline){t in
                Button{store.calendarTarget=t.id;store.module = .calendar}label:{
                    HStack(spacing:14){
                        VStack(alignment:.trailing,spacing:4){
                            Text((t.blockStart ?? now).formatted(date:.omitted,time:.shortened))
                            Text((t.due ?? now).formatted(date:.omitted,time:.shortened)).foregroundStyle(.secondary)
                        }.font(.caption.monospacedDigit()).frame(width:74,alignment:.trailing)
                        Capsule().fill(Color.indigo.opacity(0.65)).frame(width:4,height:36)
                        Text(t.title).lineLimit(2)
                        Spacer()
                        if plan.timeline.contains(where:{t.overlaps($0)}){Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)}
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
    private func focusPanel(_ plan:TodayPlan)->some View {
        panel("今日专注","timer",.teal,{store.module = .focus}){
            Text(clockText(plan.focus)).font(.system(size:32,weight:.medium,design:.serif)).monospacedDigit()
            if let run=store.book.active {
                TimelineView(.periodic(from:.now,by:1)){ctx in
                    Text((run.since==nil ? "暂停 · ":"")+run.title+"  "+run.display(ctx.date)).lineLimit(1).foregroundStyle(.teal)
                }
            } else {Text("已记录时长 · 不含休息").font(.caption).foregroundStyle(.secondary)}
        }
    }
    private func habitPanel(_ plan:TodayPlan)->some View {
        panel("今日习惯","leaf",.green,{store.module = .habits}){
            if plan.habits.isEmpty {Text("今天没有安排习惯。").foregroundStyle(.secondary)}
            ForEach(plan.habits,id:\.habit.id){stat in
                let h=stat.habit
                let amount=stat.total(stat.today)
                HStack{
                    VStack(alignment:.leading,spacing:5){
                        Text(h.name).lineLimit(1)
                        Text("\(h.rhythm.rawValue) · \(amount) / \(h.target) \(h.unit)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if amount>=h.target {Image(systemName:"checkmark.circle.fill").foregroundStyle(.teal)}
                    else if h.byFocus {
                        Button("专注"){if store.book.active==nil {store.focusRequest=h.id};store.module = .focus}
                    } else {
                        Button("＋1"){
                            if let i=store.data.habits?.firstIndex(where:{$0.id==h.id}){
                                store.data.habits?[i].log((h.manual[Habit.key(stat.today)] ?? 0)+1,on:stat.today)
                            }
                        }
                    }
                }
            }
        }
    }
}

extension DeskBlock {
    static func swapping(_ a:Self,_ b:Self,in orderText:String)->String {
        var list=order(orderText)
        if let i=list.firstIndex(of:a),let j=list.firstIndex(of:b){list.swapAt(i,j)}
        return encode(list)
    }
}
private struct MovableCard<Content:View>:View {
    let block:DeskBlock
    @Binding var order:String
    @ViewBuilder let content:()->Content
    @State private var hover=false
    @State private var target=false
    var body:some View {
        content()
            .overlay(alignment:.top){
                Image(systemName:"line.3.horizontal").font(.caption).foregroundStyle(.secondary)
                    .frame(width:46,height:16).contentShape(Rectangle()).opacity(hover ? 1:0.25)
                    .draggable("desk:"+block.rawValue){Label(block.rawValue,systemImage:block.symbol).padding(10)}
                    .help("拖到另一张卡片上交换位置")
            }
            .overlay(RoundedRectangle(cornerRadius:15).stroke(Color.accentColor.opacity(target ? 1:hover ? 0.35:0),lineWidth:target ? 2:1).allowsHitTesting(false))
            .onHover{hover=$0}
            .dropDestination(for:String.self){values,_ in
                guard let raw=values.first,raw.hasPrefix("desk:"),let source=DeskBlock(rawValue:String(raw.dropFirst(5))),source != block else{return false}
                order=DeskBlock.swapping(source,block,in:order)
                return true
            } isTargeted:{target=$0}
    }
}
