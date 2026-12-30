import SwiftUI

struct ClockBadge:View {
    @ObservedObject var store:Store
    var body:some View {
        if let run=store.data.focus?.active {
            TimelineView(.periodic(from:.now,by:1)){context in
                Text((run.since==nil ? "Ⅱ ":run.kind.rest ? "休 ":"")+run.display(context.date)).monospacedDigit()
            }
        } else {Image(systemName:"checkmark.circle")}
    }
}

struct FocusRoom:View {
    @ObservedObject var store:Store
    @State private var page=0
    @State private var kind=ClockKind.tomato
    @Binding var immersive:Bool
    @State private var confirm=false
    @AppStorage("focusWork") private var work=25
    @AppStorage("focusCountdown") private var countdown=45
    @AppStorage("focusSmall") private var small=5
    @AppStorage("focusLarge") private var large=15
    @AppStorage("appearance") private var appearance=0
    var run:FocusRun? {store.book.active}
    var current:ClockKind {run?.kind ?? kind}
    var habitLinks:[Habit]{(store.data.habits ?? []).filter{$0.byFocus && !$0.archived && $0.scheduled(Date())}}
    var tasks:[Todo]{store.data.items.filter{!$0.trashed && $0.completed==nil}}
    var color:Color {immersive ? Color(red:0.82,green:0.76,blue:0.59):current.rest ? .indigo:.teal}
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
            if !immersive {
                HStack {
                    StudyHeading("专注","FOCUS")
                    Spacer()
                    Picker("视图",selection:$page){
                        Text("计时").tag(0)
                        Text("历史与统计").tag(1)
                    }.labelsHidden().pickerStyle(.segmented).frame(width:230)
                    Spacer()
                    Button("沉浸专注",systemImage:"arrow.up.left.and.arrow.down.right"){enter()}.disabled(page != 0)
                }.padding()
                Divider()
            }
            if page==1 {FocusReview(store:store)}
            else {timerPanel}
        }.frame(minWidth:800,minHeight:640)
        .tint(color).preferredColorScheme(immersive ? .dark:appearance==0 ? nil:appearance==1 ? .light:.dark)
        .onAppear{
            if let run {kind=run.kind}
            if store.focusLink==nil,let id=store.book.linked,(tasks.contains(where:{$0.id==id}) || habitLinks.contains(where:{$0.id==id})) {store.focusLink=id}
        }
        .onChange(of:store.book.next,initial:true){if let next=store.book.next {kind=next}}
        .onChange(of:store.focusRequest,initial:true){
            if let id=store.focusRequest {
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
    var timerPanel:some View {
        VStack(spacing:18){
            Spacer(minLength:8)
            if !immersive {
                Picker("模式",selection:$kind){
                    ForEach(ClockKind.allCases,id:\.self){k in Text(k.rawValue).tag(k)}
                }.labelsHidden().pickerStyle(.segmented).frame(width:520).disabled(run != nil)
                if run==nil && !current.rest {
                    Picker("关联任务或习惯",selection:$store.focusLink){
                        Text("自由专注").tag(nil as UUID?)
                        ForEach(habitLinks){h in Text("习惯 · "+h.name).tag(Optional(h.id))}
                        ForEach(tasks){t in Text(t.title).tag(Optional(t.id))}
                    }.frame(width:400)
                }
            }
            if immersive {
                Text("静  观").font(.folio(17)).tracking(6).foregroundStyle(color)
            }
            if run != nil || immersive {
                Text(run?.title ?? habitLinks.first{$0.id==store.focusLink}?.name ?? tasks.first{$0.id==store.focusLink}?.title ?? current.rawValue)
                    .font(.folio(23)).lineLimit(2).padding(.horizontal,40)
            }
            TimelineView(.periodic(from:.now,by:1)){ctx in
                dial(ctx.date)
            }
            if run==nil && !immersive && current != .up {
                HStack {
                    Text("时长")
                    TextField("分钟",value:length,format:.number).frame(width:62).multilineTextAlignment(.center)
                    Stepper("分钟",value:length,in:1...720).labelsHidden()
                    Text("分钟")
                    ForEach(current.rest ? [5,10,15]:[25,45,60],id:\.self){n in Button("\(n)"){length.wrappedValue=n}}
                }
            }
            HStack(spacing:14){
                if let run {
                    Button(run.since==nil ? "继续":"暂停"){store.toggleClock()}.buttonStyle(.borderedProminent).keyboardShortcut(.space,modifiers:[])
                    Button(run.kind.rest ? "结束休息":"结束并记录"){store.finishClock()}
                    if !run.kind.rest {Button("放弃"){confirm=true}}
                } else {
                    Button(current.rest ? "开始休息":"开始专注"){
                        store.startClock(kind,length.wrappedValue,store.focusLink)
                    }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    if current.rest {Button("跳过休息"){kind = .tomato}}
                }
                if immersive {Button("退出沉浸"){leave()}.keyboardShortcut(.cancelAction)}
            }.controlSize(.large)
            if !immersive {
                HStack(spacing:7){
                    ForEach(0..<4,id:\.self){i in Circle().fill(i<store.book.streak ? Color.teal:Color.secondary.opacity(0.24)).frame(width:9,height:9)}
                    Text("本组已完成 \(store.book.streak) / 4 轮").foregroundStyle(.secondary)
                }.font(.callout)
            }
            Spacer(minLength:8)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .background{
            if immersive {
                MountainScroll(tint:Color(red:0.055,green:0.18,blue:0.23))
                    .overlay(Color.black.opacity(0.44))
                    .overlay(RadialGradient(colors:[.black.opacity(0.50),.clear],center:.center,startRadius:120,endRadius:500))
                    .ignoresSafeArea()
            } else {RadialGradient(colors:[color.opacity(0.12),.clear],center:.center,startRadius:10,endRadius:450)}
        }
    }
    private func dial(_ now:Date)->some View {
        let elapsed=run?.elapsed(now) ?? 0
        let limit=run?.limit ?? (current == .up ? 0:min(720,max(1,length.wrappedValue))*60)
        let ratio=limit>0 ? elapsed/Double(limit):elapsed.truncatingRemainder(dividingBy:3600)/3600
        let size:CGFloat=immersive ? 360:295
        return ZStack{
            if immersive {Circle().fill(.black.opacity(0.23)).overlay(Circle().stroke(color.opacity(0.36),lineWidth:1)).padding(-9)}
            Circle().stroke(color.opacity(0.13),lineWidth:9)
            Circle().trim(from:0,to:CGFloat(ratio)).stroke(color.gradient,style:StrokeStyle(lineWidth:9,lineCap:.round)).rotationEffect(.degrees(-90))
            ForEach(0..<60,id:\.self){i in
                Capsule().fill(color.opacity(i%5==0 ? 0.65:0.22)).frame(width:1.5,height:i%5==0 ? 9:4)
                    .offset(y:16-size/2).rotationEffect(.degrees(Double(i)*6))
            }
            VStack(spacing:10){
                Text(current.rawValue).font(.headline).foregroundStyle(color)
                Text(run?.display(now) ?? clockText(limit)).font(.system(size:immersive ? 74:54,weight:.light,design:.rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                Text(run==nil ? "准备开始":run?.since==nil ? "已暂停":"计时中").foregroundStyle(.secondary)
            }.frame(width:size*0.81)
        }.frame(width:size,height:size)
    }
}
