import SwiftUI
import UserNotifications

struct CountdownState:Codable,Equatable {
    var name=""
    var length=1500
    var paused:Int?
    var finish:Date?
    var started:Bool {finish != nil || paused != nil}
    func remaining(_ now:Date)->Int{
        if let finish {return max(0,Int(ceil(finish.timeIntervalSince(now))))}
        return paused ?? length
    }
    mutating func start(_ seconds:Int,title:String,now:Date){
        guard seconds>0 else{return}
        name=title;length=seconds;paused=nil;finish=now.addingTimeInterval(Double(seconds))
    }
    mutating func toggle(_ now:Date){
        let n=remaining(now)
        guard n>0 else{return}
        if finish != nil {paused=n;finish=nil}
        else {finish=now.addingTimeInterval(Double(n));paused=nil}
    }
    mutating func reset(){finish=nil;paused=nil}
    static func label(_ n:Int)->String {
        let time=String(format:"%02d:%02d:%02d",n/3600%24,n/60%60,n%60)
        return n>=86400 ? "\(n/86400) 天 "+time:time
    }
}
@MainActor final class CountdownClock:ObservableObject {
    static let shared=CountdownClock()
    private let key="KongDo.Countdown"
    @Published private(set) var run=CountdownState()
    @Published var issue=""
    private var job:Task<Void,Never>?
    private init(){
        if let data=UserDefaults.standard.data(forKey:key),let saved=try? JSONDecoder().decode(CountdownState.self,from:data){
            run=saved
        }
    }
    func update(_ value:CountdownState){
        run=value
        UserDefaults.standard.set(try? JSONEncoder().encode(value),forKey:key)
        schedule()
    }
    func schedule(){
        let center=UNUserNotificationCenter.current()
        let prior=job
        prior?.cancel()
        issue=""
        job=Task{
            await prior?.value
            guard !Task.isCancelled else{return}
            center.removePendingNotificationRequests(withIdentifiers:[key])
            guard let finish=run.finish,finish>Date() else{return}
            do {
                let granted=try await center.requestAuthorization(options:[.alert,.sound])
                try Task.checkCancellation()
                guard granted else {issue="倒计时仍在运行。请在系统设置中允许通知，以便收到结束提醒。";return}
                let message=UNMutableNotificationContent()
                message.title="KongDo · 倒计时结束"
                message.body=run.name.isEmpty || UserDefaults.standard.bool(forKey:"quietTitles") ? "设定的时间已到。":run.name
                message.sound = .default
                let trigger=UNTimeIntervalNotificationTrigger(timeInterval:max(1,finish.timeIntervalSinceNow),repeats:false)
                try await center.add(UNNotificationRequest(identifier:key,content:message,trigger:trigger))
            } catch is CancellationError {} catch {if !Task.isCancelled {issue="未能设置通知 · "+error.localizedDescription}}
        }
    }
}
struct CountdownDesk:View {
    @ObservedObject var store:Store
    @ObservedObject private var clock=CountdownClock.shared
    @State private var title=""
    @State private var target=Civil.plus(Date(),1)
    @State private var seconds=1500
    @State private var until=false
    @State private var manage=false
    private func component(_ unit:Int,_ maxValue:Int)->Binding<Int>{
        Binding(get:{seconds/unit%(maxValue+1)},set:{value in
            let old=seconds/unit%(maxValue+1)
            seconds+=(value-old)*unit
        })
    }
    private func field(_ name:String,_ unit:Int,_ limit:Int)->some View {
        Picker(name,selection:component(unit,limit)){
            ForEach(0...limit,id:\.self){i in Text(String(format:"%02d",i)).tag(i)}
        }.fixedSize()
    }
    private var controls:some View {
        VStack(spacing:16){
            TextField("计时名称，例如课堂讨论",text:$title).frame(maxWidth:350)
            Picker("方式",selection:$until){
                Text("按时长").tag(false);Text("指定结束时间").tag(true)
            }.labelsHidden().pickerStyle(.segmented).frame(width:260)
            if until {
                DatePicker("结束时间",selection:$target,displayedComponents:[.date,.hourAndMinute]).fixedSize()
            } else {
                HStack{field("时",3600,99);field("分",60,59);field("秒",1,59)}
                HStack{
                    ForEach([5,10,15,25,45,90],id:\.self){n in
                        Button("\(n) 分"){seconds=n*60}
                    }
                }
            }
            Button("开始倒计时",systemImage:"play.fill"){
                let now=Date()
                var value=CountdownState()
                let length=until ? Int(ceil(target.timeIntervalSince(now))):seconds
                guard length>0 else{clock.issue="请选择未来的时间或设置大于零的时长。";return}
                value.start(length,title:title,now:now)
                if until {value.finish=target}
                clock.update(value)
            }.buttonStyle(.borderedProminent).controlSize(.large).disabled(!until && seconds==0)
        }
    }
    private func dial(_ now:Date)->some View{
        let run=clock.run
        let remaining=run.started ? run.remaining(now):until ? max(0,Int(ceil(target.timeIntervalSince(now)))):seconds
        return VStack(spacing:18){
            Text(run.started ? (run.name.isEmpty ? "倒计时":run.name):"设置倒计时").font(.folio(25)).lineLimit(2)
            Text(CountdownState.label(remaining)).font(.system(size:66,weight:.light,design:.rounded)).monospacedDigit()
                .minimumScaleFactor(0.42).lineLimit(1).foregroundStyle(remaining==0 && run.started ? Color.orange:Color.accentColor)
            if run.started {
                ProgressView(value:min(1,max(0,1-Double(remaining)/Double(max(1,run.length))))).frame(maxWidth:360)
                if remaining==0 {Label("时间到",systemImage:"bell.fill").font(.title2)}
                else if let finish=run.finish {Text("结束于 "+finish.formatted(date:.abbreviated,time:.standard))}
                else {Text("已暂停")}
                HStack(spacing:18){
                    Button("重置"){
                        var value=run;value.reset()
                        title=run.name;seconds=min(run.length,359999);until=false;clock.update(value)
                    }
                    Button(remaining==0 ? "再来一次":run.finish==nil ? "继续":"暂停"){
                        var value=run
                        if remaining==0 {value.start(run.length,title:run.name,now:Date())}
                        else {value.toggle(Date())}
                        clock.update(value)
                    }.buttonStyle(.borderedProminent)
                }.controlSize(.large)
            }
        }
    }
    var body:some View {
        VStack(spacing:0){
            HStack{StudyHeading("倒计时","COUNTDOWN");Spacer();Button("管理倒数纪念日"){manage=true}}.studyHeader()
            Divider()
            HStack(alignment:.top,spacing:20){
                VStack(spacing:22){
                    Spacer()
                    TimelineView(.periodic(from:.now,by:1)){tick in dial(tick.date)}
                    if !clock.run.started {controls}
                    if !clock.issue.isEmpty {Text(clock.issue).foregroundStyle(.orange)}
                    Spacer()
                    Text("计时保存在本机，切换页面后继续运行。结束提醒需要系统通知权限。").font(.caption).foregroundStyle(.secondary)
                }.padding(16).studyPanel()
                VStack(alignment:.leading,spacing:12){
                    Text("倒数纪念日").font(.folio(20))
                    if store.data.specialDays.isEmpty {
                        Text("添加开学日、交稿日或纪念日，可设置每年重复和首页置顶。").foregroundStyle(.secondary)
                        Button("添加纪念日"){manage=true}
                    } else {
                        TimelineView(.everyMinute){tick in
                            ScrollView{
                                ForEach(store.data.specialDays.sorted{$0.occurrence(tick.date)<$1.occurrence(tick.date)}){day in
                                    Button{manage=true}label:{
                                        VStack(alignment:.leading,spacing:6){
                                            Text(day.name).font(.headline).lineLimit(2)
                                            Text(dayTitle(day.occurrence(tick.date))).foregroundStyle(.secondary)
                                            Text(day.distance(tick.date)).font(.title3).foregroundStyle(Color.accentColor)
                                        }.frame(maxWidth:.infinity,alignment:.leading).padding(12)
                                    }.buttonStyle(.plain)
                                    Divider()
                                }
                            }
                        }
                    }
                    Spacer()
                }.frame(width:220).padding(18).studySurface()
            }.padding(22)
        }.sheet(isPresented:$manage){DayManager(store:store){manage=false}.frame(width:400,height:500)}
    }
}
