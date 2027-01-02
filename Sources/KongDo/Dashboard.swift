import SwiftUI

struct Dashboard:View {
    @Environment(\.narrowDesk) private var narrow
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
                            Text(d.distance(now)).foregroundStyle(palette.tint).bold()
                        }.padding(12).contentShape(Rectangle())
                    }.buttonStyle(.plain).studySurface()
                }
                VStack(spacing:0){
                    banner(plan)
                    HStack(spacing:0){
                        summary("待办",String(plan.due.count-plan.complete),"checklist",palette.tint){list("today")}
                        Divider().frame(height:26)
                        summary("已逾期",String(plan.overdue.count),"clock.badge.exclamationmark",.orange){list("late")}
                        Divider().frame(height:26)
                        summary("专注",clockText(plan.focus),"timer",.indigo){store.module = .focus}
                        Divider().frame(height:26)
                        summary("习惯达标","\(plan.habits.filter{$0.done($0.today)}.count) / \(plan.habits.count)","leaf",.green){store.module = .habits}
                    }
                }.studySurface().clipShape(RoundedRectangle(cornerRadius:16,style:.continuous))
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
                Image(systemName:symbol).font(.system(size:17,weight:.medium)).foregroundStyle(tone)
                    .frame(width:36,height:36).background(tone.opacity(0.10),in:Circle())
                VStack(alignment:.leading,spacing:3){
                    Text(label).font(.caption).foregroundStyle(.secondary)
                    Text(value).font(.system(size:21,weight:.medium,design:.serif)).monospacedDigit().lineLimit(1)
                }
                Spacer(minLength:0)
                Image(systemName:"chevron.right").font(.caption2).foregroundStyle(.tertiary)
            }.padding(.vertical,13).padding(.horizontal,18).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func reset(){recent=true;order="";yearVisible=true;hoursVisible=true;showAcademic=true;today=true;schedule=true;focus=true;habits=true;overdue=true;showDone=false}
    private func banner(_ plan:TodayPlan)->some View {
        DeskMasthead(date:now,season:store.data.school.vacation(now)?.season.rawValue ?? Civil.label(now),completed:plan.complete,total:plan.due.count,tint:palette.tint,highlight:plan.deskHighlight(now))
        .overlay(alignment:.trailing){
            VStack(alignment:.trailing,spacing:22){
                HStack(spacing:16){
                    Button{store.module = .notes}label:{Image(systemName:"note.text")}.help("笔记")
                    Button{store.module = .journal}label:{Image(systemName:"book.pages")}.help("今日日志")
                    Button{arranging=true}label:{Image(systemName:"slider.horizontal.3")}.keyboardShortcut("l",modifiers:[.command,.option]).help("自定义首页 · ⌥⌘L")
                }.font(.title3).buttonStyle(.plain).padding(10).background(Color.black.opacity(0.22),in:Capsule())
                Button{quick=true}label:{
                    Label("快速添加任务",systemImage:"plus").font(.body.weight(.medium)).foregroundStyle(Color(red:0.06,green:0.18,blue:0.18)).padding(.horizontal,14).padding(.vertical,9).background(Color(red:1,green:0.94,blue:0.81),in:Capsule())
                }.buttonStyle(.plain).keyboardShortcut("n",modifiers:[.command,.shift])
                .popover(isPresented:$quick,arrowEdge:.bottom){
                    DeskEntry(store:store,text:$entryText,selected:$entryProject,phase:$entryPhase).foregroundStyle(.primary)
                }
            }.foregroundStyle(.white).padding(.trailing,24)
        }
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
            if t.isPinned(now){Image(systemName:"pin.fill").foregroundStyle(.orange).help("今日置顶")}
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
                        Image(systemName:n.favorite==true ? "star.fill":"doc.text").foregroundStyle(palette.tint)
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
                        if t.termID != nil {Text(LessonAgenda.countdown(t,now)).font(.caption).foregroundStyle(palette.tint)}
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

struct DeskMasthead:View {
    let date:Date
    let season:String
    let completed:Int
    let total:Int
    let tint:Color
    var highlight:String?=nil
    var body:some View {
        HStack(spacing:24){
            VStack(spacing:2){
                Text(date.formatted(.dateTime.year().month(.twoDigits))).font(.system(size:12,design:.serif)).tracking(1)
                Text(date.formatted(.dateTime.day(.twoDigits))).font(.system(size:54,design:.serif)).monospacedDigit()
                Text(date.formatted(.dateTime.weekday(.wide))).font(.folio(14))
            }.frame(width:94,height:122)
                .foregroundStyle(Color(red:0.11,green:0.20,blue:0.21))
                .background(Color(red:0.99,green:0.95,blue:0.85),in:RoundedRectangle(cornerRadius:5))
                .overlay(RoundedRectangle(cornerRadius:3).inset(by:5).stroke(Color.brown.opacity(0.40),lineWidth:0.7))
            VStack(alignment:.leading,spacing:11){
                HStack(spacing:12){
                    Text("今日案头").font(.folio(28)).tracking(3)
                    Text(season).font(.folio(13)).padding(.horizontal,8).padding(.vertical,5)
                        .background(Color(red:0.62,green:0.19,blue:0.13),in:RoundedRectangle(cornerRadius:4))
                }
                let line=highlight ?? (total==0 ? "今日暂无到期任务":"今日到期任务已全部完成")
                Text(line).font(.system(size:16,weight:.medium)).lineLimit(1).help(line)
                HStack(spacing:12){
                    Text("已完成 \(completed) / \(total)").font(.callout).monospacedDigit()
                    ProgressView(value:Double(completed),total:Double(max(total,1)))
                        .progressViewStyle(.linear).tint(Color(red:1,green:0.82,blue:0.57)).frame(width:122)
                }.foregroundStyle(.white.opacity(0.88))
            }.frame(maxWidth:420,alignment:.leading)
            Spacer(minLength:170)
        }.padding(.horizontal,26).frame(maxWidth:.infinity).frame(height:168).foregroundStyle(.white)
        .background(DeskLandscape(tint:tint))
    }
}

// The cover uses native vector paths so opening the desk requires no Canvas.
private struct DeskLandscape:View {
    let tint:Color
    var body:some View {
        GeometryReader{g in
            let w=g.size.width,h=g.size.height
            ZStack(alignment:.topLeading){
                LinearGradient(colors:[tint,Color(red:0.83,green:0.77,blue:0.6),tint],startPoint:.leading,endPoint:.trailing)
                Circle().fill(Color(red:1,green:0.90,blue:0.71)).frame(width:52,height:52).offset(x:w*0.71,y:26)
                ForEach(0..<4,id:\.self){i in
                    DeskRidge(layer:i).fill(Color(red:0.04,green:0.16,blue:0.18).opacity(0.24+Double(i)*0.14))
                        .frame(width:w,height:h)
                }
                LinearGradient(stops:[.init(color:Color(red:0.04,green:0.13,blue:0.16),location:0),
                    .init(color:Color(red:0.06,green:0.18,blue:0.19).opacity(0.94),location:0.43),
                    .init(color:.clear,location:0.70),.init(color:.black.opacity(0.44),location:1)],startPoint:.leading,endPoint:.trailing)
            }
        }.clipped().accessibilityHidden(true)
    }
}
private struct DeskRidge:Shape {
    let layer:Int
    func path(in rect:CGRect)->Path {
        var shape=Path()
        shape.move(to:CGPoint(x:0,y:rect.height))
        let n=Double(layer)
        for i in 0...180 {
            let t=Double(i)/180
            let crest=sin(19*t+n*2)*0.09+sin(41*t+n)*0.04+cos(113*t+n)*0.012
            let y=0.46+n*0.135+crest
            shape.addLine(to:CGPoint(x:rect.width*CGFloat(t),y:rect.height*CGFloat(y)))
        }
        shape.addLine(to:CGPoint(x:rect.width,y:rect.height))
        shape.closeSubpath()
        return shape
    }
}
