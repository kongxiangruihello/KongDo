import SwiftUI

struct BellPeriod:Codable,Equatable {
    var start:Int
    var end:Int
    static let standard=[480,535,605,660,780,835,905,960,1080,1135,1190].map{BellPeriod(start:$0,end:$0+45)}
    static func valid(_ rows:[Self])->Bool {
        guard (1...20).contains(rows.count) else{return false}
        var last=0
        for p in rows {
            guard p.start>=last,p.end<=1439,p.end>p.start else{return false}
            last=p.end
        }
        return true
    }
    static func clock(_ value:Int)->String {String(format:"%02d:%02d",value/60,value%60)}
    static func minute(_ date:Date)->Int {Civil.cal.component(.hour,from:date)*60+Civil.cal.component(.minute,from:date)}
    static func date(_ value:Int)->Date {
        let base=Date(timeIntervalSince1970:946728000)
        return Civil.cal.date(bySettingHour:value/60,minute:value%60,second:0,of:base) ?? base
    }
    var caption:String {Self.clock(start)+"–"+Self.clock(end)}
}

struct LessonInfo:Codable,Equatable {
    var campus=""
    var room=""
    var color=0
    var instruction:Int?
    var series:UUID?
    var location:String {[campus,room].filter{!$0.isEmpty}.joined(separator:" · ")}
}
extension Todo {
    var teachingMinutes:Int {max(1,min(minutes,classInfo?.instruction ?? minutes))}
    var classPlace:String {classInfo?.location ?? String(notes.prefix(64))}
    var classColor:Color {
        if let i=classInfo?.color,tones.indices.contains(i){return tones[i]}
        return tones[title.utf8.reduce(0){($0+Int($1))%tones.count}]
    }
}
enum WeekPattern:String,CaseIterable {
    case every="每周",odd="单周",even="双周",alternate="隔周"
    func includes(_ week:Int,from first:Int)->Bool {
        switch self {
        case .every:return true
        case .odd:return !week.isMultiple(of:2)
        case .even:return week.isMultiple(of:2)
        case .alternate:return (week-first).isMultiple(of:2)
        }
    }
}
extension Term {
    var bells:[BellPeriod] {periods ?? BellPeriod.standard}
    func timetable(_ name:String,info:LessonInfo,weekday:Int,range:ClosedRange<Int>,pattern:WeekPattern,slots:ClosedRange<Int>?,time:Date,minutes:Int)->[Todo] {
        var meta=info
        var hour=time,length=minutes
        if let slots {
            guard bells.indices.contains(slots.lowerBound),bells.indices.contains(slots.upperBound) else{return []}
            let section=bells[slots]
            let start=bells[slots.lowerBound].start
            hour=BellPeriod.date(start)
            length=bells[slots.upperBound].end-start
            meta.instruction=section.reduce(0){$0+$1.end-$1.start}
        }
        let rows=lessons(name,room:"",weekday:weekday,hour:hour,length:length,range:range,strideBy:1)
        return rows.compactMap{row in
            guard let date=row.blockStart,pattern.includes(number(date),from:range.lowerBound) else{return nil}
            var result=row
            result.classInfo=meta
            return result
        }
    }
}

struct BellEditor:View {
    @ObservedObject var store:Store
    let term:Term
    @State var rows:[BellPeriod]
    @Environment(\.dismiss) var dismiss
    private func clock(_ i:Int,_ key:WritableKeyPath<BellPeriod,Int>)->Binding<Date>{
        Binding(get:{BellPeriod.date(rows.indices.contains(i) ? rows[i][keyPath:key]:0)},set:{date in
            if rows.indices.contains(i){rows[i][keyPath:key]=BellPeriod.minute(date)}
        })
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            StudyHeading("节次时间","CLASS PERIODS")
            Text(term.name+" · 用于新排课程，保留已排课程的时间和课时。").foregroundStyle(.secondary)
            ScrollView{
                VStack(spacing:9){
                    ForEach(rows.indices,id:\.self){i in
                        HStack{
                            Text("第 \(i+1) 节").frame(width:65)
                            DatePicker("上课",selection:clock(i,\.start),displayedComponents:.hourAndMinute)
                            Spacer()
                            DatePicker("下课",selection:clock(i,\.end),displayedComponents:.hourAndMinute)
                        }
                    }
                }.padding(6)
            }
            if !BellPeriod.valid(rows){Text("下课须晚于上课，各节时间须按顺序排列且不能重叠。").foregroundStyle(.orange)}
            HStack{
                Button("增加一节"){
                    let start=min(1438,(rows.last?.end ?? 470)+10)
                    rows.append(BellPeriod(start:start,end:min(1439,start+45)))
                }.disabled(rows.count>=20 || (rows.last?.end ?? 0)>=1439)
                Button("减去末节"){rows.removeLast()}.disabled(rows.count<=1)
                Button("恢复默认"){rows=BellPeriod.standard}
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){
                    var db=store.data
                    guard let i=db.school.terms.firstIndex(where:{$0.id==term.id}) else{return}
                    db.school.terms[i].periods=rows
                    if store.commit(db){dismiss()}
                }.keyboardShortcut(.defaultAction).disabled(!BellPeriod.valid(rows))
            }
        }.padding(22).frame(width:510,height:550)
    }
}

struct WeekSchedule {
    let days:[Date]
    let times:[Int]
    let columns:[[Todo]]
    let conflicts:Set<UUID>
    init(_ term:Term,_ week:Int,_ lessons:[Todo]){
        let first=Civil.plus(term.first,(week-1)*7)
        let dates=(0..<7).map{Civil.plus(first,$0)}
        days=dates
        let limit=Civil.plus(first,7)
        let active=lessons.filter{t in
            guard !t.trashed,t.termID==term.id,let start=t.blockStart else{return false}
            return start>=first && start<limit
        }
        let grouped=Dictionary(grouping:active,by:{Habit.key($0.blockStart!)})
        columns=dates.map{date in
            (grouped[Habit.key(date)] ?? []).sorted{($0.blockStart ?? .distantFuture)<($1.blockStart ?? .distantFuture)}
        }
        times=Set(term.bells.map(\.start)+active.compactMap{$0.blockStart.map(BellPeriod.minute)}).sorted()
        var clashes=Set<UUID>()
        for day in columns {
            var furthest:Todo?
            for t in day.filter(\.timed).sorted(by:{ $0.blockStart! < $1.blockStart! }) {
                if let prior=furthest,prior.overlaps(t) {
                    clashes.insert(prior.id);clashes.insert(t.id)
                }
                if (t.due ?? .distantPast)>(furthest?.due ?? .distantPast) {furthest=t}
            }
        }
        conflicts=clashes
    }
    func cell(_ minute:Int,_ day:Int)->[Todo]{
        columns[day].filter{t in
            guard let start=t.blockStart else{return false}
            let m=BellPeriod.minute(start)
            return m==minute || (m<minute && minute<m+t.minutes)
        }
    }
}

struct CourseGrid:View {
    let term:Term
    let grid:WeekSchedule
    let edit:(Todo)->Void
    let change:(Todo)->Void
    let suspend:(Todo)->Void
    let complete:(Todo)->Void
    let place:(Todo)->Void
    let add:(Int,Int)->Void
    var propose:((Todo,Date)->Void)?=nil
    @AppStorage("lessonsOnlyTimes") private var compact=false
    @AppStorage("lessonsFoldWeekend") private var foldWeekend=true
    @State private var openDay:Int?
    private var dayCount:Int {foldWeekend && !grid.weekendBusy ? 5:7}
    private func caption(_ d:Int)->some View {
        let date=grid.days[d]
        let today=Civil.cal.isDateInToday(date)
        return Button{openDay=d}label:{
            VStack(spacing:4){
            Text("周"+Habit.labels[d]).font(.headline)
            if !grid.columns[d].isEmpty {
                Text(String(grid.columns[d].count)+" 次课").font(.caption2)
            } else {Text("无课").font(.caption2).opacity(0.65)}
            Text(date.formatted(.dateTime.month(.twoDigits).day(.twoDigits))).font(.caption.monospacedDigit())
        }.frame(minWidth:0,maxWidth:.infinity).padding(.vertical,6)
            .foregroundStyle(today ? Color.white:Color.primary)
            .background(today ? Color.accentColor:Color.secondary.opacity(d>=5 ? 0.11:0.045),in:RoundedRectangle(cornerRadius:9))
        }.buttonStyle(.plain).help("查看当天课程和教室")
        .popover(isPresented:Binding(get:{openDay==d},set:{if !$0 && openDay==d {openDay=nil}})){
            LessonDayPanel(day:date,rows:grid.columns[d],conflicts:grid.conflicts,edit:edit,change:change,complete:complete,add:{add(d+1,0)})
        }
    }
    private func card(_ t:Todo,_ minute:Int)->some View {
        let continuation=t.blockStart.map{BellPeriod.minute($0)<minute} ?? false
        let clash=grid.conflicts.contains(t.id)
        return Button{edit(t)}label:{
            VStack(alignment:.leading,spacing:4){
                HStack(spacing:3){
                    if continuation {Image(systemName:"arrow.turn.down.right").font(.caption2)}
                    if t.completed != nil {Image(systemName:"checkmark.circle.fill").foregroundStyle(.green)}
                    if clash {Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)}
                    Text(t.title).font(.system(size:13,weight:.semibold)).lineLimit(2)
                }
                if !continuation && t.completed==nil {
                    Text(t.prepared ? "已备课":"待备课").font(.caption2).foregroundStyle(.secondary)
                }
                if !continuation,!t.subject.isEmpty {Text(t.subject).font(.caption).lineLimit(3)}
                if !continuation,let a=t.blockStart,let b=t.due {
                    Text(BellPeriod.clock(BellPeriod.minute(a))+"–"+BellPeriod.clock(BellPeriod.minute(b))).font(.caption.monospacedDigit())
                }
                if !continuation,let info=t.classInfo,!info.location.isEmpty {
                    if !info.campus.isEmpty {Text(info.campus).font(.caption).foregroundStyle(t.classColor).lineLimit(1)}
                    if !info.room.isEmpty {Text(info.room).font(.callout.weight(.medium)).lineLimit(2)}
                } else if !continuation && !t.classPlace.isEmpty {Text(t.classPlace).font(.caption).foregroundStyle(.secondary).lineLimit(2)}
            }.padding(8).frame(maxWidth:.infinity,minHeight:62,alignment:.topLeading)
                .background(t.classColor.opacity(continuation ? 0.075:0.15),in:RoundedRectangle(cornerRadius:8))
                .overlay(alignment:.leading){Capsule().fill(t.classColor).frame(width:3).padding(.vertical,6)}
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(t.title+" · "+t.subject+" · "+t.classPlace+"　右键管理课程")
        .draggable(t.lessonToken){Label(t.title,systemImage:"calendar").padding(8)}
        .contextMenu{
            Button("课程档案"){edit(t)}
            Button("课程名称、校区与教室"){place(t)}
            Button(t.completed==nil ? "标记已授课":"撤销已授课"){complete(t)}
            if t.completed==nil {
                Button("调课"){change(t)}
                Button("停课"){suspend(t)}
            }
        }
    }
    func line(_ minute:Int)->some View {
        let period=term.bells.firstIndex{$0.start==minute}
        return HStack(alignment:.top,spacing:5){
            VStack(spacing:6){
                Text(period.map{"第 "+String($0+1)+" 节"} ?? "自定").font(.callout.bold())
                Text(period.map{term.bells[$0].caption} ?? BellPeriod.clock(minute)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }.frame(width:86,height:65)
            ForEach(0..<dayCount,id:\.self){day in
                let tasks=grid.rows(at:minute,day:day,compact:compact)
                VStack(spacing:4){
                    if tasks.isEmpty,let period {
                        Button{add(day+1,period)}label:{
                            Color.clear.frame(maxWidth:.infinity,minHeight:65).contentShape(Rectangle())
                        }.buttonStyle(.plain).help("点击排课").accessibilityLabel("周"+Habit.labels[day]+"第"+String(period+1)+"节排课")
                    }
                    ForEach(tasks){t in card(t,minute)}
                }.frame(minWidth:0,maxWidth:.infinity,minHeight:65)
                    .background(Color.secondary.opacity(day>=5 ? 0.07:0.035),in:RoundedRectangle(cornerRadius:8))
                    .contentShape(Rectangle())
                    .deskDrop(Color.accentColor){tokens,_ in
                        guard let propose,tokens.count==1,let token=tokens.first,
                              let (lesson,start)=grid.proposal(token,day:day,minute:minute) else{return false}
                        propose(lesson,start)
                        return true
                    }
            }
        }
    }
    var body:some View {
        VStack(spacing:8){
            WeekStrip(grid:grid,compact:$compact,foldWeekend:$foldWeekend)
            HStack(spacing:5){
                Text("第 "+String(term.number(grid.days[0]))+" 周").font(.folio(16)).frame(width:86)
                ForEach(0..<dayCount,id:\.self){d in caption(d)}
            }
            if compact && grid.lessons.isEmpty {
                ContentUnavailableView("这一周没有排课",systemImage:"calendar",description:Text("点击日期排课，或关闭「仅看有课时段」显示所有节次。"))
            }else{
                ScrollView{
                    LazyVStack(spacing:5){
                        ForEach(compact ? grid.starts:grid.times,id:\.self){m in line(m)}
                    }
                }.id(grid.days[0])
            }
            HStack{
                Text("点日期看全天 · 点空格排课 · 拖动未授课程调课 · 右键管理")
                Spacer()
                if !grid.conflicts.isEmpty {Text("本周有 \(grid.conflicts.count) 次课程时间冲突").foregroundStyle(.orange)}
            }.font(.caption).foregroundStyle(.secondary)
        }.onChange(of:grid.days){openDay=nil}
    }
}

struct CourseFields:View {
    @Binding var info:LessonInfo
    var body:some View {
        TextField("校区",text:$info.campus)
        TextField("教室",text:$info.room)
        HStack{
            Text("课程颜色")
            ForEach(tones.indices,id:\.self){i in
                Button{info.color=i}label:{
                    Circle().fill(tones[i]).frame(width:23,height:23)
                        .overlay{if info.color==i {Image(systemName:"checkmark").foregroundStyle(.white)}}
                }.buttonStyle(.plain).accessibilityLabel(["青","蓝","靛","橙","粉","绿","紫"][i])
            }
        }
    }
}

struct CoursePlace:View {
    @ObservedObject var store:Store
    let item:Todo
    @State var info:LessonInfo
    @State private var scope=LessonScope.one
    @State private var name=""
    @State private var issue=""
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        let originals=store.data.runRows(item,scope)
        let title=name.trimmingCharacters(in:.whitespacesAndNewlines)
        return VStack(alignment:.leading,spacing:16){
            StudyHeading("课程信息","COURSE")
            Form{
                TextField("课程名称",text:$name)
                CourseFields(info:$info)
            }
            if item.completed==nil {
                RunSelector(item:item,scope:$scope)
                if scope != .one {LessonDates(rows:originals)}
            }
            if !issue.isEmpty {Text(issue).foregroundStyle(.orange)}
            HStack{
                Text("修改 \(originals.count) 次").foregroundStyle(.secondary)
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){
                    var db=store.data
                    let updates=originals.map{row -> Todo in
                        var update=row
                        var meta=row.classInfo ?? LessonInfo(room:row.classPlace)
                        if info.campus != (item.classInfo?.campus ?? "") {meta.campus=info.campus}
                        if info.room != (item.classInfo?.room ?? item.classPlace) {meta.room=info.room}
                        if info.color != (item.classInfo?.color ?? 0) {meta.color=info.color}
                        if title != item.courseName {update.title=title}
                        update.classInfo=meta
                        return update
                    }
                    guard originals.contains(item),db.runRows(item,scope)==originals,db.replaceLessons(originals,with:updates) else{
                        issue="课程已变化，请重新打开";return
                    }
                    if store.commit(db){dismiss()}
                }.keyboardShortcut(.defaultAction).disabled(title.isEmpty || !originals.contains(item))
            }
        }.padding(22).frame(width:485).onAppear{name=item.title}
    }
}

func timetableChecks()throws {
    let first=Recess.date(20260831)!
    var term=Term(name:"秋季",first:first,weeks:18)
    let info=LessonInfo(campus:"松江",room:"201",color:3)
    func make(_ pattern:WeekPattern)->[Todo] {
        term.timetable("思想史",info:info,weekday:3,range:2...7,pattern:pattern,slots:0...1,time:first,minutes:70)
    }
    func weeks(_ p:WeekPattern)->[Int]{make(p).map{term.number($0.blockStart!)}}
    precondition(weeks(.odd)==[3,5,7] && weeks(.even)==[2,4,6] && weeks(.alternate)==[2,4,6])
    precondition(weeks(.every)==Array(2...7))
    let row=make(.even)[0]
    precondition(row.minutes==100 && row.teachingMinutes==90 && row.classPlace=="松江 · 201")
    var db=Archive(items:[row])
    db.school.terms=[term]
    db.setCompleted([row.id],true)
    precondition(TeachingLoad(db,term:term.id,minutes:45).total.delivered==90)
    let other=term.timetable("跨时段",info:info,weekday:3,range:2...2,pattern:.every,slots:nil,time:BellPeriod.date(520),minutes:60)[0]
    let grid=WeekSchedule(term,2,[row,other])
    precondition(grid.conflicts.count==2 && grid.cell(480,2)==[row] && grid.cell(535,2).count==2 && grid.times.contains(520))
    precondition(WeekSchedule(term,1,[row]).cell(480,2).isEmpty)
    precondition(grid.starts==[480,520] && !grid.weekendBusy)
    precondition(grid.rows(at:535,day:2,compact:true).isEmpty)
    precondition(grid.rows(at:520,day:2,compact:true)==[other])
    precondition(grid.rows(at:535,day:2,compact:false).count==2)
    precondition(row.matchesLesson("思想 松江 201") && !row.matchesLesson("虹口"))
    let weekend=term.timetable("周末课",info:info,weekday:7,range:2...2,pattern:.every,slots:2...2,time:first,minutes:45)[0]
    let mixed=WeekSchedule(term,2,[weekend,other,row])
    precondition(mixed.weekendBusy && mixed.columns[2]==[row,other])
    let destination=mixed.proposal(row.lessonToken,day:6,minute:605)
    precondition(destination?.1==weekend.blockStart && destination?.0==row)
    precondition(mixed.proposal(row.lessonToken,day:2,minute:480)==nil)
    precondition(mixed.proposal("unrelated",day:1,minute:480)==nil)
    precondition(WeekSchedule(term,2,db.items).proposal(row.lessonToken,day:6,minute:605)==nil)
    var moved=row
    moved.schedule(weekend.blockStart!,minutes:row.minutes)
    var work=Todo(title:"备课")
    work.blocks=[WorkBlock(start:weekend.blockStart!,minutes:30)]
    let test=Archive(items:[weekend,row,work])
    precondition(test.lessonConflicts(moved).count==2 && moved.teachingMinutes==90)
    precondition(CourseHours("",mixed.lessons).minutes==195)
    print("Week view passed: consecutive periods, filters, weekends, drag preview, completed lock, conflicts, instruction minutes")
    db.setCompleted([row.id],false)
    db.suspendLesson(row.id)
    precondition(TeachingLoad(db,minutes:45).total.sessions==0)
    db.resumeLesson(row.id,term:term.id,at:Civil.plus(row.blockStart!,7))
    precondition(WeekSchedule(term,3,db.items).cell(480,2).first?.classInfo==infoWithMinutes(info,90))
    let invalid=[BellPeriod(start:480,end:540),BellPeriod(start:535,end:585)]
    precondition(!BellPeriod.valid(invalid) && !BellPeriod.valid([]))
    term.periods=[BellPeriod(start:490,end:530),BellPeriod(start:540,end:580)]
    precondition(make(.odd).first?.teachingMinutes==80 && db.items[0].teachingMinutes==90)
    db.school.terms=[term]
    let saved=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(db)).validated()
    precondition(saved==db && saved.school.terms[0].bells==term.bells)
    print("Timetable checks passed: parity, bells, conflicts, custom times, net minutes, suspension, makeup and persistence")
}
private func infoWithMinutes(_ value:LessonInfo,_ minutes:Int)->LessonInfo {
    var copy=value;copy.instruction=minutes;return copy
}
