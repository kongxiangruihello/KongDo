import SwiftUI

enum CalendarKind:String,CaseIterable {
    case lesson="课程",meeting="会议",block="时间块",task="任务"
    var icon:String {
        switch self {
        case .lesson:return "graduationcap.fill"
        case .meeting:return "person.2.fill"
        case .block:return "square.split.2x1"
        case .task:return "checkmark.circle"
        }
    }
}
extension Todo {
    var calendarKind:CalendarKind {
        if termID != nil {return .lesson}
        if notes.hasPrefix("时间块 · ") && ["✓ ","▣ ","◷ "].contains(where:{title.hasPrefix($0)}) {return .block}
        if tags.contains("会议") || ["开会","会议","组会","例会","研讨会","座谈会","教研会"].contains(where:{title.contains($0)}) {return .meeting}
        return .task
    }
    var calendarTitle:String {calendarKind == .block && title.hasPrefix("◷ ") ? String(title.dropFirst(2)):title}
    func segment(_ day:Date)->String {
        guard let start=blockStart,let finish=due,timed else{return "全天"}
        let next=Civil.plus(day,1)
        let left=start<day ? "接前日":TodayAgendaSnapshot.clock(start)
        let right=finish>next ? "续次日":finish==next ? "24:00":TodayAgendaSnapshot.clock(finish)
        return left+"–"+right
    }
    func cardHelp(_ day:Date)->String {
        var lines=[(projectMark ? "项目里程碑":calendarKind.rawValue)+" · "+title,segment(day)]
        if let start=blockStart,let finish=due,timed,!Civil.cal.isDate(start,inSameDayAs:finish){
            lines.append(start.formatted(date:.abbreviated,time:.shortened)+" – "+finish.formatted(date:.abbreviated,time:.shortened))
        }
        if termID != nil {lines += [classPlace,subject]}
        else if calendarKind != .block {lines.append(String(notes.prefix(120)))}
        return lines.filter{!$0.isEmpty}.joined(separator:"\n")
    }
}
struct CalendarScale {
    let hour:Int
    let snap:Int
    init(_ hour:Int,_ snap:Int){
        self.hour=[48,60,84,108].contains(hour) ? hour:60
        self.snap=[5,15,30].contains(snap) ? snap:15
    }
    var unit:CGFloat {CGFloat(hour)/60}
    func minute(_ y:CGFloat,limit:Int)->Int {
        min(max(0,limit-snap),max(0,Int(y/unit+0.000001)/snap*snap))
    }
    func selection(_ a:CGFloat,_ b:CGFloat,limit:Int)->ClosedRange<Int>{
        let low=minute(min(a,b),limit:limit)
        let high=Int(ceil(max(a,b)/unit/CGFloat(snap)-0.000001))*snap
        return low...min(limit,max(low+snap,high))
    }
    func change(_ delta:CGFloat)->Int {Int((delta/unit/CGFloat(snap)).rounded())*snap}
}
struct CalendarLook:View {
    @AppStorage("calendarHeight") private var height=60
    @AppStorage("calendarFrom") private var first=7
    @AppStorage("calendarDetails") private var details=true
    @AppStorage("calendarHalf") private var half=true
    @AppStorage("calendarWeekend") private var weekend=true
    @AppStorage("calendarLunar") private var lunar=true
    @AppStorage("calendarKinds") private var kinds=true
    var body:some View {
        VStack(alignment:.leading,spacing:13){
            StudyHeading("日历显示","CALENDAR")
            Picker("卡片配色",selection:$kinds){
                Text("日程类型").tag(true);Text("工作分类").tag(false)
            }.pickerStyle(.segmented)
            Text("课程沿用课表颜色。会议按标题关键词或“会议”标签识别，仅影响显示。").font(.caption).foregroundStyle(.secondary)
            Divider()
            Text("日视图和周视图").font(.headline)
            Picker("行高",selection:$height){
                Text("紧凑").tag(48);Text("标准").tag(60);Text("宽松").tag(84);Text("大号").tag(108)
            }.pickerStyle(.segmented)
            Stepper("默认滚动到 "+String(format:"%02d:00",first),value:$first,in:0...23)
            Toggle("显示卡片时间、教室和授课主题",isOn:$details)
            Toggle("显示半小时刻度",isOn:$half)
            Divider()
            Toggle("突出周末",isOn:$weekend)
            Toggle("显示农历和节日",isOn:$lunar)
            Button("恢复默认显示"){
                height=60;first=7;details=true;half=true;weekend=true;lunar=true;kinds=true
            }
        }.padding(20).frame(width:330)
    }
}
struct CalendarDayMenu:View {
    let date:Date
    let rows:[Todo]
    let open:(Todo)->Void
    @State private var showing=false
    var body:some View {
        let timed=rows.filter{$0.timed}
        let conflicts=TodayAgendaSnapshot.conflicts(timed,now:date)
        Button{showing=true}label:{
            HStack(spacing:3){
                if !conflicts.isEmpty {Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)}
                Text("\(rows.count) 项").monospacedDigit()
                Image(systemName:"chevron.down").font(.system(size:8))
            }.font(.caption).padding(.vertical,2).frame(maxWidth:.infinity).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(rows.isEmpty).help("展开当天全部日程")
        .popover(isPresented:$showing){
            VStack(alignment:.leading,spacing:12){
                HStack{
                    Text(date.formatted(.dateTime.month().day().weekday())).font(.folio(19))
                    Spacer()
                    if !conflicts.isEmpty {Text("\(conflicts.count) 项冲突").foregroundStyle(.orange)}
                }
                ScrollView{
                    LazyVStack(spacing:0){
                        ForEach(rows){row in
                            Button{showing=false;DispatchQueue.main.async{open(row)}}label:{
                                HStack{
                                    Image(systemName:row.calendarKind.icon).foregroundStyle(Color.accentColor).frame(width:22)
                                    VStack(alignment:.leading,spacing:4){
                                        Text(row.calendarTitle).lineLimit(3)
                                        Text(row.segment(date)+(row.termID==nil ? "":"  "+row.classPlace)).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if conflicts.contains(row.id){Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)}
                                }.padding(.vertical,9).contentShape(Rectangle())
                            }.buttonStyle(.plain).help(row.cardHelp(date))
                            Divider()
                        }
                    }
                }.frame(height:min(CGFloat(rows.count)*62,350))
            }.frame(width:320).padding(18)
        }
    }
}

struct CalendarLines:View {
    let hour:Int
    let half:Bool
    var body:some View {
        Canvas{context,size in
            let spacing=CGFloat(hour)
            for y in stride(from:CGFloat.zero,to:size.height,by:spacing) {
                var line=Path()
                line.move(to:CGPoint(x:0,y:y));line.addLine(to:CGPoint(x:size.width,y:y))
                context.stroke(line,with:.color(.secondary.opacity(0.3)),lineWidth:0.8)
                if half {
                    var mid=Path()
                    mid.move(to:CGPoint(x:0,y:y+spacing/2));mid.addLine(to:CGPoint(x:size.width,y:y+spacing/2))
                    context.stroke(mid,with:.color(.secondary.opacity(0.16)),style:StrokeStyle(lineWidth:0.6,dash:[3,3]))
                }
            }
        }
    }
}

extension Archive {
    func calendarClash(_ row:Todo)->Bool{
        guard row.timed,let start=row.blockStart,let end=row.due else{return false}
        for t in items where !t.trashed && t.completed==nil {
            if row.overlaps(t){return true}
            if t.work.contains(where:{$0.id != row.id && $0.start<end && $0.end>start}) {return true}
        }
        return false
    }
}

func calendarLookChecks(){
    let day=Recess.date(20270104)!
    func task(_ name:String,_ offset:Int,_ minutes:Int)->Todo{
        var t=Todo(title:name)
        t.schedule(day.addingTimeInterval(Double(offset)*60),minutes:minutes)
        return t
    }
    for h in [48,60,84,108] {
        for snap in [5,15,30] {
            let grid=CalendarScale(h,snap)
            precondition(grid.minute(CGFloat(h*9),limit:1440)==540)
            precondition(grid.minute(-5,limit:1440)==0 && grid.minute(CGFloat(h*24),limit:1440)==1440-snap)
            precondition(grid.selection(CGFloat(h*11),CGFloat(h*9),limit:1440)==(540...660))
            precondition(grid.change(CGFloat(-h)) == -60 && grid.change(CGFloat(h)/2)==30)
        }
    }
    let a=task("写作",480,180),b=task("教研会议",490,40),c=task("备课",500,20),d=task("整理",540,60)
    let slots=DaySlot.layout([d,b,c,a],day:day)
    precondition(slots.count==4 && slots[3].span==2 && slots[3].count==3 && slots[3].lane==1)
    precondition(slots.allSatisfy{$0.lane+$0.span<=$0.count})
    precondition(b.calendarKind == .meeting && a.calendarKind == .task)
    var course=b;course.termID=UUID()
    precondition(course.calendarKind == .lesson)
    let night=task("夜读",1410,1530)
    precondition(night.segment(day)=="23:30–续次日")
    precondition(night.segment(Civil.plus(day,1))=="接前日–续次日")
    precondition(night.segment(Civil.plus(day,2))=="接前日–01:00")
    precondition(task("当晚",1380,60).segment(day)=="23:00–24:00")
    var root=Todo(title:"书稿")
    let block=WorkBlock(start:a.blockStart!,minutes:10)
    root.blocks=[block]
    let db=Archive(items:[root])
    precondition(block.display(root).calendarKind == .block)
    precondition(db.calendarClash(a) && !db.calendarClash(b) && !db.calendarClash(block.display(root)))
    print("Calendar appearance checks passed: zoom, selection, resize, free lanes, cross-day ranges, categories and collisions")
}
