import SwiftUI

enum Module:String,CaseIterable,Identifiable {
    case overview="首页",tasks="清单",calendar="日历",focus="专注",habits="习惯",goals="项目管理",academic="学术",transfer="数据",journal="日志"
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
    @State private var globalSearch=false
    @State private var hover:Module?
    var body:some View {
        HStack(spacing:0){
            if !store.immersive {
                VStack(spacing:2){
                    Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:48,height:48)
                    if !compact {Text("KongDo").font(.system(size:14,weight:.semibold,design:.serif)).tracking(0.6).padding(.bottom,6)}
                    VStack(spacing:0){
                        ForEach(Module.allCases){m in
                            let selected=store.module==m
                            Button{store.module=m}label:{
                                VStack(spacing:5){
                                    Image(systemName:m.symbol).font(.system(size:19,weight:selected ? .semibold:.regular))
                                    if !compact {Text(m.rawValue).font(.system(size:12,weight:selected ? .semibold:.regular))}
                                }.frame(width:compact ? 42:62,height:compact ? 42:48)
                                .foregroundStyle(selected ? Color.white:Color.white.opacity(0.78))
                                .background(selected ? palette.tint:hover==m ? Color.white.opacity(0.12):.clear,in:RoundedRectangle(cornerRadius:9))
                                .frame(maxHeight:.infinity)
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain).help(m.rawValue).accessibilityLabel(m.rawValue)
                            .animation(reduce ? nil:.easeOut(duration:0.16),value:selected)
                            .onHover{inside in hover=inside ? m:nil}
                        }
                    }.frame(maxHeight:.infinity).padding(.vertical,6)
                    Button{compact.toggle()}label:{Image(systemName:compact ? "chevron.right":"chevron.left")}.help("切换精简导航")
                    SettingsLink{Image(systemName:"gearshape").font(.title3)}.help("设置").padding(.vertical,10)
                }.buttonStyle(.plain).foregroundStyle(.white).padding(.vertical,9).frame(width:compact ? 58:82)
                .background(LinearGradient(colors:[Color(red:0.07,green:0.19,blue:0.20),Color(red:0.055,green:0.115,blue:0.15)],startPoint:.top,endPoint:.bottom))
                Divider()
            }
            content.frame(maxWidth:.infinity,maxHeight:.infinity).background(StudyPaper())
        }.frame(minWidth:compact ? 1070:1094,minHeight:680)
        .overlay(alignment:.bottom){
            if let note=store.toast {
                Label(note,systemImage:"checkmark.circle.fill").font(.callout.weight(.medium))
                    .padding(.horizontal,18).padding(.vertical,10).background(.regularMaterial,in:Capsule())
                    .shadow(color:.black.opacity(0.12),radius:6,y:3).padding(.bottom,22).allowsHitTesting(false)
            }
        }
        .tint(palette.tint)
        .preferredColorScheme(store.immersive ? .dark:appearance==0 ? nil:appearance==1 ? .light:.dark)
        .navigationTitle("KongDo · "+store.module.rawValue)
        .toolbar {
            if !store.immersive {
                ToolbarItemGroup {
                    Button("撤销数据操作",systemImage:"arrow.uturn.backward"){store.stepHistory(false)}.disabled(store.history.back.isEmpty)
                    Button("重做数据操作",systemImage:"arrow.uturn.forward"){store.stepHistory(true)}.disabled(store.history.forward.isEmpty)
                    Button("随手记 · ⌥⌘K",systemImage:"square.and.pencil"){QuickPanel.shared.show()}
                    Button("新增任务",systemImage:"plus"){store.taskAction="new";store.module = .tasks}.keyboardShortcut("n")
                    Button("搜索",systemImage:"magnifyingglass"){store.taskAction="search";store.module = .tasks}.keyboardShortcut("f")
                    Button("全局搜索",systemImage:"text.magnifyingglass"){globalSearch=true}.keyboardShortcut("f",modifiers:[.command,.shift])
                    Button("检查更新",systemImage:"arrow.down.circle"){AppUpdateWindow.shared.show()}
                }
            }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.didWakeNotification)){_ in store.refreshNotifications()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in store.refreshNotifications()}
        .onReceive(NotificationCenter.default.publisher(for:.NSSystemTimeZoneDidChange)){_ in store.refreshNotifications()}
        .sheet(isPresented:$globalSearch){GlobalSearch(store:store)}
        .sheet(item:$store.incoming){batch in ImportPreview(store:store,batch:batch)}
        .onOpenURL{url in
            if store.incoming==nil,let row=Exchange.deepLink(url){store.incoming=Batch(rows:[row])}
        }
        .onChange(of:store.module){if store.module != .focus {store.immersive=false}}
        .alert("KongDo",isPresented:Binding(get:{store.message != nil},set:{if !$0{store.message=nil}})){
            Button("好"){}
        } message:{Text(store.message ?? "")}
        .disabled(store.database==nil)
    }
    @ViewBuilder var content:some View {
        switch store.module {
        case .overview:Dashboard(store:store)
        case .tasks:Home(store:store,filter:$store.listFilter,search:$store.listSearch,draft:$store.listDraft,selection:$store.listSelection)
        case .calendar:Planner(store:store)
        case .focus:FocusRoom(store:store,immersive:$store.immersive)
        case .habits:Habits(store:store)
        case .goals:GoalCenter(store:store)
        case .journal:JournalDesk(store:store)
        case .transfer:DataCenter(store:store)
        case .academic:Academic(store:store)
        }
    }
}
struct TodayPlan {
    let due:[Todo]
    let overdue:[Todo]
    let timeline:[Todo]
    let complete:Int
    let focus:Int
    let habits:[HabitStats]
    var ratio:Double {Double(complete)/Double(max(1,due.count))}
    init(_ data:Archive,now:Date) {
        let c=Civil.cal
        let day=c.startOfDay(for:now)
        let live=data.items.filter{!$0.trashed}
        due=live.filter{$0.due.map{c.isDate($0,inSameDayAs:now)} ?? false}.sorted{a,b in
            if (a.completed==nil) != (b.completed==nil) {return a.completed==nil}
            if a.priority != b.priority {return a.priority<b.priority}
            return (a.due ?? now)<(b.due ?? now)
        }
        complete=due.filter{$0.completed != nil}.count
        overdue=live.filter{$0.completed==nil && ($0.due ?? now)<day}.sorted{($0.due ?? now)<($1.due ?? now)}
        timeline=data.calendarRows.filter{$0.timed && $0.occurs(day)}.sorted{($0.blockStart ?? now)<($1.blockStart ?? now)}
        let book=data.focus ?? FocusBook()
        focus=Int(book.daily()[day] ?? 0)
        habits=(data.habits ?? []).filter{!$0.archived && $0.scheduled(day)}.map{HabitStats($0,book.history,now:now)}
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
    precondition(TodayPlan(Archive(),now:now).ratio==0 && Module.allCases.count==9)
    print("Dashboard checks passed: due, progress, overdue, timeline, habits and empty state")
}

func navigationChecks() throws {
    precondition(String(Module.allCases.map(\.shortcut))=="01256789j")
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
