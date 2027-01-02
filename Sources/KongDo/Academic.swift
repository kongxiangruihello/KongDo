import SwiftUI

struct Academic:View {
    @ObservedObject var store:Store
    @AppStorage("academicTab") var tab=0
    var body:some View {
        VStack(spacing:0){
            HStack{
                StudyHeading("教学与成果","TEACHING & OUTPUTS")
                Spacer()
                Picker("模块",selection:$tab){
                    Text("课程表").tag(0)
                    Text("寒暑假").tag(6)
                    Text("登记成果").tag(7)
                }.labelsHidden().pickerStyle(.segmented).frame(width:370)
            }.studyHeader()
            Divider()
            if tab==6 {RecessPage(store:store)}
            else if tab==7 {PortfolioPage(store:store)}
            else {SemesterPage(store:store)}
        }.onChange(of:store.searchTarget,initial:true){
            if ![0,6,7].contains(tab){tab=0}
            if let id=store.searchTarget {tab=store.data.records.contains{$0.id==id} ? 7:0}
        }
    }
}

struct SemesterPage:View {
    @Environment(\.narrowDesk) private var narrow
    @ObservedObject var store:Store
    @State private var selected:UUID?
    @State private var newTerm=false
    @State private var adding=false
    @AppStorage("useCourseGrid") private var useGrid=true
    @AppStorage("showSemesterOverview") private var overview=false
    @State private var archivePage=0
    @State private var configuring:Term?
    @State private var place:Todo?
    @State private var seedWeek:Int?
    @State private var repeating:Todo?
    @State private var seedDay=1
    @State private var seedSlot=0
    @State private var historyTerm:Term?
    @State private var workload:Term?
    @State private var copying:Term?
    @State private var archiveLesson:Todo?
    @State private var proposedStart:Date?
    @State private var query=""
    @State private var move:Todo?
    @State private var details:Todo?
    @State private var week=0
    var terms:[Term]{store.data.school.terms}
    var active:Term? {terms.first{$0.id==selected} ?? terms.first{(1...$0.weeks).contains($0.number(Date()))} ?? terms.first}
    private func visibleWeek(_ t:Term)->Int {
        (1...t.weeks).contains(week) ? week:min(t.weeks,max(1,t.number(Date())))
    }
    private func controls(_ t:Term)->some View {
        let n=visibleWeek(t)
        return HStack{
            Picker("显示",selection:Binding(get:{overview ? 2:useGrid ? 0:1},set:{value in
                if value==1 && useGrid && !overview {week=n}
                if value != 1 {query=""}
                if value==1 && overview {week=0}
                overview=value==2
                if !overview {useGrid=value==0}
            })){
                Text("周课表").tag(0)
                Text("列表").tag(1)
                Text("学期全景").tag(2)
            }.labelsHidden().pickerStyle(.segmented).frame(width:212)
            if !overview && useGrid {
                Button{week=n-1}label:{Image(systemName:"chevron.left")}.disabled(n<=1).help("上一周").keyboardShortcut(.leftArrow,modifiers:[.option,.command])
                Picker("教学周",selection:Binding(get:{n},set:{week=$0})){
                    ForEach(1...t.weeks,id:\.self){i in
                        Text("第 "+String(i)+" 周 · "+(i.isMultiple(of:2) ? "双周":"单周")).tag(i)
                    }
                }.labelsHidden().frame(width:138)
                Button{week=n+1}label:{Image(systemName:"chevron.right")}.disabled(n>=t.weeks).help("下一周").keyboardShortcut(.rightArrow,modifiers:[.option,.command])
            } else if !overview {
                Picker("教学周",selection:$week){
                    Text("全部").tag(0)
                    ForEach(1...t.weeks,id:\.self){i in Text("第 \(i) 周").tag(i)}
                    Text("学期外").tag(-1)
                }.labelsHidden().frame(width:98)
                TextField("课程、课题、校区或教室",text:$query).textFieldStyle(.roundedBorder).frame(maxWidth:196)
                if !query.isEmpty {Button{query=""}label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).help("清除筛选")}
            }
            if !overview && (1...t.weeks).contains(t.number(Date())) {Button("本周"){week=t.number(Date())}}
            Spacer()
            if !t.suspended.isEmpty {
                Menu("停课 · "+String(t.suspended.count)){
                    ForEach(t.suspended){row in
                        Menu(row.title+" · "+(row.blockStart?.formatted(date:.abbreviated,time:.shortened) ?? "")){
                            Button("恢复"){store.data.resumeLesson(row.id,term:t.id)}
                            Button("安排补课"){move=row}
                        }
                    }
                }.fixedSize()
            }
            CourseActions(store:store,term:t,week:n,copy:{copying=t},extend:{repeating=$0})
            Button("节次设置"){configuring=t}
        }.onChange(of:t.id){query=""}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack{
                Picker("学期",selection:Binding(get:{active?.id},set:{selected=$0;week=0})){
                    if terms.isEmpty {Text("暂无学期").tag(nil as UUID?)}
                    ForEach(terms){t in Text(t.name).tag(Optional(t.id))}
                }.frame(width:narrow ? 250:310)
                Button("新建学期"){newTerm=true}
                Spacer()
                if let t=active {
                    Button("变更记录"){historyTerm=t}
                    Button("教学进度与工作量"){workload=t}
                    Button("排课",systemImage:"plus"){seedWeek=nil;seedDay=1;seedSlot=0;adding=true}.buttonStyle(.borderedProminent)
                }
            }
            if let nearby=store.data.school.breaks.filter({$0.last>=Habit.key(Date())}).min(by:{$0.first<$1.first}){
                Label(nearby.season.rawValue+"  ·  "+nearby.caption+"  ·  "+nearby.status(Date()),systemImage:nearby.season.symbol).foregroundStyle(nearby.season.color)
            }
            if let t=active {
                let all=store.data.items.filter{$0.termID==t.id && !$0.trashed}
                let rows:[Todo]=(overview || useGrid) ? []:all.filter{item in
                    let n=item.blockStart.map{t.number($0)} ?? -1
                    return item.matchesLesson(query) && (week==0 || (week == -1 ? !(1...t.weeks).contains(n):week==n))
                }.sorted{($0.blockStart ?? .distantFuture)<($1.blockStart ?? .distantFuture)}
                let count=all.filter{$0.completed != nil}.count
                controls(t)
                if overview {
                    SemesterOverview(term:t,items:all,edit:{lesson,page in
                        archivePage=page;archiveLesson=lesson
                    },complete:{lesson in
                        store.data.setCompleted([lesson.id],lesson.completed==nil)
                    },visit:{number in
                        week=number;useGrid=true;overview=false
                    }).id(t.id)
                } else {
                HStack{
                    Text("首周 "+t.first.formatted(date:.abbreviated,time:.omitted)+" · 共 \(t.weeks) 周")
                    Spacer()
                    Text("学期授课 \(count) / \(all.count) 次")
                    ProgressView(value:Double(count),total:Double(max(1,all.count))).frame(width:125)
                    Text(String(100*count/max(1,all.count))+"%")
                    Text("备课完成 \(all.filter{$0.prepared}.count) 次")
                }.font(.callout).foregroundStyle(.secondary)
                if useGrid {
                    CourseGrid(term:t,grid:WeekSchedule(t,visibleWeek(t),all),edit:{archiveLesson=$0},change:{move=$0},
                               suspend:{store.data.suspendLesson($0.id)},complete:{store.data.setCompleted([$0.id],$0.completed==nil)},
                               place:{place=$0},add:{day,slot in seedWeek=visibleWeek(t);seedDay=day;seedSlot=slot;adding=true},
                               propose:{item,date in proposedStart=date;move=item})
                } else {
                let paused=t.suspended.filter{$0.matchesLesson(query)}
                List {
                    Section("教学日程 · "+String(rows.count)+" 次"){
                        if rows.isEmpty{Text(query.isEmpty ? "暂无课程，可点击右上角排课。":"没有匹配的课程，请检查教学周和关键词。").foregroundStyle(.secondary)}
                        ForEach(rows){item in lesson(item,t,false)}
                    }
                    if !paused.isEmpty {
                        Section("已停课 · 全学期"){
                            ForEach(paused){item in lesson(item,t,true)}
                        }
                    }
                }.listStyle(.inset)
                }
                }
            } else {ContentUnavailableView("建立学期课表",systemImage:"calendar",description:Text("先选定第一周的周一，再按起止教学周批量排课。"))}
        }.padding(narrow ? 14:20)
        .onChange(of:store.searchTarget,initial:true){
            if let t=terms.first(where:{$0.id==store.searchTarget}){selected=t.id;week=0;store.searchTarget=nil}
        }
        .sheet(item:$configuring){t in BellEditor(store:store,term:t,rows:t.bells)}
        .sheet(item:$place){t in CoursePlace(store:store,item:t,info:t.classInfo ?? LessonInfo(room:t.classPlace))}
        .sheet(item:$archiveLesson,onDismiss:{archivePage=0}){row in CourseFile(store:store,initial:row,startPage:archivePage)}
        .sheet(item:$copying){t in CopyCourseSheet(store:store,target:t)}
        .sheet(item:$historyTerm){term in LessonHistory(term:term)}
        .sheet(item:$workload){term in TeachingSheet(store:store,term:term)}
        .sheet(isPresented:$newTerm){TermForm{t in store.data.school.terms.insert(t,at:0);selected=t.id;week=0}}
        .sheet(item:$repeating){lesson in
            if let t=active,let date=lesson.blockStart {
                LessonForm(term:t,store:store,seedDay:Habit.weekday(date),seedSlot:0,seedWeek:2,source:lesson){n in
                    week=n;query=""
                }
            }
        }
        .sheet(isPresented:$adding){if let t=active {LessonForm(term:t,store:store,seedDay:seedDay,seedSlot:seedSlot,seedWeek:seedWeek){n in week=useGrid ? n:0}}}
        .sheet(item:$details){item in TaskSheet(store:store,original:item)}
        .sheet(item:$move,onDismiss:{proposedStart=nil}){item in
            if let t=active {MoveClass(store:store,term:t,item:item,time:proposedStart ?? item.blockStart ?? Date()){date in
                let n=t.number(date)
                if !(1...t.weeks).contains(n){overview=false;useGrid=false;week = -1;query="";store.feedback("课程已移至学期外，可在列表中查看")}
                else {week=n;query=""}
            }}
        }
    }
    private func lesson(_ task:Todo,_ term:Term,_ suspended:Bool)->some View {
        let n=task.blockStart.map{term.number($0)} ?? -1
        return HStack(spacing:16){
            Text((1...term.weeks).contains(n) ? "第 \(n) 周":"学期外").foregroundStyle(Color.accentColor).frame(width:70)
            VStack(alignment:.leading,spacing:4){
                if let v=store.data.school.breaks.first(where:{$0.containsClass(task)}){Text(v.season.rawValue+"期间").foregroundStyle(v.season.color).font(.caption)}
                Text(task.title).font(.headline).strikethrough(task.completed != nil)
                if !task.subject.isEmpty {Text(task.subject).lineLimit(2).foregroundStyle(.secondary)}
                if !task.classPlace.isEmpty{Text(task.classPlace).lineLimit(1).foregroundStyle(.secondary)}
            }
            Spacer()
            if let start=task.blockStart,let end=task.due {
                Text(start.formatted(.dateTime.month().day().weekday().hour().minute())+" – "+end.formatted(date:.omitted,time:.shortened)).monospacedDigit()
            }
            if suspended {
                Button("恢复"){store.data.resumeLesson(task.id,term:term.id);week=0}
                Button("补课"){move=task}
            } else {
                Button(task.completed==nil ? "标记已授课":"撤销已授课",systemImage:task.completed==nil ? "circle":"checkmark.circle.fill"){
                    store.data.setCompleted([task.id],task.completed==nil)
                }.labelStyle(DeskActionLabel(short:narrow)).help(task.completed==nil ? "标记已授课":"撤销已授课")
                Button("课程档案"){archiveLesson=task}
                Menu("更多"){
                    if task.steps.isEmpty {
                        Button("建立备课清单"){
                            if let i=store.data.items.firstIndex(where:{$0.id==task.id}){store.data.items[i].steps=Todo.prep.map{StepItem(title:$0)}}
                        }
                    } else {Button("备课 \(task.steps.filter{$0.done}.count)/\(task.steps.count)"){details=task}}
                    Button("课程名称、校区与教室"){place=task}
                    if task.completed==nil {
                        if task.due != nil {Button("查看周历"){store.teachingTarget=task.id;store.module = .calendar}}
                        Divider()
                        Button("调课"){move=task}
                        Button("停课"){store.data.suspendLesson(task.id)}
                    }
                }.fixedSize()
            }
        }.buttonStyle(.borderless).padding(.vertical,9)
    }
}
struct TermForm:View {
    @State var term=Term()
    @Environment(\.dismiss) var dismiss
    let save:(Term)->Void
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            Text("新建学期").font(.title2.bold())
            TextField("学期名称",text:$term.name)
            DatePicker("第一周任选一天",selection:$term.first,displayedComponents:.date)
            Text("第 1 周　"+term.weekBounds(1)).monospacedDigit()
            if term.weeks>1 {Text("第 "+String(term.weeks)+" 周　"+term.weekBounds(term.weeks)).monospacedDigit()}
            Text("学期结束 · "+dayTitle(Habit.key(Civil.plus(Civil.week(term.first),term.weeks*7-1)))).foregroundStyle(Color.accentColor)
            Stepper("教学周数 \(term.weeks)",value:$term.weeks,in:1...52)
            HStack{
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){term.first=Civil.week(term.first);save(term);dismiss()}.disabled(term.name.isEmpty)
            }
        }.padding(22).frame(width:400)
    }
}
struct LessonForm:View {
    let term:Term
    @ObservedObject var store:Store
    @Environment(\.dismiss) var dismiss
    @State private var name=""
    let seedDay:Int
    let seedSlot:Int
    let seedWeek:Int?
    var source:Todo?=nil
    @State private var info=LessonInfo()
    @State private var slots=true
    @State private var startSlot=0
    @State private var endSlot=0
    @State private var first=1
    @State private var last=1
    @State private var pattern=WeekPattern.every
    @State private var weekday=1
    @State private var time=Date()
    @State private var minutes=90
    @State private var skipBreaks=true
    let done:(Int)->Void
    @State private var span=LessonSpan.through
    @State private var excluded=Set<Int>()
    @State private var skipHolidays=false
    @State private var series=UUID()
    @State private var issue=""
    private var preview:[PlannedLesson] {
        var meta=info
        meta.series=source == nil ? series:source?.classInfo?.series
        if !slots && source?.minutes != minutes {meta.instruction=nil}
        let range=first...span.end(first:first,last:last,term:term)
        let proposals=term.timetable(name.trimmingCharacters(in:.whitespacesAndNewlines),info:meta,weekday:weekday,
            range:range,pattern:span == .single ? .every:pattern,slots:slots ? startSlot...max(startSlot,endSlot):nil,time:time,minutes:minutes)
        return store.data.lessonPreview(proposals,term:term)
    }
    private var options:some View {
        Form{
            TextField("课程名称",text:$name)
            CourseFields(info:$info)
            Picker("排课范围",selection:$span){
                ForEach(LessonSpan.allCases,id:\.self){v in Text(v.rawValue).tag(v)}
            }.pickerStyle(.segmented).labelsHidden()
            Stepper("开始 · 第 \(first) 周",value:$first,in:1...term.weeks)
                .onChange(of:first){last=max(first,last)}
            if span == .custom {
                Stepper("结束 · 第 \(last) 周",value:$last,in:first...term.weeks)
            }
            if span != .single {
                Picker("频率",selection:$pattern){
                    ForEach(WeekPattern.allCases,id:\.self){p in Text(p.rawValue).tag(p)}
                }.pickerStyle(.segmented)
            }
            Picker("星期",selection:$weekday){
                ForEach(1...7,id:\.self){d in Text("周"+Habit.labels[d-1]).tag(d)}
            }
            Toggle("按节次排课",isOn:$slots)
            if slots {
                Picker("开始节次",selection:$startSlot){
                    ForEach(term.bells.indices,id:\.self){i in Text("第 \(i+1) 节 · "+term.bells[i].caption).tag(i)}
                }.onChange(of:startSlot){endSlot=max(startSlot,endSlot)}
                Picker("结束节次",selection:$endSlot){
                    ForEach(term.bells.indices.filter{$0>=startSlot},id:\.self){i in Text("第 \(i+1) 节 · "+term.bells[i].caption).tag(i)}
                }
            } else {
                DatePicker("开始时间",selection:$time,displayedComponents:.hourAndMinute)
                Stepper("时长 \(minutes) 分钟",value:$minutes,in:1...max(720,source?.minutes ?? 720),step:5)
            }
            Toggle("跳过已登记的寒暑假",isOn:$skipBreaks)
            Toggle("跳过日历标注的节假日",isOn:$skipHolidays)
        }
    }
    private func previewLine(_ entry:PlannedLesson)->some View {
        let blocked=entry.reason(skipBreaks,skipHolidays,[])
        let enabled=blocked==nil && !excluded.contains(entry.id)
        return HStack{
            Toggle("第 \(entry.id) 周",isOn:Binding(get:{enabled},set:{include in
                if include {excluded.remove(entry.id)} else {excluded.insert(entry.id)}
            })).disabled(blocked != nil).frame(width:86,alignment:.leading)
            Text(entry.date.formatted(.dateTime.month(.twoDigits).day(.twoDigits).weekday(.abbreviated))).monospacedDigit()
            Spacer()
            if let blocked {Text(blocked).foregroundStyle(.secondary)}
            else if !enabled {Text("跳过").foregroundStyle(.secondary)}
            else if entry.conflict {Text("冲突").foregroundStyle(.orange)}
            else if entry.vacation || !entry.holiday.isEmpty {Text(entry.vacation ? "寒暑假":entry.holiday).foregroundStyle(.orange)}
        }.font(.callout).padding(.vertical,4)
    }
    private func dateList(_ entries:[PlannedLesson])->some View {
        VStack(alignment:.leading,spacing:8){
            HStack{
                Text("上课日期").font(.folio(17))
                Spacer()
                Button("全选"){excluded=[]}
                Button("清空"){excluded=Set(entries.map(\.id))}
            }
            Text("逐周勾选可指定任意周次，日期请以校历为准。").font(.caption).foregroundStyle(.secondary)
            if entries.isEmpty {Text("所选教学周不符合排课频率。").foregroundStyle(.orange)}
            ScrollView{
                LazyVStack(spacing:2){
                    ForEach(entries){entry in previewLine(entry);Divider()}
                }
            }
        }
    }
    var body:some View {
        let entries=preview
        let selected=entries.filter{$0.reason(skipBreaks,skipHolidays,excluded)==nil}
        let rows=selected.map(\.row)
        let overlaps=selected.filter(\.conflict).count
        return VStack(alignment:.leading,spacing:14){
            HStack{
                StudyHeading("排课","SCHEDULE")
                Text(term.name).lineLimit(1)
                Spacer()
                if let row=rows.first {Text(row.courseTime).monospacedDigit()}
            }
            HStack(alignment:.top,spacing:20){
                ScrollView{options.padding(.trailing,4)}.frame(width:380)
                Divider()
                dateList(entries)
            }.frame(height:410)
            Text("单双周按学期周序，隔周从开始周计算。同名同时间的已排、已停课程自动跳过。").font(.caption).foregroundStyle(.secondary)
            if !issue.isEmpty {Text(issue).foregroundStyle(.orange)}
            HStack{
                Text("共 \(rows.count) 次 · \(rows.reduce(0){$0+$1.teachingMinutes}) 分钟")
                if overlaps>0 {Text("\(overlaps) 次冲突").foregroundStyle(.orange)}
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button(overlaps>0 ? "仍然添加 \(rows.count) 次":"添加 \(rows.count) 次"){
                    var next=store.data
                    guard next.school.terms.contains(term),!next.lessonPreview(rows,term:term).contains(where:{$0.duplicate}) else{
                        issue="课表已变化，请重新打开排课。";return
                    }
                    next.items.append(contentsOf:rows)
                    if store.commit(next){done(selected.first?.id ?? first);dismiss()}
                }.buttonStyle(.borderedProminent).disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || rows.isEmpty)
            }
        }.padding(22).frame(width:800).onAppear{
            first=seedWeek ?? 1;last=term.weeks;weekday=seedDay;startSlot=seedSlot;endSlot=seedSlot
            if let source,let start=source.blockStart {
                name=source.title
                info=source.classInfo ?? LessonInfo(room:source.classPlace)
                slots=false;time=start;minutes=source.minutes
            }
        }
    }
}
struct MoveClass:View {
    @ObservedObject var store:Store
    let term:Term
    let item:Todo
    @State var time:Date
    @State private var reason=""
    @State private var issue=""
    @Environment(\.dismiss) var dismiss
    @State private var scope=LessonScope.one
    let done:(Date)->Void
    var body:some View {
        let makeup=term.suspended.contains{$0.id==item.id}
        var candidate=item
        candidate.schedule(time,minutes:item.minutes)
        let plan=LessonShift(store.data,term:term,item:item,time:time,scope:scope,makeup:makeup)
        let conflicts=plan.clashes
        return VStack(spacing:10){
            if !conflicts.isEmpty {
                VStack(alignment:.leading,spacing:5){
                    Label("与 "+String(conflicts.count)+" 项日程重叠",systemImage:"exclamationmark.triangle")
                    ForEach(0..<min(3,conflicts.count),id:\.self){i in
                        Text(LessonRevision.line(conflicts[i])+" "+conflicts[i].title).lineLimit(1)
                    }
                }.foregroundStyle(.orange)
            }
            Text((makeup ? "补课 · ":"调课 · ")+item.title).font(.title2.bold())
            if !makeup && item.completed==nil {
                RunSelector(item:item,scope:$scope)
            }
            Text("原安排 · "+LessonRevision.line(item)).foregroundStyle(.secondary)
            HStack{
                DatePicker("新开始时间",selection:$time)
                Menu("按节次"){
                    ForEach(term.bells.indices,id:\.self){i in
                        let minute=term.bells[i].start
                        Button("第 "+String(i+1)+" 节 · "+BellPeriod.clock(minute)){
                            if let date=Civil.cal.date(bySettingHour:minute/60,minute:minute%60,second:0,of:time){time=date}
                        }
                    }
                }.fixedSize()
            }
            Text("调整后 · "+LessonRevision.line(candidate)).font(.callout)
            if !(1...term.weeks).contains(term.number(time)){Text("已超出学期范围，将在列表的「学期外」显示。").foregroundStyle(.orange)}
            if scope != .one {
                Text("调整后共 "+String(plan.shifted.count)+" 次 · 各次按相同天数平移")
                LessonDates(rows:plan.shifted,warnings:plan.warnings)
            }
            TextField("变更原因（可选）",text:$reason)
            if !issue.isEmpty {Text(issue).foregroundStyle(.orange)}
            if Civil.label(time).contains("休 · "){Text("新日期为日历标注的节假日，请核对校历。").foregroundStyle(.orange)}
            if let v=store.data.school.vacation(time){Text("新时间位于"+v.season.rawValue+"，请确认是否上课。").foregroundStyle(.orange)}
            HStack{
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button(conflicts.isEmpty ? "确认":"仍然安排"){
                    var db=store.data
                    if makeup,db.school.terms.contains(where:{$0.id==term.id && $0.suspended.contains(item)}) {
                        db.resumeLesson(item.id,term:term.id,at:time)
                    } else {
                        guard !makeup,plan.originals.contains(item),db.runRows(item,scope)==plan.originals,
                              db.replaceLessons(plan.originals,with:plan.shifted) else{issue="课程已变化，请重新打开";return}
                    }
                    guard db.validBlocks,store.commit(db,lessonReason:reason,makeup:makeup) else{issue="保存失败，请重试";return}
                    done(time);dismiss()
                }
            }
        }.padding(18).frame(width:545)
    }
}
