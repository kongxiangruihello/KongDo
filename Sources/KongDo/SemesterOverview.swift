import SwiftUI

enum SemesterFilter:String,CaseIterable {
    case all="全部",prep="待备课",outline="缺讲题",record="待补记录",done="已授课"
    func includes(_ row:Todo)->Bool {
        switch self {
        case .all:return true
        case .prep:return row.completed==nil && !row.prepared
        case .outline:return row.subject.isEmpty
        case .record:return row.completed != nil && row.actualLesson.isEmpty
        case .done:return row.completed != nil
        }
    }
}
extension Todo {
    var actualLesson:String {(lessonPlan?.taught ?? "").trimmingCharacters(in:.whitespacesAndNewlines)}
    var courseName:String {title.trimmingCharacters(in:.whitespacesAndNewlines)}
}

struct TermLedger {
    let courses:[String]
    let choice:String
    let scheduled:[Todo]
    let groups:[Int:[Todo]]
    let hours:CourseHours
    let paused:Int
    let weeks:Int
    init(_ term:Term,_ items:[Todo],course:String){
        let active=items.filter{!$0.trashed && $0.termID==term.id && $0.timed && $0.blockStart != nil}
        let names=Set((active+term.suspended).map(\.courseName)).sorted{$0.localizedStandardCompare($1) == .orderedAscending}
        let name=names.contains(course) ? course:""
        let rows=active.filter{name.isEmpty || $0.courseName==name}.sorted{
            let a=$0.blockStart ?? .distantFuture,b=$1.blockStart ?? .distantFuture
            return a==b ? $0.title<$1.title:a<b
        }
        self.courses=names
        choice=name
        scheduled=rows
        weeks=term.weeks
        paused=term.suspended.filter{name.isEmpty || $0.courseName==name}.count
        hours=CourseHours(name,rows)
        groups=Dictionary(grouping:rows){row in
            let n=term.number(row.blockStart!)
            return (1...term.weeks).contains(n) ? n:-1
        }
    }
    var keys:[Int] {Array(1...weeks)+(groups[-1]==nil ? []:[-1])}
    func selected(_ filter:SemesterFilter,_ week:Int)->[Todo] {
        let rows=week==0 ? scheduled:(groups[week] ?? [])
        return rows.filter(filter.includes)
    }
}

struct SemesterOverview:View {
    let term:Term
    let items:[Todo]
    let edit:(Todo,Int)->Void
    let complete:(Todo)->Void
    let visit:(Int)->Void
    @State private var course=""
    @State private var filter=SemesterFilter.all
    @State private var week=0
    @AppStorage("teachingUnit") private var unit=45
    @Environment(\.deskTheme) private var theme
    @Environment(\.colorScheme) private var mode
    var body:some View {
        let ledger=TermLedger(term,items,course:course)
        let selected=ledger.keys.contains(week) ? week:0
        let rows=ledger.selected(filter,selected)
        return VStack(alignment:.leading,spacing:11){
            HStack(spacing:16){
                Picker("课程",selection:Binding(get:{ledger.choice},set:{course=$0;week=0;filter = .all})){
                    Text("全部课程").tag("")
                    ForEach(ledger.courses,id:\.self){name in Text(name).tag(name)}
                }.labelsHidden().frame(minWidth:180,maxWidth:315).help(ledger.choice.isEmpty ? "选择课程":ledger.choice)
                Spacer()
                Picker("筛选",selection:$filter){
                    ForEach(SemesterFilter.allCases,id:\.self){f in Text(f.rawValue).tag(f)}
                }.labelsHidden().pickerStyle(.segmented).frame(width:400)
            }
            HStack{
                Text("全学期").font(.folio(16))
                Text(ledger.hours.line(max(1,min(120,unit)))).monospacedDigit()
                Spacer()
                if ledger.paused>0 {Text("停课 \(ledger.paused) 次 · 不计学时").foregroundStyle(.secondary)}
            }.font(.callout).padding(.horizontal,14).padding(.vertical,10)
                .background(theme.rail(mode),in:RoundedRectangle(cornerRadius:theme.radius))
            WeekRibbon(ledger:ledger,current:term.number(Date()),selected:selected){week=$0}
            HStack{
                Text(selected==0 ? "全学期":selected<0 ? "学期外":"第 \(selected) 周").font(.folio(16))
                Text("显示 \(rows.count) 次").foregroundStyle(.secondary)
                if selected>0 {Button("查看周课表"){visit(selected)}.buttonStyle(.borderless)}
                Spacer()
                Text("点讲题编辑大纲 · 点课堂记录填写实际授课内容").font(.caption).foregroundStyle(.secondary)
            }
            if rows.isEmpty {
                ContentUnavailableView(ledger.scheduled.isEmpty ? "暂无有效排课":"当前范围内没有匹配的课程",systemImage:"calendar",description:Text(ledger.paused>0 ? "已停课程可在上方停课菜单恢复或安排补课。":"可切换课程、周次或筛选条件。"))
            }else{
                HStack(spacing:14){
                    Text("周次与时间").frame(width:112,alignment:.leading)
                    Text("课程与讲题").frame(maxWidth:.infinity,alignment:.leading)
                    Text("备课清单").frame(width:78)
                    Text("授课状态").frame(width:88)
                    Text("课堂记录").frame(maxWidth:.infinity,alignment:.leading)
                }.font(.caption).foregroundStyle(.secondary).padding(.horizontal,12)
                ScrollView{
                    LazyVStack(spacing:0){
                        ForEach(rows){lesson in
                            Divider()
                            SemesterLine(term:term,lesson:lesson,edit:edit,complete:complete)
                        }
                    }
                }.id(String(selected)+"|"+filter.rawValue+"|"+ledger.choice)
            }
        }.onChange(of:ledger.choice){course=ledger.choice}
    }
}

struct WeekRibbon:View {
    let ledger:TermLedger
    let current:Int
    let selected:Int
    let select:(Int)->Void
    @Environment(\.deskTheme) private var theme
    @Environment(\.colorScheme) private var mode
    var body:some View {
        HStack(spacing:8){
            Button("全学期"){select(0)}.disabled(selected==0)
            ScrollView(.horizontal,showsIndicators:true){
                HStack(spacing:5){
                    ForEach(ledger.keys,id:\.self){number in cell(number)}
                }.padding(.vertical,3)
            }
        }
    }
    private func cell(_ n:Int)->some View {
        let rows=ledger.groups[n] ?? []
        let done=rows.filter{$0.completed != nil}.count
        let label=n<0 ? "期外":String(n)
        let accent=theme.accent(mode)
        return Button{select(selected==n ? 0:n)}label:{
            VStack(spacing:4){
                Text(label).font(.system(size:13,weight:.semibold,design:.serif))
                Text(rows.isEmpty ? "—":"\(done)/\(rows.count)").font(.caption2).monospacedDigit()
            }.frame(minWidth:37,minHeight:42)
                .foregroundStyle(selected==n ? Color.white:rows.isEmpty ? Color.secondary:theme.title(mode))
                .background(selected==n ? theme.tint:accent.opacity(rows.isEmpty ? 0.035:0.12),in:RoundedRectangle(cornerRadius:6))
                .overlay{if n==current && n>0 {RoundedRectangle(cornerRadius:6).stroke(accent,lineWidth:1.5)}}
        }.buttonStyle(.plain).help((n<0 ? "学期外":"第 \(n) 周")+" · 已授 \(done) / \(rows.count) 次")
    }
}

struct SemesterLine:View {
    let term:Term
    let lesson:Todo
    let edit:(Todo,Int)->Void
    let complete:(Todo)->Void
    var body:some View {
        let date=lesson.blockStart ?? term.first
        let n=term.number(date)
        let label=(1...term.weeks).contains(n) ? "第 \(n) 周":"学期外"
        let actual=lesson.actualLesson
        let taught=lesson.completed != nil
        return HStack(spacing:14){
            VStack(alignment:.leading,spacing:4){
                Text(label).font(.headline)
                Text(date.formatted(.dateTime.month(.twoDigits).day(.twoDigits).weekday(.abbreviated)))
                Text(lesson.courseTime).monospacedDigit()
            }.font(.caption).frame(width:112,alignment:.leading)
            Button{edit(lesson,0)}label:{
                VStack(alignment:.leading,spacing:4){
                    Text(lesson.title).font(.folio(16)).lineLimit(2)
                    Text(lesson.subject.isEmpty ? "填写本讲主题":lesson.subject).lineLimit(2)
                    if !lesson.classPlace.isEmpty {Text(lesson.classPlace).font(.caption).foregroundStyle(.secondary).lineLimit(1)}
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help([lesson.title,lesson.subject,lesson.classPlace].joined(separator:" "))
            Button{edit(lesson,1)}label:{
                Text(lesson.prepared ? "已备课":lesson.steps.isEmpty ? "未建立":"\(lesson.steps.filter{$0.done}.count) / \(lesson.steps.count)")
                    .frame(width:78)
            }.buttonStyle(.borderless).help("打开备课资料，在「任务与备课清单」中管理步骤")
            Button{complete(lesson)}label:{
                Label(taught ? "已授课":"未授课",systemImage:taught ? "checkmark.circle.fill":"circle").frame(width:88)
            }.buttonStyle(.borderless).help(taught ? "撤销已授课":"标记已授课")
            Button{edit(lesson,2)}label:{
                Text(actual.isEmpty ? (taught ? "补写课堂记录":"填写课堂记录"):actual)
                    .lineLimit(3).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                    .foregroundStyle(actual.isEmpty ? Color.secondary:Color.primary)
            }.buttonStyle(.plain).help(actual.isEmpty ? "填写实际授课内容":actual)
        }.padding(.horizontal,12).padding(.vertical,11)
    }
}

func semesterLedgerChecks(){
    var term=Term(name:"秋季",first:Recess.date(20260831)!,weeks:18)
    let info=LessonInfo(campus:"松江",room:"201")
    var rows=term.timetable("思想史",info:info,weekday:2,range:1...18,pattern:.every,slots:0...1,time:term.first,minutes:90)
    precondition(rows.count==18)
    rows[0].completed=term.first
    rows[0].lessonPlan=LessonPlan(topic:"导论",taught:"绪论")
    rows[1].completed=term.first
    rows[1].lessonPlan=LessonPlan(topic:"第二讲",taught:"  ",reflection:"复习")
    rows[2].steps=[StepItem(title:"讲稿",done:true)]
    rows[3].steps=[StepItem(title:"讲稿")]
    rows[4].trashed=true
    term.suspended=[rows.removeLast()]
    rows[5].schedule(Civil.plus(term.first,130),minutes:rows[5].minutes)
    let second=term.timetable("中华文明史",info:info,weekday:5,range:1...1,pattern:.every,slots:0...0,time:term.first,minutes:45)
    var db=Archive(items:rows+second+[Todo(title:"其他任务")])
    db.school.terms=[term]
    let all=TermLedger(term,db.items,course:"")
    let load=TeachingLoad(db,term:term.id,minutes:45)
    precondition(all.hours.minutes==load.total.minutes && all.hours.delivered==180)
    precondition(all.courses.count==2 && all.hours.sessions==17 && all.selected(.all,1).count==2)
    let ledger=TermLedger(term,db.items,course:"思想史")
    precondition(ledger.keys.count==19 && ledger.keys.last == -1 && ledger.paused==1)
    precondition(ledger.hours.sessions==16 && ledger.hours.minutes==1440 && ledger.hours.delivered==180)
    precondition(ledger.selected(.record,0)==[rows[1]] && ledger.selected(.prep,0).count==13)
    precondition(ledger.selected(.outline,0).count==14 && ledger.selected(.done,0).count==2)
    precondition(ledger.selected(.all,6).isEmpty && ledger.selected(.all,-1)==[rows[5]])
    db.resumeLesson(term.suspended[0].id,term:term.id,at:Civil.plus(term.first,8))
    let restored=TermLedger(db.school.terms[0],db.items,course:"思想史")
    precondition(restored.paused==0 && restored.hours.minutes==1530 && restored.selected(.all,2).count==2)
    print("Semester ledger passed: 18 weeks, prep, records, suspension, makeup, outside term and net hours")
}
