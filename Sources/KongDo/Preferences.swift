import SwiftUI

enum Palette:String,CaseIterable {
    case jade="松石",ink="靛青",berry="梅紫",amber="赤陶"
    var tint:Color {
        switch self {
        case .jade:return Color(red:0.02,green:0.48,blue:0.45)
        case .ink:return Color(red:0.2,green:0.34,blue:0.62)
        case .berry:return Color(red:0.52,green:0.28,blue:0.49)
        case .amber:return Color(red:0.65,green:0.31,blue:0.17)
        }
    }
}
struct Preferences:View {
    @ObservedObject var store:Store
    @ObservedObject var alerts=Alerts.shared
    @AppStorage("appearance") var appearance=0
    @AppStorage("compactRail") var compact=false
    @AppStorage("palette") var palette=Palette.jade
    @AppStorage("dense") var dense=false
    @AppStorage("landing") var landing=Module.overview
    @AppStorage("quietTitles") var quiet=false
    @AppStorage("wholeHour") var hour=9
    @AppStorage("startWeek") var week=false
    @AppStorage("prioritySort") var sort=false
    @AppStorage("reduceMotion") var reduce=false
    @AppStorage("focusWork") var focus=60
    @AppStorage("focusSmall") var short=5
    @AppStorage("focusLarge") var long=15
    var body:some View {
        TabView {
            Form{
                Section("工作区"){
                    Picker("启动页面",selection:$landing){
                        ForEach(Module.allCases){m in Text(m.rawValue).tag(m)}
                    }
                    Picker("外观",selection:$appearance){
                        Text("跟随系统").tag(0)
                        Text("浅色").tag(1)
                        Text("深色").tag(2)
                    }.pickerStyle(.segmented)
                    Picker("主题色",selection:$palette){
                        ForEach(Palette.allCases,id:\.self){p in Text(p.rawValue).tag(p)}
                    }.pickerStyle(.segmented)
                    Toggle("精简导航栏",isOn:$compact)
                    Toggle("紧凑任务行",isOn:$dense)
                    Toggle("清单优先显示高优先级任务",isOn:$sort)
                    Toggle("关闭导航动效",isOn:$reduce)
                }
                Section("快捷键"){
                    Text("⇧⌘M 清单多选　⌥⌘K 快速添加　⇧⌘F 全局搜索　⌘0–2、⌘5–9 切换模块　⌘J 日志")
                    Text("⌥⌘Z 撤销数据操作　⇧⌥⌘Z 重做　⌘Z 撤销文本编辑")
                }
            }.tabItem{Label("通用",systemImage:"gearshape")}
            Form{
                Section("任务提醒"){
                    Picker("全天任务提醒时间",selection:$hour){
                        ForEach(0..<24,id:\.self){n in Text(String(format:"%02d:00",n)).tag(n)}
                    }
                    Toggle("在任务通知中隐藏任务名称",isOn:$quiet)
                    Text("以上设置仅用于已开启提醒的任务。习惯和专注通知独立管理。").font(.caption)
                    Button("重新检查提醒"){store.refreshNotifications()}
                    if !alerts.issue.isEmpty {Text(alerts.issue).foregroundStyle(.orange)}
                }
                Section("专注时长"){
                    Stepper("番茄钟 \(focus) 分钟",value:$focus,in:1...720)
                    Stepper("短休息 \(short) 分钟",value:$short,in:1...720)
                    Stepper("长休息 \(long) 分钟",value:$long,in:1...720)
                }
            }.tabItem{Label("提醒与专注",systemImage:"bell")}
            Form{
                Section("本机数据"){
                    Text("\(store.data.items.count) 条任务 · \(store.data.groups.filter{!$0.isFolder}.count) 个清单")
                    Text("每天首次修改已有数据前自动备份。备份为明文，请妥善保管。")
                    HStack{
                        Button("立即备份"){store.backup()}
                        Button("恢复备份…"){store.restore()}
                        Button("检查数据库"){store.checkStorage()}
                    }
                    Button("恢复上一份快照…"){store.loadPrevious()}
                    Text("数据撤销保留本次运行内最近的修改，最多 40 步。专注计时与历史不参与撤销。恢复备份前将保存当前库。").font(.caption)
                }
                Section("KongDo "+(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "")){
                    Button("检查更新…"){AppUpdateWindow.shared.show()}
                }
            }.tabItem{Label("数据与更新",systemImage:"externaldrive")}
        }.formStyle(.grouped).padding().frame(width:550,height:500).tint(palette.tint)
        .preferredColorScheme(appearance==0 ? nil:appearance==1 ? .light:.dark)
        .onChange(of:hour){store.refreshNotifications()}
        .onChange(of:quiet){store.refreshNotifications()}
    }
}

extension Store {
    func refreshNotifications(){
        guard database != nil,servicesStarted,!recoveryLaunch else{return}
        Alerts.shared.refresh(data.items,force:true)
        HabitNotices.shared.update(data.habits ?? [])
    }
    func modifySelection(_ action:(inout Todo)->Void){
        guard module == .tasks,let id=listSelection,let i=data.items.firstIndex(where:{$0.id==id && !$0.trashed}) else{return}
        var item=data.items[i]
        action(&item)
        data.items[i]=item
    }
    func duplicate(_ t:Todo){
        var copy=t
        copy.id=UUID();copy.todayPin=nil;copy.completed=nil;copy.trashed=false
        copy.title+=" · 副本";copy.termID=nil;copy.classInfo=nil;copy.lessonPlan=nil;copy.disableAlarms();copy.later=nil
        copy.changes=nil;copy.related=nil;copy.blocks=nil;copy.projectStart=nil;copy.predecessor=nil;copy.readPages=nil
        copy.steps=t.steps.map{$0.fresh}
        data.items.insert(copy,at:0)
    }
}
struct LibraryCommands:Commands {
    @ObservedObject var store:Store
    var body:some Commands {
        CommandMenu("任务"){
            Button("撤销数据操作"){store.stepHistory(false)}.keyboardShortcut("z",modifiers:[.option,.command]).disabled(store.history.back.isEmpty)
            Button("重做数据操作"){store.stepHistory(true)}.keyboardShortcut("z",modifiers:[.option,.shift,.command]).disabled(store.history.forward.isEmpty)
            Divider()
            Group{
                Button("完成或重新打开"){
                    if let t=store.data.items.first(where:{$0.id==store.listSelection}) {store.data.setCompleted([t.id],t.completed==nil)}
                }.keyboardShortcut(.return,modifiers:.command)
                if let task=store.data.items.first(where:{$0.id==store.listSelection && !$0.trashed}){
                    Button("开始番茄计时"){store.projectTimer(task.id)}.keyboardShortcut("t",modifiers:[.command,.shift]).disabled(task.completed != nil)
                    if let project=store.data.owner(of:task){
                        Button("打开所属项目"){store.showProject(project.id)}.keyboardShortcut("p",modifiers:[.command,.shift])
                    }
                }
                Button("移至今天"){store.modifySelection{$0.moveDay(0)}}.keyboardShortcut("t",modifiers:[.option,.command])
                Button("移至明天"){store.modifySelection{$0.moveDay(1)}}.keyboardShortcut("d",modifiers:[.option,.command])
                Button("移入回收站"){store.modifySelection{$0.trashed=true};store.listSelection=nil}.keyboardShortcut(.delete,modifiers:.command)
            }.disabled(store.module != .tasks || store.listSelection==nil)
        }
    }
}
