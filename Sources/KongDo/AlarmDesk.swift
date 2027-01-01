import SwiftUI

extension Todo {
    var validAlarms:Bool {
        (moreLeads ?? []).count<=7 && (moreLeads ?? []).allSatisfy{(0...525600).contains($0)}
            && [5,10,15,30,60].contains(nagMinutes ?? 10)
    }
    var alarmOffsets:[Int] {
        guard let lead else{return []}
        return Set([lead]+(moreLeads ?? [])).sorted(by:>)
    }
    mutating func disableAlarms(){
        lead=nil;moreLeads=nil;remindAtStart=nil;nagMinutes=nil;readThrough=nil
    }
    mutating func toggleAlarm(_ n:Int){
        var offsets=alarmOffsets
        if offsets.contains(n){offsets.removeAll{$0==n}}
        else if offsets.count<8 {offsets.append(n)}
        if offsets.isEmpty {disableAlarms();return}
        lead=offsets.first
        moreLeads=offsets.count>1 ? Array(offsets.dropFirst()):nil
        readThrough=nil
    }
    mutating func snooze(_ date:Date,now:Date=Date()){
        later=date
        readThrough=now
    }
    func expanded(_ primary:[Date])->[Date] {
        var seconds=Set<Int>()
        if let lead {
            let offsets=alarmOffsets
            for date in primary {
                for n in offsets {seconds.insert(Int(date.timeIntervalSince1970)+(lead-n)*60)}
            }
        }
        if let laterDate {
            let until=Int(laterDate.timeIntervalSince1970)
            seconds=seconds.filter{$0>=until}
            seconds.insert(until)
        }
        return seconds.sorted().map{Date(timeIntervalSince1970:Double($0))}.filter{$0>(readThrough ?? .distantPast)}
    }
    var currentDates:[Date]{expanded(alertDate.map{[$0]} ?? [])}
    func alarmDates()->[Date]{expanded(plannedAlerts())}
    func waiting(_ now:Date)->Date? {
        guard !trashed,completed==nil,lead != nil || later != nil else{return nil}
        return alarmDates().last{$0<=now}
    }
}

struct AlarmOptions:View {
    @Binding var draft:ScheduleDraft
    @State private var minutes=45
    var body:some View {
        let offsets=draft.value.alarmOffsets
        VStack(alignment:.leading,spacing:12){
            HStack{
                Text("提醒时间 · 可多选").font(.headline)
                Spacer()
                Button("不提醒"){draft.value.disableAlarms()}
            }
            if draft.range {
                Picker("计算基准",selection:Binding(get:{draft.value.remindAtStart==true},set:{draft.value.remindAtStart=$0 ? true:nil})){
                    Text("开始时间").tag(true);Text("截止时间").tag(false)
                }.pickerStyle(.segmented)
            }
            let options=Set([0,5,10,15,30,60,120,1440]+offsets).sorted()
            ForEach(options,id:\.self){n in
                Toggle(n==0 ? zero:n==1440 ? "提前一天":"提前 \(n) 分钟",isOn:Binding(get:{offsets.contains(n)},set:{_ in draft.value.toggleAlarm(n)}))
                    .toggleStyle(.checkbox).disabled(offsets.count>=8 && !offsets.contains(n))
            }
            HStack{
                Text("提前")
                TextField("分钟",value:$minutes,format:.number.grouping(.never)).frame(width:68)
                Text("分钟")
                Button("添加"){draft.value.toggleAlarm(minutes)}
                    .disabled(!(1...525600).contains(minutes) || offsets.contains(minutes) || offsets.count>=8)
            }
            Divider()
            Picker("持续提醒",selection:Binding(get:{draft.value.nagMinutes ?? 0},set:{draft.value.nagMinutes=$0==0 ? nil:$0})){
                Text("关闭").tag(0)
                ForEach([5,10,15,30,60],id:\.self){n in Text("每 \(n) 分钟").tag(n)}
            }.disabled(offsets.isEmpty)
            Text("最多选 8 个时间。持续提醒会在确认或完成后停止。退出应用后只能收到已排入系统的提醒。").font(.caption).foregroundStyle(.secondary)
        }
    }
    var zero:String {
        if !draft.result.timed {return String(format:"当天 %02d:00",Todo.wholeHour)}
        return draft.value.remindAtStart==true ? "开始时":"截止时"
    }
}

@MainActor final class AlarmPanel {
    static let shared=AlarmPanel()
    private var panel:NSPanel?
    func show(_ store:Store,_ id:UUID?=nil){
        let window=panel ?? NSPanel(contentRect:NSRect(x:0,y:0,width:560,height:430),styleMask:[.titled,.closable,.utilityWindow],backing:.buffered,defer:false)
        window.isReleasedWhenClosed=false
        window.level = .floating
        window.title=id==nil ? "提醒中心 · KongDo":"指定稍后提醒 · KongDo"
        window.contentView=NSHostingView(rootView:AlarmInbox(store:store,target:id).id(UUID()))
        if panel==nil {window.center()}
        panel=window
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
    }
    func close(){panel?.orderOut(nil)}
}
struct AlarmInbox:View {
    @ObservedObject var store:Store
    let target:UUID?
    @State private var date=Date().addingTimeInterval(1800)
    @State private var now=Date()
    @State private var problem=""
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            if let target {
                if let row=store.data.items.first(where:{$0.id==target && !$0.trashed && $0.completed==nil}){
                    StudyHeading("稍后提醒","SNOOZE")
                    Text(row.title).font(.title3).lineLimit(2)
                    DatePicker("提醒时间",selection:$date,displayedComponents:[.date,.hourAndMinute])
                    Text("此前的提醒暂缓到指定时间，任务截止日期保持不变。").foregroundStyle(.secondary)
                    HStack{
                        Spacer()
                        Button("取消"){AlarmPanel.shared.close()}.keyboardShortcut(.cancelAction)
                        Button("保存"){
                            guard date>Date() else{problem="请选择未来的时间";return}
                            var db=store.data
                            guard let i=db.items.firstIndex(where:{$0==row}) else{problem="任务已变化，请重新打开";return}
                            db.items[i].snooze(date)
                            if store.commit(db){AlarmPanel.shared.close()}else{problem="未能保存，请重试"}
                        }.keyboardShortcut(.defaultAction)
                    }
                } else {Text("任务已完成或已移除")}
            } else {
                let rows=store.data.items.compactMap{row -> WaitingRow? in
                    guard let date=row.waiting(now) else{return nil}
                    return WaitingRow(item:row,date:date)
                }.sorted{$0.date>$1.date}
                StudyHeading("待确认 · \(rows.count)","REMINDERS")
                Text("按计划时间汇总，每项显示最近一次。确认会停止本次催促，之后设定的提醒仍然有效。").font(.callout).foregroundStyle(.secondary)
                if rows.isEmpty {ContentUnavailableView("暂无待确认提醒",systemImage:"bell.badge")}
                else {
                    List(rows){row in
                        HStack{
                            VStack(alignment:.leading,spacing:4){
                                Text(row.item.title).lineLimit(2)
                                Text(row.date.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Menu("稍后"){
                                Button("指定时间…"){AlarmPanel.shared.show(store,row.id)}
                                ForEach([10,30,60,120],id:\.self){m in
                                    Button("\(m) 分钟后"){store.adjustTask(row.id){$0.snooze(Date().addingTimeInterval(Double(m)*60))}}
                                }
                            }.fixedSize().disabled(!row.item.currentDates.contains(row.date))
                            Button("确认"){store.adjustTask(row.id){$0.readThrough=Date()}}
                            Button("完成"){store.data.setCompleted([row.id],true)}
                                .disabled(!row.item.currentDates.contains(row.date)).help("仅可完成当前期次")
                        }.padding(.vertical,6)
                    }.buttonStyle(.borderless)
                }
            }
            if !problem.isEmpty {Text(problem).foregroundStyle(.orange)}
        }.padding(22).frame(width:560,height:430)
        .onReceive(Timer.publish(every:30,on:.main,in:.common).autoconnect()){now=$0}
    }
    struct WaitingRow:Identifiable {
        var item:Todo
        var date:Date
        var id:UUID {item.id}
    }
}

func alarmDeskChecks()throws{
    let base=Recess.date(20270104)!.addingTimeInterval(9*3600)
    func at(_ minutes:Int)->Date {base.addingTimeInterval(Double(minutes)*60)}
    var t=Todo(title:"备课",due:at(60),timed:true,lead:0,duration:60)
    t.remindAtStart=true
    t.toggleAlarm(15);t.toggleAlarm(45)
    precondition(t.alarmDates()==[at(-45),at(-15),at(0)])
    var saved=Todo(title:"保存")
    saved.applySchedule(ScheduleDraft(t).result)
    precondition(saved.alarmDates()==t.alarmDates())
    t.nagMinutes=10
    let plan=TaskAlarm.events([t],quiet:true,now:at(-12))
    precondition(plan.count==15 && Set(plan.map(\.id)).count==15 && plan.allSatisfy{$0.current && $0.title != t.title})
    precondition(plan.contains{$0.date==at(-5)} && plan.contains{$0.date==at(10)})
    precondition(t.waiting(at(-12))==at(-15))
    t.readThrough=at(-12)
    precondition(t.waiting(at(-10))==nil && t.alarmDates()==[at(0)])
    t.snooze(at(20),now:at(-10))
    precondition(t.alarmDates()==[at(20)] && t.waiting(at(19))==nil && t.due==at(60))
    t.readThrough=at(21)
    precondition(TaskAlarm.events([t],quiet:false,now:at(22)).isEmpty)
    t.clearSchedule()
    precondition(t.alertDate==nil && t.nagMinutes==nil && t.moreLeads==nil && t.later==nil)
    var repeatTask=Todo(title:"开会",due:base,timed:true,cycle:.daily,lead:0)
    repeatTask.occurrencesLeft=3
    repeatTask.toggleAlarm(30)
    let alerts=TaskAlarm.events([repeatTask],quiet:false,now:base)
    precondition(alerts.count==6 && alerts.filter{$0.current}.count==2)
    var db=Archive(items:[repeatTask])
    db.setCompleted([repeatTask.id],true,now:base)
    let next=TaskAlarm.events(db.items,quiet:false,now:base)
    precondition(next.count==4 && next.map(\.date)==Array(alerts.dropFirst(2)).map(\.date))
    let decoded=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(db)).validated()
    precondition(decoded==db)
    print("Alarm desk checks passed: offsets, range, confirmation, snooze, follow-ups, recurrence, privacy and storage")
}
