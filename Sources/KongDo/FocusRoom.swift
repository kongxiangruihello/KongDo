import SwiftUI

struct FocusRoom:View {
    @ObservedObject var store:Store
    @State private var page=0
    var compact=false
    var manageDays:(()->Void)?=nil
    private var kind:ClockKind {
        get {store.focusMode}
        nonmutating set {store.focusMode=newValue}
    }
    @Binding var immersive:Bool
    @State private var confirm=false
    @AppStorage("quietFocus") private var quiet=false
    @State private var configure=false
    @State private var day=Date()
    @AppStorage("focusWork") private var work=60
    @AppStorage("focusCountdown") private var countdown=45
    @AppStorage("focusSmall") private var small=5
    @AppStorage("focusLarge") private var large=15
    @AppStorage("appearance") private var appearance=0
    var run:FocusRun? {store.book.active}
    var current:ClockKind {run?.kind ?? kind}
    var habitLinks:[Habit]{(store.data.habits ?? []).filter{$0.availableForFocus(Date())}}
    var tasks:[Todo]{store.data.items.filter{!$0.trashed && $0.completed==nil}}
    @Environment(\.deskTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    var color:Color {immersive ? theme.accent(.dark):current.rest ? .indigo:theme.accent(scheme)}
    var length:Binding<Int>{
        switch current {
        case .tomato:return $work
        case .short:return $small
        case .long:return $large
        default:return $countdown
        }
    }
    var body:some View {
        VStack(spacing:0){
            if compact {smallClock}
            else if page==1 {
                HStack{Button("返回计时"){page=0};Spacer();StudyHeading("历史与统计","FOCUS")}.studyHeader()
                FocusReview(store:store)
            }
            else {timerPanel}
        }.frame(minWidth:compact ? 0:800,minHeight:compact ? 0:640)
        .tint(color).preferredColorScheme(immersive ? .dark:appearance==0 ? nil:appearance==1 ? .light:.dark)
        .onChange(of:store.focusRequest,initial:true){
            if !compact,let id=store.focusRequest {
                page=0
                if run==nil {store.focusLink=id;kind = .tomato}
                store.focusRequest=nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didExitFullScreenNotification)){note in
            if let window=note.object as? NSWindow,window.title.contains("KongDo"){immersive=false}
        }
        .alert("放弃本次计时？",isPresented:$confirm){
            Button("取消",role:.cancel){}
            Button("放弃",role:.destructive){store.finishClock(save:false)}
        } message:{Text("本次时长不会计入专注历史。")}
    }
    private func enter(){
        immersive=true
        if let w=NSApp.keyWindow,!w.styleMask.contains(.fullScreen) {w.toggleFullScreen(nil)}
    }
    private func leave(){
        immersive=false
        if let w=NSApp.keyWindow,w.styleMask.contains(.fullScreen){w.toggleFullScreen(nil)}
    }
    private var header:some View {
        HStack(spacing:compact ? 12:22){
            Menu {
                ForEach(ClockKind.allCases,id:\.self){k in
                    Button(k == .tomato ? "番茄计时":k.rawValue){kind=k}
                }
            }label:{
                HStack(spacing:10){
                    Text(current == .tomato ? "番茄计时":current.rawValue).font(compact ? .headline:.folio(25))
                    Image(systemName:"chevron.down").foregroundStyle(.secondary)
                }
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().disabled(run != nil)
            Spacer()
            Button{quiet.toggle();store.scheduleClock()}label:{
                Image(systemName:quiet ? "speaker.slash":"speaker.wave.2").font(compact ? .body:.title2)
            }.help(quiet ? "开启结束提示音":"关闭结束提示音")
            Menu {
                Button("计时时长…"){configure=true}.disabled(run != nil || current == .up)
                Button("历史与统计"){page=1}
                if !compact {Button("沉浸专注"){enter()}}
                Divider()
                Text("本组已完成 \(store.book.streak) / 4 轮")
                if let manageDays {Button("倒数纪念日",systemImage:"calendar.badge.clock",action:manageDays)}
                if compact {Divider();StatusMenu(store:store)}
            }label:{Image(systemName:"ellipsis").font(compact ? .body:.title2).frame(width:30,height:30)}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("更多")
        }.buttonStyle(.plain).padding(.leading,compact ? 16:30).padding(.trailing,compact ? 10:30).padding(.top,compact ? 10:20)
    }
    private var subject:some View {
        let selected=habitLinks.first{$0.id==store.focusLink}
        let title=selected.map{"习惯 · "+$0.name} ?? tasks.first{$0.id==store.focusLink}?.title ?? "选择习惯或任务"
        return Group{
            if let run {
                if !compact && !immersive,let id=run.taskID,let t=store.data.items.first(where:{$0.id==id && !$0.trashed}){
                    HStack{
                        Button(t.title){store.showListTask(id)}.buttonStyle(.plain).help("返回清单")
                        if let project=store.data.owner(of:t){
                            Button{store.showProject(project.id)}label:{Image(systemName:"folder")}.help(project.name)
                        }
                    }
                } else {Text((run.habitID==nil ? "":"习惯 · ")+run.title)}
            }
            else if current.rest {Text(current.rawValue)}
            else if immersive {Text(title)}
            else {
                Menu {
                    Button("自由专注"){store.focusLink=nil}
                    if !habitLinks.isEmpty {
                        Section("今日习惯"){
                            ForEach(habitLinks){h in
                                Button(h.name+" · "+h.focusHint(current)){store.focusLink=h.id}
                            }
                        }
                    }
                    Section("任务"){ForEach(tasks){t in Button(t.title){store.focusLink=t.id}}}
                }label:{HStack(spacing:5){Text(String(title.prefix(compact ? 15:18))).lineLimit(1);Image(systemName:"chevron.right").font(.body)}}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(horizontal:true,vertical:true)
            }
        }.font(.system(size:compact ? 14:19,weight:.medium)).lineLimit(1).frame(maxWidth:compact ? 268:410)
    }
    @ViewBuilder private var subjectWithHint:some View {
        subject
        if !current.rest && !immersive,let h=linkedHabit {
            Text(h.focusHint(current)).font(.caption).foregroundStyle(.secondary).padding(.top,4)
        }
    }
    private var linkedHabit:Habit? {
        if let run {return store.data.habits?.first{$0.id==run.habitID}}
        return habitLinks.first{$0.id==store.focusLink}
    }
    private var controls:some View {
        VStack(spacing:10){
            Button{
                if run != nil {store.toggleClock()}
                else {store.startClock(kind,length.wrappedValue,store.focusLink)}
            }label:{
                Text(run==nil ? "开始":run?.since==nil ? "继续":"暂停").font(.system(size:compact ? 13:18,weight:.medium))
                    .frame(width:compact ? 110:180,height:compact ? 36:52).foregroundStyle(immersive ? Color.black:.white)
                    .background(color,in:Capsule()).contentShape(Capsule())
            }.buttonStyle(.plain).keyboardShortcut(run==nil ? .return:.space,modifiers:[])
            HStack(spacing:24){
                if let run {
                    Button(run.kind.rest ? "结束休息":"结束并记录"){store.finishClock()}
                    if !run.kind.rest {Button("放弃"){confirm=true}}
                } else if current.rest {Button("跳过休息"){kind = .tomato}}
                if immersive {Button("退出沉浸"){leave()}.keyboardShortcut(.cancelAction)}
            }.buttonStyle(.plain).foregroundStyle(.secondary).frame(height:compact && run==nil && !current.rest ? 0:18)
        }
    }
    private func liveDial(_ size:CGFloat)->some View {
                TimelineView(.periodic(from:.now,by:1)){ctx in dial(ctx.date,size)}
                    .onTapGesture{if !immersive && run==nil && current != .up {configure=true}}
                    .popover(isPresented:$configure){
                        VStack(spacing:16){
                            Text("计时时长 · 分钟").font(.headline)
                            HStack{
                                ForEach(current.rest ? [5,10,15,20]:[25,45,60,90],id:\.self){n in
                                    Button("\(n)"){length.wrappedValue=n;configure=false}
                                }
                            }
                            HStack{
                                Stepper("\(length.wrappedValue) 分钟",value:length,in:1...720)
                                Button("完成"){configure=false}
                            }
                        }.padding(20)
                    }
    }
    private var smallClock:some View {
        let totals=FocusToday(store.book,day)
        return VStack(spacing:0){
            if page==1 {
                HStack{
                    Button("返回计时"){page=0}
                    Spacer()
                    Text("近期专注").font(.headline)
                }.padding()
                ScrollView{
                    LazyVStack(spacing:12){
                        if store.book.history.isEmpty {Text("暂无专注记录").foregroundStyle(.secondary)}
                        ForEach(Array(store.book.history.prefix(50))){entry in
                            HStack{
                                VStack(alignment:.leading,spacing:4){
                                    Text(entry.title).lineLimit(1)
                                    Text(entry.pieces.first?.start.formatted() ?? "").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(minuteDial(Int(entry.seconds))).monospacedDigit()
                            }
                        }
                    }.padding(.horizontal)
                }
            } else {
                header
                Spacer(minLength:40)
                subjectWithHint
                Spacer(minLength:10)
                liveDial(198)
                Spacer(minLength:12)
                controls
                Button{page=1}label:{
                    TimelineView(.periodic(from:.now,by:1)){ctx in
                        Text(totals.label(run,ctx.date)).font(.system(size:12)).monospacedDigit()
                    }
                }.buttonStyle(.plain).foregroundStyle(.secondary).padding(.top,1)
                Spacer(minLength:8)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .onAppear{day=Date();page=0}
        .onReceive(NotificationCenter.default.publisher(for:.NSCalendarDayChanged)){_ in day=Date()}
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.didWakeNotification)){_ in day=Date()}
    }
    var timerPanel:some View {
        let totals=FocusToday(store.book,day)
        return GeometryReader{geo in
            let size:CGFloat=max(220,min(geo.size.height-320,geo.size.width-100,immersive ? 430:390))
            VStack(spacing:0){
                if !immersive {header}
                else {Text("静  观").font(.folio(17)).tracking(6).foregroundStyle(color).padding(.top,18)}
                Spacer(minLength:12)
                subjectWithHint
                Spacer(minLength:18)
                liveDial(size)
                Spacer(minLength:24)
                controls
                Button{page=1}label:{
                    TimelineView(.periodic(from:.now,by:1)){ctx in
                        Text(totals.label(run,ctx.date)).font(.system(size:16)).monospacedDigit()
                    }
                }.buttonStyle(.plain).foregroundStyle(.secondary).disabled(immersive).padding(.top,6)
                Spacer(minLength:22)
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }.background{
            if immersive {theme.rail(.dark).overlay(alignment:.bottomTrailing){ThemeArt(palette:theme).opacity(0.13)}.ignoresSafeArea()}
            else {Color(nsColor:.textBackgroundColor)}
        }.onAppear{day=Date()}
        .onReceive(NotificationCenter.default.publisher(for:.NSCalendarDayChanged)){_ in day=Date()}
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for:NSWorkspace.didWakeNotification)){_ in day=Date()}
    }
    private func dial(_ now:Date,_ size:CGFloat)->some View {
        let elapsed=run?.elapsed(now) ?? 0
        let limit=run?.limit ?? (current == .up ? 0:min(720,max(1,length.wrappedValue))*60)
        let ratio=limit>0 ? elapsed/Double(limit):elapsed.truncatingRemainder(dividingBy:3600)/3600
        let remaining=limit==0 ? Int(elapsed):Int(ceil(max(0,Double(limit)-elapsed)))
        return PomodoroDial(remaining:remaining,ratio:ratio,size:size,color:color,paused:run != nil && run?.since==nil)
    }
}

struct PomodoroDial:View {
    let remaining:Int
    let ratio:Double
    let size:CGFloat
    let color:Color
    let paused:Bool
    var body:some View {
        ZStack{
            Circle().stroke(Color.primary.opacity(0.065),lineWidth:size<230 ? 3:6)
            Circle().trim(from:0,to:CGFloat(ratio)).stroke(color,style:StrokeStyle(lineWidth:size<230 ? 3:6,lineCap:.round)).rotationEffect(.degrees(-90))
            Text(minuteDial(remaining)).font(.system(size:size*0.208,weight:.regular)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.55).frame(width:size*0.85)
            if paused {Text("已暂停").foregroundStyle(.secondary).offset(y:size*0.19)}
        }.frame(width:size,height:size).contentShape(Circle())
    }
}
