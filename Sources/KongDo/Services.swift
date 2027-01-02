import SwiftUI
import UserNotifications
import Carbon.HIToolbox

final class NotificationPresentation:NSObject,UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center:UNUserNotificationCenter,didReceive response:UNNotificationResponse,withCompletionHandler completionHandler:@escaping ()->Void){
        let request=response.notification.request
        guard request.content.categoryIdentifier.hasPrefix("KongDo.") else{completionHandler();return}
        let key=request.identifier,action=response.actionIdentifier
        Task{@MainActor in Alerts.shared.respond(key,action);completionHandler()}
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping (UNNotificationPresentationOptions)->Void){
        let key=notification.request.identifier
        guard key.hasPrefix("habit.") else {completionHandler([.banner,.sound,.list]);return}
        Task{@MainActor in
            completionHandler(Alerts.shared.skippedHabit(key) ? []:[.banner,.sound,.list])
        }
    }
}
@MainActor final class Alerts:ObservableObject {
    static let shared=Alerts()
    private let delegate=NotificationPresentation()
    private let center=UNUserNotificationCenter.current()
    private var work:Task<Void,Never>?
    @Published var issue=""
    private var lastPlan:[String:String]?
    private weak var store:Store?
    private var pulse:Timer?
    private var deferred=[(String,String)]()
    func skippedHabit(_ key:String)->Bool {
        let parts=key.split(separator:".")
        guard parts.count==3,let id=UUID(uuidString:String(parts[1])),
              let h=store?.data.habits?.first(where:{$0.id==id}) else{return false}
        return h.skips?[Habit.key(Date())] != nil
    }
    func prepare(){
        let old="KongDo.Countdown"
        center.removePendingNotificationRequests(withIdentifiers:[old])
        center.removeDeliveredNotifications(withIdentifiers:[old])
        UserDefaults.standard.removeObject(forKey:old)
        center.delegate=delegate
        let done=UNNotificationAction(identifier:"done",title:"完成",options:[.authenticationRequired])
        let tomorrow=UNNotificationAction(identifier:"tomorrow",title:"改到明天",options:[.authenticationRequired])
        let later=UNNotificationAction(identifier:"later",title:"10 分钟后",options:[.authenticationRequired])
        let seen=UNNotificationAction(identifier:"seen",title:"确认",options:[.authenticationRequired])
        func category(_ name:String,_ actions:[UNNotificationAction])->UNNotificationCategory {
            UNNotificationCategory(identifier:name,actions:actions,intentIdentifiers:[],options:[])
        }
        center.setNotificationCategories([category("KongDo.task",[done,tomorrow,later,seen]),category("KongDo.slot",[seen])])
    }
    func connect(_ store:Store){
        self.store=store
        for (id,action) in deferred {respond(id,action)}
        deferred.removeAll()
        if pulse==nil {
            pulse=Timer.scheduledTimer(withTimeInterval:60,repeats:true){[weak self] _ in
                Task{@MainActor in
                    guard let self,let store=self.store else{return}
                    if store.data.items.contains(where:{$0.isPending && !$0.trashed && ($0.nagMinutes != nil || $0.lead != nil || $0.later != nil)}){
                        self.refresh(store.data.items)
                    }
                }
            }
        }
    }
    func respond(_ id:String,_ action:String){
        guard let store else{deferred.append((id,action));return}
        if action==UNNotificationDefaultActionIdentifier {AlarmPanel.shared.show(store);return}
        guard let raw=id.split(separator:".").first,let uuid=UUID(uuidString:String(raw)) else{return}
        var db=store.data
        let now=Date()
        guard let i=db.items.firstIndex(where:{$0.id==uuid && !$0.trashed && $0.isPending}),
              let stamp=Double(id.split(separator:".").last ?? "") else{return}
        let time=Date(timeIntervalSince1970:stamp)
        guard let event=TaskAlarm.events([db.items[i]],quiet:true,now:time.addingTimeInterval(-1)).first(where:{$0.id==id}),
              event.date<=now.addingTimeInterval(2),event.current || action=="seen" else{return}
        switch action {
        case "done":db.setCompleted([uuid],true)
        case "seen":db.items[i].readThrough=now
        case "later":db.items[i].snooze(now.addingTimeInterval(600))
        case "tomorrow":
            if let reason=db.items[i].replan(.date(Civil.plus(now,1)),now:now){
                store.message=reason;AlarmPanel.shared.show(store);return
            }
            db.items[i].later=nil
            db.items[i].readThrough=now
        default:return
        }
        if store.commit(db){center.removeDeliveredNotifications(withIdentifiers:[id])}
    }
    func refresh(_ items:[Todo],force:Bool=false){
        let quiet=UserDefaults.standard.bool(forKey:"quietTitles")
        center.delegate=delegate
        work?.cancel()
        work=Task {
            do {
                try await Task.sleep(for:.milliseconds(280))
                let job=Task.detached(priority:.utility){TaskAlarm.events(items,quiet:quiet)}
                let events=await withTaskCancellationHandler(operation:{await job.value},onCancel:{job.cancel()})
                try Task.checkCancellation()
                let now=Date()
                let upcoming=events.filter{$0.date>now}.sorted{$0.date==$1.date ? $0.id<$1.id:$0.date<$1.date}
                let future=Array(upcoming.prefix(48))
                let plan=Dictionary(uniqueKeysWithValues:future.map{($0.id,$0.title+($0.current ? "|task":"|slot"))})
                if !force && plan==lastPlan && issue.isEmpty {return}
                lastPlan=nil
                let pending=await center.pendingNotificationRequests()
                try Task.checkCancellation()
                let existing=Dictionary(pending.map{($0.identifier,$0)},uniquingKeysWith:{a,_ in a})
                let wanted=Set(future.map{$0.id})
                let obsolete=pending.map(\.identifier).filter{$0 != "KongDo.Focus" && !$0.hasPrefix("habit.") && !wanted.contains($0)}
                if !obsolete.isEmpty {center.removePendingNotificationRequests(withIdentifiers:obsolete)}
                issue=""
                guard !future.isEmpty else{lastPlan=plan;return}
                let granted=try await center.requestAuthorization(options:[.alert,.sound])
                try Task.checkCancellation()
                guard granted else {issue="提醒未启用，请在系统设置的通知中允许 KongDo。";return}
                for event in future {
                    try Task.checkCancellation()
                    let id=event.id,date=event.date,body=event.title
                    let category=event.current ? "KongDo.task":"KongDo.slot"
                    if let previous=existing[id],previous.content.categoryIdentifier==category,
                        previous.content.body==body,
                        let old=(previous.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate(),
                        abs(old.timeIntervalSince(date))<1 {continue}
                    let content=UNMutableNotificationContent()
                    content.title="KongDo · 任务提醒"
                    content.categoryIdentifier=category
                    content.body=body
                    content.sound = .default
                    let comps=Calendar.current.dateComponents([.year,.month,.day,.hour,.minute,.second],from:date)
                    let trigger=UNCalendarNotificationTrigger(dateMatching:comps,repeats:false)
                    try await center.add(UNNotificationRequest(identifier:id,content:content,trigger:trigger))
                }
                let queued=Set(await center.pendingNotificationRequests().map{$0.identifier})
                try Task.checkCancellation()
                let missing=future.filter{$0.date.timeIntervalSinceNow>2 && !queued.contains($0.id)}
                if !missing.isEmpty {
                    issue="有 \(missing.count) 条提醒未排入系统，请在设置中重新检查提醒。"
                    return
                }
                if upcoming.count>future.count {issue="已优先安排最近 48 条提醒，请保持 KongDo 运行以补排后续提醒。"}
                lastPlan=plan
            } catch is CancellationError {} catch {issue="无法安排提醒 · "+error.localizedDescription}
        }
    }
}

@MainActor final class QuickPanel {
    static let shared=QuickPanel()
    var store:Store?
    var panel:NSPanel?
    var key:EventHotKeyRef?
    var handler:EventHandlerRef?
    func register(_ store:Store){
        self.store=store
        guard handler==nil else{return}
        var spec=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let result=InstallEventHandler(GetApplicationEventTarget(),{_,_,_ in
            DispatchQueue.main.async{QuickPanel.shared.show()}
            return noErr
        },1,&spec,nil,&handler)
        let id=EventHotKeyID(signature:0x4B444F31,id:1)
        if result != noErr || RegisterEventHotKey(UInt32(kVK_ANSI_K),UInt32(cmdKey | optionKey),id,GetApplicationEventTarget(),0,&key) != noErr {
            store.message="快捷键 ⌥⌘K 不可用，请使用菜单栏快速添加。"
        }
    }
    func show(){
        guard let store,store.database != nil else{return}
        let window=panel ?? NSPanel(contentRect:NSRect(x:0,y:0,width:580,height:398),styleMask:[.titled,.closable,.utilityWindow],backing:.buffered,defer:false)
        if panel==nil {
            panel=window
            window.isReleasedWhenClosed=false
            window.title="快速添加 · KongDo"
            window.level = .floating
            window.collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary]
            window.contentView=NSHostingView(rootView:QuickEntry(store:store))
            window.center()
        }
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
        NotificationCenter.default.post(name:Notification.Name("KongDoFocus"),object:nil)
    }
}
struct StatusMenu:View {
    @ObservedObject var store:Store
    var body:some View {
        Button("快速添加…    ⌥⌘K"){QuickPanel.shared.show()}.disabled(store.database==nil)
        Button("专注计时    ⌘5"){store.module = .focus;HomeWindow.present()}
        if let run=store.book.active {
            Text(run.title)
            Button(run.since==nil ? "继续计时":"暂停计时"){store.toggleClock()}
            Button(run.kind.rest ? "结束休息":"结束并记录"){store.finishClock()}
        }
        Button("打开 KongDo"){HomeWindow.present()}
        Divider()
        let today=store.data.items.filter{$0.matches("today","",now:Date())}.sorted{($0.due ?? .distantFuture)<($1.due ?? .distantFuture)}
        Text("今日待办 · \(today.count)")
        ForEach(Array(today.prefix(8))){item in shortcut(item)}
        Menu("已逾期"){
            ForEach(Array(store.data.items.filter{$0.matches("late","",now:Date())}.prefix(12))){item in shortcut(item)}
        }
        Menu("收集箱"){
            ForEach(Array(store.data.items.filter{$0.matches("inbox","",now:Date())}.prefix(12))){item in shortcut(item)}
        }
        Divider()
        Button("退出 KongDo"){NSApp.terminate(nil)}
    }
    private func shortcut(_ item:Todo)->some View {
        Menu(item.title){
            if !item.scheduleText.isEmpty {Text(item.scheduleText)}
            Button("标记完成"){store.data.setCompleted([item.id],true)}
            LaterActions(store:store,item:item)
            Button("在清单中查看"){
                store.listFilter="all";store.listSearch="";store.listSelection=item.id;store.module = .tasks
                HomeWindow.present()
            }
        }
    }
}
