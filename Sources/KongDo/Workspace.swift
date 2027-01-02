import SwiftUI

enum Module:String,CaseIterable,Identifiable {
    case overview="首页",tasks="清单",calendar="日历",focus="专注",habits="习惯",goals="项目",academic="教学与成果",transfer="数据",journal="日志",notes="笔记",anniversary="倒数纪念日"
    static func landing(_ raw:String)->Module {
        if ["目标","项目管理"].contains(raw){return .goals}
        if raw=="学术" {return .academic}
        if raw=="倒计时" {return .anniversary}
        return Module(rawValue:raw) ?? .overview
    }
    var id:String {rawValue}
    // Keep navigation shortcuts independent of the sidebar order.
    var shortcut:Character {
        switch self {
        case .overview:return "0"
        case .tasks:return "1"
        case .calendar:return "2"
        case .focus:return "5"
        case .habits:return "6"
        case .goals:return "7"
        case .academic:return "8"
        case .transfer:return "9"
        case .journal:return "j"
        case .notes:return "3"
        case .anniversary:return "4"
        }
    }
    var symbol:String {
        switch self {
        case .overview:return "house"
        case .tasks:return "checklist"
        case .calendar:return "calendar"
        case .focus:return "timer"
        case .habits:return "leaf"
        case .goals:return "folder.badge.gearshape"
        case .journal:return "book.pages"
        case .notes:return "note.text"
        case .anniversary:return "calendar.badge.clock"
        case .transfer:return "arrow.left.arrow.right"
        case .academic:return "graduationcap"
        }
    }
}
struct Workspace:View {
    @ObservedObject var store:Store
    @AppStorage("appearance") var appearance=0
    @AppStorage("compactRail") var compact=false
    @AppStorage("palette") var palette=Palette.jade
    @AppStorage("reduceMotion") var reduce=false
    @State var globalSearch=false
    @State private var commandOpen=false
    @State private var pendingCommand:DeskRoute?
    @State var taskJump=0
    var body:some View {
        GeometryReader{geometry in
            let layout=DeskWidth(geometry.size.width,compact:compact,immersive:store.immersive || store.projectRoom || store.noteRoom)
            HStack(spacing:0){
            if !store.immersive && !store.projectRoom && !store.noteRoom {
                NavigationRail(current:store.module,preference:$compact,automatic:layout.automatic,palette:palette,reduce:reduce,
                               navigate:{store.module=$0},commands:{commandOpen=true})
                Divider()
            }
            content.frame(maxWidth:.infinity,maxHeight:.infinity).background(StudyPaper())
            }.environment(\.narrowDesk,layout.narrow)
        }.frame(minWidth:1024,minHeight:680)
        .overlay(alignment:.bottom){
            if let note=store.toast {
                Label(note,systemImage:"checkmark.circle.fill").font(.callout.weight(.medium))
                    .padding(.horizontal,18).padding(.vertical,10).background(.regularMaterial,in:Capsule())
                    .shadow(color:.black.opacity(0.12),radius:6,y:3).padding(.bottom,22).allowsHitTesting(false)
            }
        }
        .font(.system(size:14))
        .controlSize(.regular)
        .buttonBorderShape(.roundedRectangle(radius:8))
        .environment(\.deskTheme,palette)
        .accentColor(palette.tint)
        .tint(palette.tint)
        .preferredColorScheme(store.immersive ? .dark:appearance==0 ? nil:appearance==1 ? .light:.dark)
        .navigationTitle("KongDo · "+store.module.rawValue)
        .toolbar {
            if !store.immersive && !store.projectRoom && !store.noteRoom {
                ToolbarItemGroup {
                    Menu("编辑历史",systemImage:"clock.arrow.circlepath"){
                        Button("撤销数据操作"){store.stepHistory(false)}.disabled(store.history.back.isEmpty)
                        Button("重做数据操作"){store.stepHistory(true)}.disabled(store.history.forward.isEmpty)
                    }.disabled(store.history.back.isEmpty && store.history.forward.isEmpty)
                    Button("随手记 · ⌥⌘K",systemImage:"square.and.pencil"){QuickPanel.shared.show()}
                    if store.module != .notes {Button("新增任务",systemImage:"plus"){store.taskAction="new";store.module = .tasks}.keyboardShortcut("n")}
                    if store.module != .notes {Button("搜索",systemImage:"magnifyingglass"){store.taskAction="search";store.module = .tasks}.keyboardShortcut("f")}
                    Button("全局搜索",systemImage:"text.magnifyingglass"){globalSearch=true}.keyboardShortcut("f",modifiers:[.command,.shift])
                }
            }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.didWakeNotification)){_ in store.refreshNotifications()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in store.refreshNotifications()}
        .onReceive(NotificationCenter.default.publisher(for:.NSSystemTimeZoneDidChange)){_ in store.refreshNotifications()}
        .sheet(isPresented:$commandOpen,onDismiss:{
            if let route=pendingCommand {pendingCommand=nil;performDeskRoute(route)}
        }){CommandDesk(store:store){pendingCommand=$0}}
        .sheet(isPresented:$globalSearch){GlobalSearch(store:store)}
        .sheet(item:$store.incoming){batch in ImportPreview(store:store,batch:batch)}
        .onOpenURL{url in
            if store.incoming==nil,let row=Exchange.deepLink(url){store.incoming=Batch(rows:[row])}
        }
        .onChange(of:store.module){if store.module != .focus {store.immersive=false}
            if store.module != .notes {store.noteRoom=false}
            if store.module != .goals {store.projectRoom=false;store.projectTool = .desk}}
        .alert("KongDo",isPresented:Binding(get:{store.message != nil},set:{if !$0{store.message=nil}})){
            Button("好"){}
        } message:{Text(store.message ?? "")}
        .disabled(store.database==nil)
    }
    @ViewBuilder var content:some View {
        switch store.module {
        case .overview:Dashboard(store:store)
        case .tasks:Home(store:store,filter:$store.listFilter,search:$store.listSearch,draft:$store.listDraft,selection:$store.listSelection).id(taskJump)
        case .calendar:Planner(store:store)
        case .focus:FocusRoom(store:store,immersive:$store.immersive)
        case .habits:Habits(store:store)
        case .goals:GoalCenter(store:store)
        case .journal:JournalDesk(store:store)
        case .notes:MarkdownDesk(store:store)
        case .anniversary:AnniversaryDesk(store:store)
        case .transfer:DataCenter(store:store)
        case .academic:Academic(store:store)
        }
    }
}
struct TodayPlan {
    let due:[Todo]
    let overdue:[Todo]
    let timeline:[Todo]
    let clashes:Set<UUID>
    let upcomingCourse:Todo?
    func taskRows(showDone:Bool,schedule:Bool)->[Todo] {
        let courses=Set(timeline.filter{$0.termID != nil}.map(\.id))
        return due.filter{(showDone || $0.completed==nil) && (!schedule || !courses.contains($0.id))}
    }
    let complete:Int
    let focus:Int
    let habits:[HabitStats]
    var ratio:Double {Double(complete)/Double(max(1,due.count))}
    init(_ data:Archive,now:Date) {
        let c=Civil.cal
        let day=c.startOfDay(for:now)
        var dueRows=[Todo](),lateRows=[Todo](),agenda=[Todo]()
        var next:Todo?
        let tomorrow=Civil.plus(day,1),key=Habit.key(day)
        for t in data.items where !t.trashed && t.skipped==nil {
            if let end=t.due {
                if end>=day && end<tomorrow {dueRows.append(t)}
                if end<day && t.completed==nil {lateRows.append(t)}
                if t.timed,end>day,let start=t.blockStart {
                    if start<tomorrow && (t.completed==nil || t.termID != nil) {agenda.append(t)}
                    if start>=tomorrow,t.termID != nil,t.completed==nil,start<(next?.blockStart ?? .distantFuture){next=t}
                }
            }
            if t.completed==nil {
                for block in t.work where !block.done && block.start<tomorrow && block.end>day {agenda.append(block.display(t))}
            }
        }
        upcomingCourse=next
        due=dueRows.sorted{a,b in
            if (a.completed==nil) != (b.completed==nil) {return a.completed==nil}
            if (a.todayPin==key) != (b.todayPin==key) {return a.todayPin==key}
            if a.priority != b.priority {return a.priority<b.priority}
            return (a.due ?? now)<(b.due ?? now)
        }
        complete=due.filter{$0.completed != nil}.count
        overdue=lateRows.sorted{($0.due ?? now)<($1.due ?? now)}
        timeline=agenda.sorted{$0.blockStart!<$1.blockStart!}
        clashes=TodayAgendaSnapshot.conflicts(timeline,now:now)
        let book=data.focus ?? FocusBook()
        focus=Int(book.secondsOnDay(day))
        let byHabit=Dictionary(grouping:book.history.filter{$0.habitID != nil},by:{ $0.habitID })
        habits=(data.habits ?? []).filter{!$0.archived && $0.scheduled(day) && $0.skips?[key]==nil}.map{HabitStats($0,byHabit[$0.id] ?? [],now:now)}
    }
}
func checkDashboard(){
    let now=Date()
    let day=Civil.cal.startOfDay(for:now)
    var scheduled=Todo(title:"备课",due:day)
    scheduled.schedule(day.addingTimeInterval(3600),minutes:45)
    let done=Todo(title:"阅读",due:day,completed:now)
    let old=Todo(title:"昨天",due:Civil.plus(day,-1))
    let deleted=Todo(title:"删除",due:now,trashed:true)
    let plan=TodayPlan(Archive(items:[old,scheduled,done,deleted],habits:[Habit(name:"读书",start:day)]),now:now)
    precondition(plan.due.count==2 && plan.ratio==0.5 && plan.overdue==[old] && plan.timeline==[scheduled] && plan.habits.count==1)
    precondition(TodayPlan(Archive(),now:now).ratio==0 && Module.allCases.count==11)
    var course=Todo(title:"经学史",termID:UUID())
    course.schedule(day.addingTimeInterval(3800),minutes:40)
    var tomorrow=Todo(title:"课程",termID:course.termID)
    tomorrow.schedule(Civil.plus(day,1),minutes:45)
    let combined=TodayPlan(Archive(items:[scheduled,course,tomorrow]),now:day)
    precondition(combined.taskRows(showDone:false,schedule:true)==[scheduled])
    precondition(combined.taskRows(showDone:false,schedule:false).count==2)
    precondition(combined.clashes==[scheduled.id,course.id] && combined.upcomingCourse==tomorrow)
    let rows=SearchEntry.catalog(Archive(items:[Todo(title:"资料",notes:"经学史"),course]))
    precondition(SearchEntry.matches("经学史",rows:rows).map(\.title)==["经学史","资料"])
    precondition(SearchEntry.matches("经学史 课程",rows:rows).map(\.id)==[course.id])
    print("Dashboard checks passed: due, progress, overdue, timeline, habits and empty state")
}

func navigationChecks() throws {
    precondition(String(Module.allCases.map(\.shortcut))=="01256789j34")
    for retired in ["四象限","看板"] {
        precondition((Module(rawValue:retired) ?? .overview) == .overview)
    }
    let day=Civil.cal.startOfDay(for:Date())
    let group=Grouping(name:"教学")
    let oldStage=Stage(title:"复核")
    var task=Todo(title:"课程",list:group.id,due:day,priority:2,cycle:.weekly)
    task.stage=oldStage.id.uuidString
    task.manualQuadrant=2
    let prior=Archive(groups:[group],items:[task],stages:[oldStage])
    var a=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(prior)).validated()
    precondition(a==prior && a.items[0].matches("today","",now:day))
    a.setCompleted([task.id],true,now:day)
    a.setCompleted([task.id],true,now:day)
    precondition(a.items.count==2 && a.items[0].completed != nil && a.items[1].list==group.id && a.items[1].priority==2)
    a.setCompleted([task.id],false,now:day)
    precondition(a.items[0].completed==nil && a.items[0].due==day)
    print("Navigation checks passed: shortcuts, retired landing pages, legacy archive, list membership, priority, dates and recurrence")
}
