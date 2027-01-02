import SwiftUI

struct Dashboard:View {
    @Environment(\.narrowDesk) private var narrow
    @ObservedObject var store:Store
    @AppStorage("palette") private var palette=Palette.jade
    @Environment(\.colorScheme) private var scheme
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
    @AppStorage("showRecentNotes") private var recent=true
    private func visibility(_ block:DeskBlock)->Binding<Bool>{
        switch block {
        case .today:return $today
        case .focus:return $focus
        case .writing:return $showAcademic
        case .year:return $yearVisible
        case .hours:return $hoursVisible
        case .habits:return $habits
        case .schedule:return $schedule
        case .recent:return $recent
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
        case .recent:recentPanel
        case .late:latePanel(plan)
        }
    }
    var body:some View {
        let plan=store.projection.plan(store.data,now:now)
        let blocks=DeskBlock.order(order).filter{visibility($0).wrappedValue}
        return ScrollView {
            VStack(spacing:16){
                if let d=store.data.pinned {DayRibbon(entry:d,compact:false){store.module = .anniversary}}
                else if let d=store.data.nextSpecialDay(now) {
                    Button{store.module = .anniversary}label:{
                        HStack{
                            Label(d.name,systemImage:"calendar.badge.clock").lineLimit(1)
                            Spacer()
                            Text(d.distance(now)).foregroundStyle(palette.accent(scheme)).bold()
                        }.padding(12).contentShape(Rectangle())
                    }.buttonStyle(.plain).studySurface()
                }
                VStack(spacing:0){
                    banner(plan)
                    HStack(spacing:0){
                        summary("待办",String(plan.due.count-plan.complete),"checklist",palette.accent(scheme)){list("today")}
                        Divider().frame(height:26)
                        summary("已逾期",String(plan.overdue.count),"clock.badge.exclamationmark",.orange){list("late")}
                        Divider().frame(height:26)
                        summary("专注",clockText(plan.focus),"timer",palette.accent(scheme)){store.module = .focus}
                        Divider().frame(height:26)
                        summary("习惯达标","\(plan.habits.filter{$0.done($0.today)}.count) / \(plan.habits.count)","leaf",palette.accent(scheme)){store.module = .habits}
                    }
                }.overlay(alignment:.bottom){Rectangle().fill(palette.accent(scheme).opacity(0.23)).frame(height:1)}
                if blocks.isEmpty {Button("恢复首页内容"){reset()}}
                else if blocks.count==1 || narrow {
                    LazyVStack(spacing:14){ForEach(blocks){block in card(block,plan)}}
                }
                else {
                    HStack(alignment:.top,spacing:18){
                        ForEach(0..<2,id:\.self){side in
                            LazyVStack(spacing:16){
                                ForEach(blocks.indices.filter{$0%2==side}.map{blocks[$0]}){block in card(block,plan)}
                            }.frame(minWidth:0,maxWidth:.infinity)
                        }
                    }
                }
            }.padding(narrow ? 16:24).frame(maxWidth:1320).frame(maxWidth:.infinity)
        }.background(StudyPaper())
        .onReceive(Timer.publish(every:30,on:.main,in:.common).autoconnect()){now=$0}
        .sheet(isPresented:$arranging){DeskLayoutEditor(order:$order,visible:visibility,done:$showDone,reset:reset)}
        .sheet(item:$course){row in CourseFile(store:store,initial:row)}
        .sheet(item:$editing){item in TaskSheet(store:store,original:item)}
    }
    private func summary(_ label:String,_ value:String,_ symbol:String,_ tone:Color,_ action:@escaping ()->Void)->some View {
        Button(action:action){
            HStack(spacing:10){
                if palette == .ink {Image(systemName:symbol).foregroundStyle(tone)}
                Text(label).font(.system(size:14)).lineLimit(1)
                Text(value).font(.system(size:22,weight:.medium,design:.serif)).foregroundStyle(tone).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength:0)
            }.padding(.vertical,13).padding(.horizontal,18).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func reset(){recent=true;order="";yearVisible=true;hoursVisible=true;showAcademic=true;today=true;schedule=true;focus=true;habits=true;overdue=true;showDone=false}
    private func banner(_ plan:TodayPlan)->some View {
        VStack(spacing:0){
            HStack(spacing:16){
                Spacer()
                Button{store.module = .notes}label:{Image(systemName:"note.text")}.help("笔记")
                Button{store.module = .journal}label:{Image(systemName:"book.pages")}.help("今日日志")
                Button{arranging=true}label:{Image(systemName:"slider.horizontal.3")}.keyboardShortcut("l",modifiers:[.command,.option]).help("自定义首页 · ⌥⌘L")
                Button{quick=true}label:{
                    Label("快速添加任务",systemImage:"plus").foregroundStyle(.white)
                }.buttonStyle(.borderedProminent).keyboardShortcut("n",modifiers:[.command,.shift])
                .popover(isPresented:$quick,arrowEdge:.bottom){
                    DeskEntry(store:store,text:$entryText,selected:$entryProject,phase:$entryPhase).foregroundStyle(.primary)
                }
            }.buttonStyle(.plain).foregroundStyle(palette.title(scheme)).padding(.horizontal,14)
            DeskMasthead(date:now,season:store.data.school.vacation(now)?.season.rawValue ?? Civil.label(now),completed:plan.complete,total:plan.due.count,palette:palette,highlight:plan.deskHighlight(now))
        }
    }
    private func panel<Content:View>(_ name:String,_ icon:String,_ color:Color,_ action:@escaping ()->Void,@ViewBuilder rows:()->Content)->some View {
        VStack(alignment:.leading,spacing:14){
            Button(action:action){
                HStack{
                    if icon=="clock.badge.exclamationmark" {Image(systemName:icon).foregroundStyle(color)}
                    Text(name).font(.folio(20)).foregroundStyle(palette.title(scheme))
                    if palette == .ink {
                        Text(DeskCaption.english(icon)).font(.system(size:10,design:.serif)).tracking(1.2).foregroundStyle(palette.accent(scheme))
                    }
                    Spacer()
                    if palette == .amber {
                        Text(DeskCaption.folio(icon)).font(.system(size:15,design:.serif).italic()).foregroundStyle(palette.accent(scheme))
                    }
                    Image(systemName:"chevron.right").foregroundStyle(.secondary).font(.caption)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Divider()
            rows()
        }.padding(.horizontal,14).padding(.vertical,16).frame(maxWidth:.infinity,alignment:.leading)
    }
    private func list(_ filter:String){
        store.listFilter=filter;store.listSearch="";store.listSelection=nil;store.module = .tasks
    }
    private func taskRow(_ t:Todo)->some View {
        HStack(spacing:10){
            Button{store.data.setCompleted([t.id],t.completed==nil)}label:{
                Image(systemName:t.completed==nil ? "circle":"checkmark.circle.fill").font(.title3).foregroundStyle([Color.red,.orange,.blue,.teal][t.priority-1])
            }.buttonStyle(.plain).help("切换完成状态")
            if t.isPinned(now){Image(systemName:"pin.fill").foregroundStyle(.orange).help("今日置顶")}
            Button{editing=t}label:{
                Text(t.title).lineLimit(2).strikethrough(t.completed != nil).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if t.completed==nil {ProjectRunButton(store:store,row:t)}
            if let due=t.due {
                if due<Civil.cal.startOfDay(for:now) {Text(due.formatted(.dateTime.month().day())).font(.caption).foregroundStyle(.orange)}
                else if t.timed {Text(due.formatted(date:.omitted,time:.shortened)).monospacedDigit().foregroundStyle(.secondary)}
            }
        }.contentShape(Rectangle()).contextMenu{TaskSkipActions(store:store,task:t)}
    }
    private func tasksPanel(_ plan:TodayPlan)->some View {
        let tasks=plan.taskRows(showDone:showDone,schedule:schedule)
        return panel("今日任务","checklist",.teal,{list("today")}){
            if tasks.isEmpty {Text(plan.due.isEmpty ? "点击「快速添加任务」或按 ⇧⌘N。":plan.complete==plan.due.count ? "今天到期的任务已全部完成。":"课程安排见今日时间轴。").foregroundStyle(.secondary)}
            ForEach(Array(tasks.prefix(6))){t in taskRow(t)}
            if tasks.count>6 {Button("查看其余 \(tasks.count-6) 项"){list("today")}.buttonStyle(.borderless)}
        }
    }
    private var recentPanel:some View {
        let rows=store.data.activeNotes.sorted{$0.modified>$1.modified}
        return panel("最近笔记","note.text",palette.tint,{store.module = .notes}){
            if rows.isEmpty {Button("打开笔记本"){store.module = .notes}}
            ForEach(Array(rows.prefix(4))){n in
                Button{store.openNotebook(n.id)}label:{
                    HStack(spacing:10){
                        Image(systemName:n.favorite==true ? "star.fill":"doc.text").foregroundStyle(palette.accent(scheme))
                        VStack(alignment:.leading,spacing:3){
                            Text(n.name).lineLimit(1)
                            if !n.path.isEmpty {Text(n.path).font(.caption).foregroundStyle(.secondary).lineLimit(1)}
                        }
                        Spacer()
                        Text(n.modified,style:.relative).font(.caption).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
    private func latePanel(_ plan:TodayPlan)->some View {
        panel("已逾期 · \(plan.overdue.count)","clock.badge.exclamationmark",.orange,{list("late")}){
            if plan.overdue.isEmpty {Text("没有逾期任务").foregroundStyle(.secondary)}
            ForEach(Array(plan.overdue.prefix(4))){t in taskRow(t)}
        }
    }
    private func timePanel(_ plan:TodayPlan)->some View {
        let rows=plan.timeline
        let next=plan.upcomingCourse
        let lessons=rows.filter{$0.termID != nil}.count
        return panel(lessons==0 ? "今日时间轴":"今日时间轴 · 课程 \(lessons) 节","calendar",palette.tint,{store.module = .calendar}){
            if rows.isEmpty {Text("今天没有定时日程").foregroundStyle(.secondary)}
            ForEach(rows){t in
                Button{
                    if t.termID != nil {course=t}
                    else {store.calendarTarget=t.id;store.module = .calendar}
                }label:{
                    HStack(spacing:12){
                        VStack(alignment:.trailing,spacing:3){
                            Text(TodayAgendaSnapshot.clock(t.blockStart ?? now))
                            Text(TodayAgendaSnapshot.clock(t.due ?? now)).foregroundStyle(.secondary)
                        }.font(.caption.monospacedDigit()).frame(width:44)
                        Capsule().fill(t.termID==nil ? palette.tint:t.classColor).frame(width:3,height:34)
                        VStack(alignment:.leading,spacing:3){
                            Text(t.title).lineLimit(2)
                            if t.termID != nil {
                                Text([t.subject,t.classPlace].filter{!$0.isEmpty}.joined(separator:" · ")).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if t.termID != nil {Text(LessonAgenda.countdown(t,now)).font(.caption).foregroundStyle(palette.accent(scheme))}
                        if plan.clashes.contains(t.id){Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange).help("日程冲突")}
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if let next,!rows.contains(where:{$0.id==next.id}) {
                Divider()
                Button{course=next}label:{
                    HStack{Text("下次课").foregroundStyle(.secondary);Text(next.title).lineLimit(1);Spacer();Text(next.blockStart!.formatted(.dateTime.month().day().hour().minute()))}
                }.buttonStyle(.plain)
            }
        }
    }
    private func focusPanel(_ plan:TodayPlan)->some View {
        panel("今日专注","timer",.teal,{store.module = .focus}){
            Text(clockText(plan.focus)).font(.system(size:32,weight:.medium,design:.serif)).monospacedDigit()
            if let run=store.book.active {
                TimelineView(.periodic(from:.now,by:1)){ctx in
                    Text((run.since==nil ? "暂停 · ":"")+run.title+"  "+run.display(ctx.date)).lineLimit(1).foregroundStyle(palette.accent(scheme))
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
                    Button {
                        if store.book.active==nil {store.focusRequest=h.id}
                        store.module = .focus
                    } label:{Image(systemName:"timer")}.help(store.book.active==nil ? "番茄钟 · "+h.focusHint(.tomato):"查看当前计时")
                    if amount>=h.target {Image(systemName:"checkmark.circle.fill").foregroundStyle(palette.accent(scheme))}
                    else if !h.byFocus {
                        Button("＋1"){
                            if let i=store.data.habits?.firstIndex(where:{$0.id==h.id}){
                                store.data.habits?[i].log((h.manual[Habit.key(stat.today)] ?? 0)+1,on:stat.today)
                            }
                        }
                    }
                }.contentShape(Rectangle()).contextMenu{HabitSkipActions(store:store,habit:h,day:stat.today)}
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

private enum DeskCaption {
    static func english(_ icon:String)->String{
        switch icon {
        case "calendar":return "SCHEDULE"
        case "note.text":return "RECENT NOTES"
        case "leaf":return "HABITS"
        case "checklist":return "TASKS"
        case "timer":return "FOCUS"
        default:return "OVERDUE"
        }
    }
    static func folio(_ icon:String)->String{
        switch icon {
        case "checklist":return "I"
        case "calendar":return "II"
        case "note.text":return "III"
        case "timer":return "IV"
        case "leaf":return "V"
        default:return "VI"
        }
    }
}

struct DeskMasthead:View {
    let date:Date
    let season:String
    let completed:Int
    let total:Int
    let palette:Palette
    var highlight:String?=nil
    @Environment(\.colorScheme) private var scheme
    var body:some View {
        HStack(spacing:0){
            if palette == .ink {
                Rectangle().fill(palette.accent(scheme)).frame(width:2,height:110).padding(.trailing,18)
            }
            VStack(alignment:.leading,spacing:10){
                HStack(alignment:.center,spacing:12){
                    Text("今日案头").font(.folio(36)).tracking(palette == .jade ? 5:2)
                    if palette == .jade {
                        Text("案").font(.folio(11)).foregroundStyle(Color.red).padding(4)
                            .overlay(RoundedRectangle(cornerRadius:3).stroke(Color.red.opacity(0.7)))
                    }
                }
                Text(date.formatted(.dateTime.month(.wide).day().weekday(.wide))+"  ·  "+season)
                    .font(.folio(16)).lineLimit(1).minimumScaleFactor(0.8)
                let line=highlight ?? (total==0 ? "今日暂无到期任务":"今日到期任务已全部完成")
                Text(line).font(.body).foregroundStyle(.secondary).lineLimit(1).help(line)
                HStack(spacing:10){
                    Text("已完成 \(completed) / \(total)").monospacedDigit().font(.caption)
                    GeometryReader{g in
                        Capsule().fill(palette.accent(scheme).opacity(0.13)).overlay(alignment:.leading){
                            Capsule().fill(palette.accent(scheme)).frame(width:g.size.width*CGFloat(completed)/CGFloat(max(total,1)))
                        }
                    }.frame(width:94,height:3)
                }
            }.frame(maxWidth:370,alignment:.leading)
            Spacer(minLength:0)
        }.padding(.leading,16).frame(maxWidth:.infinity).frame(height:164)
            .foregroundStyle(palette.title(scheme))
            .background(alignment:.trailing){
                ThemeArt(palette:palette).frame(maxWidth:600,maxHeight:164,alignment:.trailing)
            }.background(palette.paper(scheme)).clipped()
    }
}
