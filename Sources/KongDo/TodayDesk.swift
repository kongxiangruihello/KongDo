import SwiftUI

struct TodayHours:Equatable {
    var first=8
    var last=18
    var lunch=true
    func windows(_ date:Date)->[DateInterval] {
        let day=Civil.cal.startOfDay(for:date)
        func hour(_ h:Int)->Date {
            h==24 ? Civil.plus(day,1):Civil.cal.date(bySettingHour:h,minute:0,second:0,of:day) ?? day
        }
        let ranges=lunch ? [(first,min(12,last)),(max(13,first),last)]:[(first,last)]
        return ranges.compactMap{a,b in
            guard a<b,hour(a)<hour(b) else{return nil}
            return DateInterval(start:hour(a),end:hour(b))
        }
    }
}
struct TodayAgendaSnapshot {
    let agenda:[Todo]
    var clashes=Set<UUID>()
    var gaps=[DateInterval]()
    var available:Int {gaps.reduce(0){$0+Int($1.duration/60)}}
    let current:Todo?
    let next:Todo?
    init(_ data:Archive,now:Date,hours:TodayHours){
        let day=Civil.cal.startOfDay(for:now)
        var entries=[Todo]()
        let tomorrow=Civil.plus(day,1)
        for t in data.items where !t.trashed && t.completed==nil {
            if t.timed,let end=t.due,end>day,let start=t.blockStart,start<tomorrow {entries.append(t)}
            for b in t.work where !b.done && b.start<tomorrow && b.end>day {entries.append(b.display(t))}
        }
        entries.sort{($0.blockStart ?? day)<($1.blockStart ?? day)}
        agenda=entries
        current=entries.first{$0.blockStart!<=now && $0.due!>now}
        next=entries.first{$0.blockStart!>now}
        clashes=Self.conflicts(entries,now:now)
        let start=Date(timeIntervalSince1970:ceil(now.timeIntervalSince1970/60)*60)
        for range in hours.windows(now) {
            var cursor=max(start,range.start)
            for row in entries {
                let edge=min(row.blockStart!,range.end)
                if edge.timeIntervalSince(cursor)>=60 {gaps.append(DateInterval(start:cursor,end:edge))}
                cursor=max(cursor,row.due!)
                if cursor>=range.end {break}
            }
            if range.end.timeIntervalSince(cursor)>=60 {gaps.append(DateInterval(start:cursor,end:range.end))}
        }
    }
    static func conflicts(_ entries:[Todo],now:Date)->Set<UUID>{
        var clashes=Set<UUID>()
        var longest:Todo?
        for row in entries where row.completed==nil && row.due!>now {
            if let old=longest,old.due!>row.blockStart! {
                clashes.insert(old.id);clashes.insert(row.id)
            }
            if row.due! > (longest?.due ?? .distantPast){longest=row}
        }
        return clashes
    }
    static func clock(_ d:Date)->String {
        let c=Civil.cal
        return String(format:"%02d:%02d",c.component(.hour,from:d),c.component(.minute,from:d))
    }
    static func label(_ gap:DateInterval)->String {
        clock(gap.start)+"–"+(Civil.cal.isDate(gap.start,inSameDayAs:gap.end) ? clock(gap.end):"24:00")
    }
    static func remaining(_ n:Int)->String {
        n<60 ? "\(n) 分钟":"\(n/60) 小时"+(n%60==0 ? "":" \(n%60) 分")
    }
    static func wrap(_ data:Archive,now:Date)->Set<UUID>{
        let dates=FilterDays(now)
        return Set(data.items.filter{$0.termID==nil && dates.includes($0,"today")}.map(\.id))
    }
}
extension Archive {
    mutating func reserveToday(_ id:UUID,in gap:DateInterval,now:Date,hours:TodayHours)throws->WorkBlock {
        guard let i=items.firstIndex(where:{$0.id==id}),items[i].schedulable else{throw Failure("请选择未定时的普通任务")}
        let row=items[i]
        guard row.openMinutes>0 else{throw Failure("预计用时已全部安排")}
        if let dependency=row.predecessor,items.contains(where:{$0.id==dependency && !$0.trashed && $0.completed==nil}){
            throw Failure("请先完成前置任务")
        }
        let start=max(gap.start,Date(timeIntervalSince1970:ceil(now.timeIntervalSince1970/60)*60))
        guard start<gap.end,TodayAgendaSnapshot(self,now:now,hours:hours).gaps.contains(where:{$0.start<=start && $0.end>=gap.end}) else{throw Failure("空闲时段已变化，请重新选择")}
        guard start >= (row.projectStart ?? .distantPast),start < (row.finalDay.map{Civil.plus($0,1)} ?? .distantFuture) else{throw Failure("超出任务排期范围")}
        let minutes=min(row.openMinutes,Int(gap.end.timeIntervalSince(start)/60))
        guard minutes>0 else{throw Failure("时段不足一分钟")}
        let block=WorkBlock(start:start,minutes:minutes)
        items[i].blocks=row.work+[block]
        return block
    }
}

struct TodayDesk:View {
    @ObservedObject var store:Store
    let now:Date
    @Binding var request:ReplanRequest?
    @AppStorage("todayBegin") private var first=8
    @AppStorage("todayEnd") private var last=18
    @AppStorage("todayLunch") private var lunch=true
    @State private var showAgenda=false
    @State private var target:Date?
    @State private var compact=false
    private var hours:TodayHours {TodayHours(first:first,last:last,lunch:lunch)}
    var body:some View {
        let baseline=TodayAgendaSnapshot(store.data,now:now,hours:hours)
        let boundaries=baseline.agenda.flatMap{[$0.blockStart!,$0.due!]}.filter{$0>now}
        TimelineView(.explicit([now]+Set(boundaries).sorted())){context in
            let time=max(context.date,now)
            content(time==now ? baseline:TodayAgendaSnapshot(store.data,now:time,hours:hours))
        }
    }
    private func content(_ plan:TodayAgendaSnapshot)->some View {
        let pending=TodayAgendaSnapshot.wrap(store.data,now:now)
        return VStack(alignment:.leading,spacing:8){
            HStack(spacing:7){
                Button{showAgenda=true}label:{
                    Label(plan.clashes.isEmpty ? "日程 \(plan.agenda.count)":"\(plan.clashes.count) 项冲突",systemImage:plan.clashes.isEmpty ? "calendar":"exclamationmark.triangle.fill")
                        .foregroundStyle(plan.clashes.isEmpty ? Color.teal:Color.orange)
                }.popover(isPresented:$showAgenda){agenda(plan)}
                Spacer()
                Button("收尾"){request=ReplanRequest(ids:pending,wrapUp:true)}
                    .disabled(pending.isEmpty).help("整理今天到期的未完成任务，默认改至明天")
                Button{compact.toggle()}label:{Image(systemName:compact ? "chevron.down":"chevron.up")}.help("展开或收起今日安排")
            }.font(.callout.weight(.medium))
            if !compact {
                if let row=plan.current {event(row,active:true)}
                if let row=plan.next {event(row,active:false)}
                HStack{
                    Text("剩余空闲 "+TodayAgendaSnapshot.remaining(plan.available)).fontWeight(.medium)
                    Spacer()
                    Button("\(String(first)):00–\(String(last)):00"){showAgenda=true}.foregroundStyle(.secondary).help("设置统计范围与午休")
                }.font(.caption)
                if !plan.gaps.isEmpty {
                    ScrollView(.horizontal,showsIndicators:false){
                        HStack(spacing:6){ForEach(plan.gaps,id:\.start){gap in slot(gap)}}
                    }.frame(height:30)
                }
            }
        }.buttonStyle(.plain).padding(11)
        .background(Color.teal.opacity(0.07),in:RoundedRectangle(cornerRadius:10))
    }
    private func open(_ row:Todo){
        showAgenda=false;store.calendarTarget=row.id;store.module = .calendar
    }
    private func event(_ row:Todo,active:Bool)->some View {
        let deadline=row.duration==nil
        let time=active || deadline ? row.due!:row.blockStart!
        return Button{open(row)}label:{
            HStack(spacing:6){
                Text(deadline ? "距截止":active ? "进行中":"下一项").font(.caption).foregroundStyle(.secondary)
                Text(row.title).lineLimit(1).fontWeight(.medium)
                Spacer(minLength:0)
                Text(time,style:.timer).monospacedDigit().foregroundStyle(.teal).fixedSize()
            }
        }.help(row.title+" · "+TodayAgendaSnapshot.clock(time)+(deadline ? " 截止":active ? " 结束":" 开始"))
    }
    private func place(_ id:UUID,_ gap:DateInterval)->Bool {
        var data=store.data
        do{
            let block=try data.reserveToday(id,in:gap,now:Date(),hours:hours)
            guard store.commit(data) else{return false}
            store.feedback("已安排 \(block.minutes) 分钟 · ⌥⌘Z 撤销")
            return true
        }catch{store.feedback(error.localizedDescription);return false}
    }
    private var options:[Todo] {
        let dates=FilterDays(now)
        return store.data.items.filter{row in
            row.schedulable && row.openMinutes>0 && (dates.includes(row,"today") || row.due==nil)
        }.sorted(by:Allocation.ordered)
    }
    @ViewBuilder private func slotOptions(_ gap:DateInterval)->some View {
        let choices=options
        if choices.isEmpty {Text("暂无可安排的全天或无日期任务")}
        ForEach(choices){row in
            let amount=min(row.openMinutes,Int(gap.duration/60))
            Button(row.title+" · "+String(amount)+" 分钟"){_ = place(row.id,gap)}
        }
    }
    private func slot(_ gap:DateInterval)->some View {
        Menu {slotOptions(gap)} label:{
            Text(TodayAgendaSnapshot.label(gap)).monospacedDigit().font(.caption)
        }.menuStyle(.borderlessButton).fixedSize().padding(.horizontal,8).padding(.vertical,5)
        .background(Color.teal.opacity(target==gap.start ? 0.32:0.11),in:Capsule())
        .help("拖入全天任务或点击选择 · 按剩余预计用时安排，不更改截止日期")
        .dropDestination(for:String.self){values,_ in
            guard let value=values.first,let id=UUID(uuidString:value) else{return false}
            return place(id,gap)
        } isTargeted:{over in if over {target=gap.start}else if target==gap.start {target=nil}}
    }
    private func timeLabel(_ row:Todo)->String {
        let start=row.blockStart!,end=row.due!
        if row.duration==nil {return TodayAgendaSnapshot.clock(end)+" 截止"}
        let day=Civil.cal.startOfDay(for:now)
        let a=start<day ? "跨日":TodayAgendaSnapshot.clock(start)
        let b=end>=Civil.plus(day,1) ? "次日 "+TodayAgendaSnapshot.clock(end):TodayAgendaSnapshot.clock(end)
        return a+"–"+b
    }
    private func agenda(_ plan:TodayAgendaSnapshot)->some View {
        VStack(alignment:.leading,spacing:12){
            StudyHeading("今日日程","AGENDA")
            if plan.agenda.isEmpty {Text("今天没有定时安排").foregroundStyle(.secondary)}
            else {
                ScrollView{
                    LazyVStack(spacing:10){
                        ForEach(plan.agenda){row in
                            Button{open(row)}label:{
                                HStack{
                                    Text(timeLabel(row)).monospacedDigit()
                                    VStack(alignment:.leading){
                                        Text(row.title).lineLimit(2)
                                        if row.termID != nil {Text("课程 · "+row.classPlace).font(.caption).foregroundStyle(.secondary)}
                                    }
                                    Spacer()
                                    if plan.clashes.contains(row.id){Label("冲突",systemImage:"exclamationmark.triangle.fill").foregroundStyle(.orange)}
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).opacity(row.due!<=now ? 0.55:1)
                        }
                    }
                }.frame(height:min(238,CGFloat(plan.agenda.count)*55))
            }
            Divider()
            Text("空闲统计范围").font(.headline)
            HStack{
                Stepper("从 \(String(first)):00",value:$first,in:0...(last-1))
                Spacer()
                Stepper("至 \(String(last)):00",value:$last,in:(first+1)...24)
            }
            Toggle("扣除午休 12:00–13:00",isOn:$lunch)
            Text("按日历扣除课程、定时任务和未完成时间块。只有截止时刻的任务按日历默认占用前 30 分钟。拖入任务仅添加时间块。").font(.caption).foregroundStyle(.secondary)
        }.padding(18).frame(width:380)
    }
}

func todayDeskChecks() throws {
    let day=Recess.date(20270104)!
    func time(_ h:Int,_ m:Int=0)->Date {day.addingTimeInterval(Double(h*60+m)*60)}
    let now=time(8,30),hours=TodayHours()
    var course=Todo(title:"思想史");course.termID=UUID();course.schedule(time(9),minutes:120)
    var meeting=Todo(title:"会议");meeting.schedule(time(10),minutes:90)
    var crossing=Todo(title:"跨夜");crossing.schedule(time(-1),minutes:90)
    var report=Todo(title:"报告",due:day,lead:15,estimate:210)
    report.blocks=[WorkBlock(start:time(11,30),minutes:30),WorkBlock(start:time(14),minutes:120,done:true)]
    var closed=Todo(title:"已完成");closed.schedule(time(13),minutes:90);closed.completed=now
    var db=Archive(items:[course,meeting,crossing,report,closed])
    let plan=TodayAgendaSnapshot(db,now:now,hours:hours)
    precondition(plan.agenda.count==4 && plan.next==course && plan.current==nil)
    precondition(plan.clashes==[course.id,meeting.id] && plan.available==330)
    precondition(plan.gaps.count==2 && plan.gaps[0].start==now && plan.gaps[1].start==time(13))
    let live=TodayAgendaSnapshot(db,now:time(9),hours:hours)
    precondition(live.current==course && live.next==meeting)
    precondition(TodayAgendaSnapshot(db,now:time(18),hours:hours).gaps.isEmpty)
    precondition(TodayAgendaSnapshot(db,now:time(13,0).addingTimeInterval(1),hours:hours).available==299)
    precondition(TodayAgendaSnapshot.wrap(db,now:now)==[meeting.id,report.id,crossing.id])
    let block=try db.reserveToday(report.id,in:plan.gaps[0],now:now,hours:hours)
    precondition(block.minutes==30 && db.items[3].due==day && db.items[3].lead==15 && db.items[3].openMinutes==30)
    precondition((try? db.reserveToday(report.id,in:plan.gaps[0],now:now,hours:hours))==nil)
    precondition((try? db.reserveToday(course.id,in:plan.gaps[1],now:now,hours:hours))==nil)
    db.items[3].predecessor=meeting.id
    precondition((try? db.reserveToday(report.id,in:plan.gaps[1],now:now,hours:hours))==nil)
    let evening=TodayHours(first:17,last:24,lunch:false)
    precondition(TodayAgendaSnapshot(db,now:time(20),hours:evening).available==240)
    print("Today desk checks passed: classes, clashes, lunch, midnight, stale drops, dependencies, duration and wrap-up")
}
