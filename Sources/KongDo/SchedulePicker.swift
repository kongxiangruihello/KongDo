import SwiftUI

struct ScheduleButton:View {
    @Binding var item:Todo
    @State private var open=false
    var body:some View {
        let now=Date()
        let late=item.completed==nil && (item.due.map{$0<(item.timed ? now:Civil.cal.startOfDay(for:now))} ?? false)
        return Button{open=true}label:{
            HStack(spacing:8){
                Image(systemName:"calendar")
                VStack(alignment:.leading,spacing:3){
                    Text(summary(now)).font(.body.weight(.medium)).lineLimit(2)
                    if item.repeatingSchedule || item.lead != nil {
                        Text([item.repeatingSchedule ? item.repeatName:nil,item.lead != nil ? item.reminderName:nil].compactMap{$0}.joined(separator:" · ")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if item.repeatingSchedule {Image(systemName:"repeat")}
                if item.lead != nil {Image(systemName:"bell")}
                Image(systemName:"chevron.down").font(.caption)
            }.foregroundStyle(late ? Color.red:Color.accentColor).padding(10)
                .background((late ? Color.red:Color.accentColor).opacity(0.07),in:RoundedRectangle(cornerRadius:10))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help("设置日期、时间段、提醒与重复")
        .popover(isPresented:$open){
            SchedulePicker(task:item){result in
                var changed=item
                changed.applySchedule(result)
                item=changed
                open=false
            }
        }
    }
    func summary(_ now:Date)->String {
        guard let due=item.due else{return "设置日期与时间"}
        let days=Civil.cal.dateComponents([.day],from:Civil.cal.startOfDay(for:due),to:Civil.cal.startOfDay(for:now)).day ?? 0
        var label=due.formatted(date:.abbreviated,time:item.timed ? .shortened:.omitted)
        if item.timed,item.duration != nil,let start=item.blockStart {
            let same=Civil.cal.isDate(start,inSameDayAs:due)
            label=start.formatted(date:.abbreviated,time:.shortened)+" – "+due.formatted(date:same ? .omitted:.abbreviated,time:.shortened)
        }
        if item.completed==nil && days>0 {label+="，延期 \(days) 天"}
        return label
    }
}

struct SchedulePicker:View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var alerts=Alerts.shared
    @State private var draft:ScheduleDraft
    @State private var month:Date
    @State private var page=0
    @State private var picked=Set<Int>()
    @State private var beforeCount:ScheduleDraft?
    let save:(Todo)->Void
    init(task:Todo,save:@escaping (Todo)->Void){
        let d=ScheduleDraft(task)
        _draft=State(initialValue:d)
        _month=State(initialValue:ReviewPeriod.month.start(d.active))
        self.save=save
    }
    private var editable:Bool {draft.value.completed==nil && draft.value.termID==nil}
    var body:some View {
        VStack(spacing:0){
            if page==0 {main}
            else {
                HStack{
                    Button{
                        if page==4,let old=beforeCount {draft=old}
                        page=page>2 ? 2:0
                    }label:{Image(systemName:"chevron.left");Text("返回")}
                    Spacer()
                    Text(["日期","提醒","重复","指定日期","按次数重复"][page]).font(.headline)
                }.padding()
                Divider()
                ScrollView{
                    VStack(alignment:.leading,spacing:10){
                        switch page {
                        case 1: reminders
                        case 3: dateChoices
                        case 4: RepeatCountForm(draft:$draft)
                        default: rules
                        }
                    }.padding(15)
                }
            }
            Divider()
            HStack{
                Button("清除日期"){
                    var t=draft.value;t.clearSchedule();save(t)
                }.buttonStyle(.plain).foregroundStyle(.secondary)
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                if page>2 {
                    Button("应用并返回"){
                        if page==3 {draft.setDates(picked)}
                        follow();page=0
                    }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).disabled(page==3 && picked.isEmpty)
                } else {
                    Button("确定"){save(draft.result)}.keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent).disabled(draft.problem != nil)
                }
            }.padding(12)
        }.frame(width:332,height:550).tint(.blue)
    }
    private var main:some View {
        ScrollView{
            VStack(spacing:10){
                Picker("排期方式",selection:Binding(get:{draft.range},set:{draft.setRange($0);follow()})){
                    Text("日期").tag(false)
                    Text("时间段").tag(true)
                }.pickerStyle(.segmented).labelsHidden()
                HStack(spacing:0){
                    quick("sun.max","今天",0)
                    quick("sunrise","明天",1)
                    quick("7.square","七天后",7)
                    quick("moon","今晚 20:00",0,night:true)
                    quick("arrow.right.square","原日期顺延一天",1,shift:true)
                }
                if draft.range {
                    HStack(spacing:8){
                        endpoint(false)
                        Image(systemName:"arrow.right").foregroundStyle(.secondary)
                        endpoint(true)
                    }
                }
                ScheduleMonth(month:$month,selected:draft.active,first:draft.range ? draft.start:nil,last:draft.range ? draft.end:nil){day in
                    draft.select(day)
                    month=ReviewPeriod.month.start(day)
                }
                Divider()
                Group{
                if draft.range {
                    HStack{
                        DatePicker("开始",selection:$draft.start,displayedComponents:.hourAndMinute)
                        Spacer()
                        DatePicker("结束",selection:$draft.end,displayedComponents:.hourAndMinute)
                    }.fixedSize(horizontal:false,vertical:true)
                    if draft.minutes>0 {Text("共 \(draft.minutes) 分钟").font(.caption).foregroundStyle(.secondary)}
                } else {
                    HStack{
                        Toggle(isOn:$draft.clock){Label("时间",systemImage:"clock")}.toggleStyle(.switch).controlSize(.small)
                        Spacer()
                        if draft.clock {DatePicker("截止时间",selection:$draft.end,displayedComponents:.hourAndMinute).labelsHidden()}
                        else {Text("全天").foregroundStyle(.secondary)}
                    }.frame(minHeight:26)
                }
                if editable {
                    line("alarm","提醒",draft.result.reminderName,1)
                    line("repeat","重复",draft.value.repeatName,2)
                    if draft.value.followingDays != nil || draft.value.occurrencesLeft != nil {
                        Text(draft.value.lead==nil ? "提醒已关闭，可点「提醒」开启。":"后续提醒独立安排，无需先完成本次。").font(.caption).foregroundStyle(.secondary)
                    }
                    if let date=draft.result.nextDisplayedAlarm {
                        Text("提醒于 "+date.formatted(date:.abbreviated,time:.shortened)+(date<Date() ? "（已过）":"")).font(.caption).foregroundStyle(date<Date() ? Color.orange:.secondary)
                    }
                    if !alerts.issue.isEmpty {Text(alerts.issue).font(.caption).foregroundStyle(.orange)}
                } else if draft.value.termID != nil {Text("课程按教学周独立排期。").font(.caption)}
                if let issue=draft.problem {Text(issue).foregroundStyle(.red).font(.caption)}
                }
            }.padding(14)
        }
    }
    private func follow(){month=ReviewPeriod.month.start(draft.active)}
    private func endpoint(_ end:Bool)->some View {
        Button{draft.editingEnd=end;follow()}label:{
            Text(dayTitle(Habit.key(end ? draft.end:draft.start))).monospacedDigit().frame(maxWidth:.infinity).padding(.vertical,5)
                .background(Color.blue.opacity(draft.editingEnd==end ? 0.14:0.03),in:RoundedRectangle(cornerRadius:6))
        }.buttonStyle(.plain).foregroundStyle(draft.editingEnd==end ? Color.blue:.secondary).help(end ? "选择结束日期":"选择开始日期")
    }
    private func quick(_ symbol:String,_ title:String,_ offset:Int,night:Bool=false,shift:Bool=false)->some View {
        Button{
            draft.editingEnd=false
            if night {
                let tonight=Civil.cal.date(bySettingHour:20,minute:0,second:0,of:Date()) ?? Date()
                if draft.range {
                    let length=max(60,draft.end.timeIntervalSince(draft.start))
                    draft.start=tonight;draft.end=tonight.addingTimeInterval(length)
                } else {draft.clock=true;draft.end=tonight}
            } else {draft.select(Civil.plus(shift ? draft.active:Date(),offset))}
            follow()
        }label:{Image(systemName:symbol).font(.system(size:19)).frame(maxWidth:.infinity,minHeight:32).contentShape(Rectangle())}
        .buttonStyle(.plain).foregroundStyle(.secondary).help(title).accessibilityLabel(title)
    }
    private func line(_ symbol:String,_ title:String,_ value:String,_ destination:Int)->some View {
        HStack(spacing:6){
            Button{
                if destination==3 {
                    picked=draft.value.followingDays != nil || draft.original.due != nil ? draft.selectedDays:[]
                    month=ReviewPeriod.month.start(draft.end)
                } else if destination==4 {
                    beforeCount=draft
                    draft.limit(draft.value.occurrencesLeft ?? 3)
                }
                page=destination
            }label:{
                HStack{
                    Label(title,systemImage:symbol)
                    Spacer()
                    Text(value).lineLimit(1).foregroundStyle(.secondary)
                    Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
                }.contentShape(Rectangle()).frame(minHeight:28)
            }
            if destination==2 && draft.value.repeatingSchedule {
                Button{draft.rule(nil)}label:{Image(systemName:"xmark.circle.fill")}.help("取消重复")
            }
        }.buttonStyle(.plain)
    }
    private func choice(_ title:String,_ selected:Bool,_ action:@escaping ()->Void)->some View {
        Button(action:action){
            HStack{
                Text(title)
                Spacer()
                if selected {Image(systemName:"checkmark")}
            }.padding(.horizontal,8).frame(height:31).background(Color.blue.opacity(selected ? 0.09:0),in:RoundedRectangle(cornerRadius:7)).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(selected ? Color.blue:.primary)
    }
    private var reminders:some View {
        Group{
            choice("不提醒",draft.value.lead==nil){draft.value.lead=nil;draft.value.remindAtStart=nil;page=0}
            if draft.range {
                choice("开始时",draft.value.remindAtStart==true && draft.value.lead==0){draft.value.lead=0;draft.value.remindAtStart=true;page=0}
            }
            ForEach([0,5,10,15,30,60,120,1440],id:\.self){n in
                let zero=draft.result.timed ? "截止时":String(format:"当天 %02d:00",Todo.wholeHour)
                let title=n==0 ? zero:n==1440 ? "提前一天":"提前 \(n) 分钟"
                choice(title,draft.value.lead==n && draft.value.remindAtStart != true){
                    draft.value.lead=n;draft.value.remindAtStart=nil;page=0
                }
            }
            Text("提前提醒以截止时间为基准。").font(.caption).foregroundStyle(.secondary)
        }
    }
    private var dateChoices:some View {
        VStack(alignment:.leading,spacing:12){
            HStack{
                Text("已选 \(picked.count) 天").font(.headline)
                Spacer()
                Button("清空"){picked.removeAll()}.disabled(picked.isEmpty)
            }
            ScheduleMonth(month:$month,selected:draft.end,first:nil,last:nil,marks:picked){date in
                let k=Habit.key(date)
                if !picked.insert(k).inserted {picked.remove(k)}
                month=ReviewPeriod.month.start(date)
            }
            Text("可跨月多选，重复点击取消。按截止日期排序，首日作为当前任务。各次共用同一时间和提醒设置。")
                .font(.caption).foregroundStyle(.secondary)
            if !picked.isEmpty {
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:6){
                    ForEach(picked.sorted(),id:\.self){key in
                        Button{picked.remove(key)}label:{
                            HStack{
                                Text(dayTitle(key)).monospacedDigit()
                                Image(systemName:"xmark").font(.caption2)
                            }.padding(6).frame(maxWidth:.infinity).background(.blue.opacity(0.09),in:Capsule())
                        }.buttonStyle(.plain).foregroundStyle(.blue)
                    }
                }
            }
        }
    }
    private var rules:some View {
        let d=draft.end
        let day=Civil.cal.component(.day,from:d)
        let m=Civil.cal.component(.month,from:d)
        let weekday=Habit.labels[Habit.weekday(d)-1]
        return Group{
            VStack(spacing:6){
                line("number.circle","按次数重复",draft.value.occurrencesLeft.map{"共 \($0) 次"} ?? "",4)
                line("calendar.badge.plus","指定日期",draft.value.followingDays.map{"\($0.count+1) 天"} ?? "",3)
                Divider()
                choice("不重复",!draft.value.repeatingSchedule){draft.rule(nil);page=0}
            }
            repeatChoice("每天",.daily)
            repeatChoice("每周（周\(weekday)）",.weekly)
            repeatChoice("每月（\(day) 日）",.monthly)
            repeatChoice("每年（\(m) 月 \(day) 日）",.yearly)
            Divider()
            repeatChoice("工作日（周一至周五）",.weekdays)
            DisclosureGroup("节假日"){
                festival("元旦",1,1,false)
                festival("春节",1,1,true)
                festival("劳动节",5,1,false)
                festival("端午节",5,5,true)
                festival("中秋节",8,15,true)
                festival("国庆节",10,1,false)
            }.padding(.horizontal,8)
            choice("农历重复 · 每年",draft.value.extraRule == .lunar){draft.rule(nil,extra:.lunar)}
            choice("艾宾浩斯记忆法",draft.value.extraRule == .review){draft.rule(nil,extra:.review)}
            Group{
            if draft.value.extraRule == .review {Text("首次之后第 1、2、4、7、15、30 天复习。").font(.caption)}
            if draft.value.extraRule == .lunar {Text("按截止日的农历月日重复，采用非闰月，小月取月末。").font(.caption)}
            Divider()
            advanced
            }
        }
    }
    private func repeatChoice(_ title:String,_ rule:Cycle)->some View {
        choice(title,draft.value.cycle==rule && draft.value.occurrencesLeft==nil){draft.rule(rule);page=0}
    }
    private func festival(_ title:String,_ m:Int,_ d:Int,_ lunar:Bool)->some View {
        choice(title,false){draft.festival(m,d,lunar:lunar);follow();page=0}
    }
    private var advanced:some View {
        VStack(alignment:.leading,spacing:12){
            Text("自定义").font(.headline)
            Picker("周期",selection:Binding(get:{draft.value.cycle},set:{draft.rule($0)})){
                Text("选择周期").tag(nil as Cycle?)
                ForEach(Cycle.allCases,id:\.self){rule in Text(rule.rawValue).tag(Optional(rule))}
            }
            if draft.value.cycle != nil {
                Stepper("间隔 \(draft.value.interval ?? 1) 个周期",value:Binding(get:{draft.value.interval ?? 1},set:{draft.value.interval=$0}),in:1...99)
                if draft.value.cycle == .monthly {
                    Toggle("每月最后一个工作日（周一至五）",isOn:Binding(get:{draft.value.lastWeekday==true},set:{draft.value.lastWeekday=$0}))
                }
            }
            if draft.value.repeatingSchedule && draft.value.followingDays==nil {
                Toggle("跳过已错过的周期",isOn:Binding(get:{draft.value.skipMissed==true},set:{draft.value.skipMissed=$0}))
                Toggle("设置重复结束日期",isOn:Binding(get:{draft.value.until != nil},set:{if $0 {draft.value.occurrencesLeft=nil};draft.value.until=$0 ? Civil.plus(draft.end,30):nil}))
                if let end=Binding($draft.value.until) {DatePicker("重复至",selection:end,in:draft.end...,displayedComponents:.date)}
                Text("完成后按规则生成下一次。").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct RepeatCountForm:View {
    @Binding var draft:ScheduleDraft
    private var count:Binding<Int> {
        Binding(get:{draft.value.occurrencesLeft ?? 3},set:{draft.limit($0)})
    }
    private var rule:Binding<String>{
        Binding(get:{draft.value.cycle?.rawValue ?? ExtraRule.lunar.rawValue},set:{name in
            let total=count.wrappedValue
            if let cycle=Cycle(rawValue:name){draft.rule(cycle)}
            else {draft.rule(nil,extra:.lunar)}
            draft.value.occurrencesLeft=total
        })
    }
    var body:some View {
        VStack(alignment:.leading,spacing:15){
            Picker("重复周期",selection:rule){
                ForEach(Cycle.allCases,id:\.self){cycle in Text(cycle.rawValue).tag(cycle.rawValue)}
                Text("每年农历").tag(ExtraRule.lunar.rawValue)
            }
            if draft.value.cycle != nil {
                Stepper("间隔 \(draft.value.interval ?? 1) 个周期",value:Binding(get:{draft.value.interval ?? 1},set:{draft.value.interval=$0}),in:1...99)
            }
            Divider()
            HStack{
                Text("总次数").font(.headline)
                Spacer()
                TextField("次数",value:count,format:.number).frame(width:58).multilineTextAlignment(.center)
                Stepper("次数",value:count,in:1...999).labelsHidden()
            }
            HStack{
                ForEach([3,5,7,10,12],id:\.self){n in
                    Button("\(n)"){draft.limit(n)}.frame(maxWidth:.infinity)
                }
            }
            Text("包含当前这一次，最多 999 次。选择次数后不再按结束日期截止。").font(.caption).foregroundStyle(.secondary)
            Toggle("跳过已错过的周期",isOn:Binding(get:{draft.value.skipMissed==true},set:{draft.value.skipMissed=$0}))
            if draft.value.skipMissed==true {Text("跳过的日期也会占用次数。").font(.caption).foregroundStyle(.secondary)}
            Divider()
            Text("近期排期").font(.headline)
            ForEach(Array(draft.result.previewSlots().enumerated()),id:\.offset){i,date in
                HStack{
                    Text("第 \(i+1) 次").foregroundStyle(.secondary)
                    Spacer()
                    Text(date.formatted(date:.abbreviated,time:draft.result.timed ? .shortened:.omitted))
                }
            }
        }
    }
}
