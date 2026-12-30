import SwiftUI

struct Academic:View {
    @ObservedObject var store:Store
    @AppStorage("academicTab") var tab=0
    var body:some View {
        VStack(spacing:0){
            HStack{
                StudyHeading("学术工作","ACADEMIA")
                Spacer()
                Picker("模块",selection:$tab){
                    Text("学期课表").tag(0)
                    Text("寒暑假").tag(6)
                    Text("写作进度").tag(1)
                    Text("任务模板").tag(2)
                    Text("科研项目").tag(3)
                    Text("文献阅读").tag(4)
                    Text("成果档案").tag(7)
                    Text("工作回顾").tag(5)
                }.labelsHidden().pickerStyle(.segmented).frame(width:730)
            }.padding(20)
            Divider()
            if tab==0 {SemesterPage(store:store)}
            else if tab==6 {RecessPage(store:store)}
            else if tab==1 {WritingPage(store:store)}
            else if tab==3 {ResearchPage(store:store)}
            else if tab==4 {ReadingDesk(store:store)}
            else if tab==7 {PortfolioPage(store:store)}
            else if tab==5 {ReportPage(store:store)}
            else {TemplatesPage(store:store)}
        }.onChange(of:store.searchTarget,initial:true){
            if let id=store.searchTarget {tab=store.data.records.contains{$0.id==id} ? 7:store.data.school.books.contains{$0.id==id} ? 1:0}
        }
    }
}

struct SemesterPage:View {
    @ObservedObject var store:Store
    @State private var selected:UUID?
    @State private var newTerm=false
    @State private var adding=false
    @State private var move:Todo?
    @State private var details:Todo?
    @State private var week=0
    var terms:[Term]{store.data.school.terms}
    var active:Term? {terms.first{$0.id==selected} ?? terms.first}
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack{
                Picker("学期",selection:Binding(get:{active?.id},set:{selected=$0;week=0})){
                    if terms.isEmpty {Text("暂无学期").tag(nil as UUID?)}
                    ForEach(terms){t in Text(t.name).tag(Optional(t.id))}
                }.frame(width:310)
                Button("新建学期"){newTerm=true}
                Spacer()
                if let t=active {
                    Picker("教学周",selection:$week){
                        Text("全部").tag(0)
                        ForEach(1...t.weeks,id:\.self){n in Text("第 \(n) 周").tag(n)}
                        Text("学期外").tag(-1)
                    }.frame(width:175)
                    Button("排课",systemImage:"plus"){adding=true}.buttonStyle(.borderedProminent)
                }
            }
            if let nearby=store.data.school.breaks.filter({$0.last>=Habit.key(Date())}).min(by:{$0.first<$1.first}){
                Label(nearby.season.rawValue+"  ·  "+nearby.caption+"  ·  "+nearby.status(Date()),systemImage:nearby.season.symbol).foregroundStyle(nearby.season.color)
            }
            if let t=active {
                let current=t.number(Date())
                let rows=store.data.items.filter{item in
                    guard item.termID==t.id && !item.trashed else{return false}
                    let n=item.blockStart.map{t.number($0)} ?? -1
                    return week==0 || (week == -1 ? !(1...t.weeks).contains(n):week==n)
                }.sorted{($0.blockStart ?? .distantFuture)<($1.blockStart ?? .distantFuture)}
                HStack{
                    Text("首周周一 "+t.first.formatted(date:.abbreviated,time:.omitted)+" · 共 \(t.weeks) 周")
                    Spacer()
                    if (1...t.weeks).contains(current){Button("当前第 \(current) 周"){week=current}}
                    Text("备课完成 \(rows.filter{$0.prepared}.count) / \(rows.count)")
                    Text("\(rows.count) 节课")
                }.foregroundStyle(.secondary)
                List {
                    Section("教学日程"){
                        if rows.isEmpty{Text("暂无课程，可点击右上角排课。").foregroundStyle(.secondary)}
                        ForEach(rows){item in lesson(item,t,false)}
                    }
                    if !t.suspended.isEmpty {
                        Section("已停课 · 全学期"){
                            ForEach(t.suspended){item in lesson(item,t,true)}
                        }
                    }
                }.listStyle(.inset)
            } else {ContentUnavailableView("建立学期课表",systemImage:"calendar",description:Text("先选定第一周的周一，再按起止教学周批量排课。"))}
        }.padding(20)
        .onChange(of:store.searchTarget,initial:true){
            if let t=terms.first(where:{$0.id==store.searchTarget}){selected=t.id;week=0;store.searchTarget=nil}
        }
        .sheet(isPresented:$newTerm){TermForm{t in store.data.school.terms.insert(t,at:0);selected=t.id;week=0}}
        .sheet(isPresented:$adding){if let t=active {LessonForm(term:t,store:store){week=0}}}
        .sheet(item:$details){item in TaskSheet(store:store,original:item)}
        .sheet(item:$move){item in
            if let t=active {MoveClass(store:store,term:t,item:item,time:item.blockStart ?? Date()){week=0}}
        }
    }
    private func lesson(_ task:Todo,_ term:Term,_ suspended:Bool)->some View {
        let n=task.blockStart.map{term.number($0)} ?? -1
        return HStack(spacing:16){
            Text((1...term.weeks).contains(n) ? "第 \(n) 周":"学期外").foregroundStyle(.teal).frame(width:70)
            VStack(alignment:.leading,spacing:4){
                if let v=store.data.school.breaks.first(where:{$0.containsClass(task)}){Text(v.season.rawValue+"期间").foregroundStyle(v.season.color).font(.caption)}
                Text(task.title).font(.headline).strikethrough(task.completed != nil)
                if !task.notes.isEmpty{Text(task.notes).lineLimit(1).foregroundStyle(.secondary)}
            }
            Spacer()
            if let start=task.blockStart,let end=task.due {
                Text(start.formatted(.dateTime.month().day().weekday().hour().minute())+" – "+end.formatted(date:.omitted,time:.shortened)).monospacedDigit()
            }
            if suspended {
                Button("恢复"){store.data.resumeLesson(task.id,term:term.id);week=0}
                Button("补课"){move=task}
            } else {
                if task.steps.isEmpty {
                    Button("建立备课清单"){
                        if let i=store.data.items.firstIndex(where:{$0.id==task.id}){store.data.items[i].steps=Todo.prep.map{StepItem(title:$0)}}
                    }
                } else {Button("备课 \(task.steps.filter{$0.done}.count)/\(task.steps.count)"){details=task}}
                Button("详情"){details=task}
                if task.completed==nil {
                    if task.due != nil {Button("查看周历"){store.teachingTarget=task.id;store.module = .calendar}}
                    Button("调课"){move=task}
                    Button("停课"){store.data.suspendLesson(task.id)}
                }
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
            Text("首周周一 "+Civil.week(term.first).formatted(date:.abbreviated,time:.omitted))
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
    @State private var room=""
    @State private var first=1
    @State private var last=1
    @State private var interval=1
    @State private var weekday=1
    @State private var time=Date()
    @State private var minutes=90
    @State private var skipBreaks=true
    let done:()->Void
    var body:some View {
        let all=term.lessons(name,room:room,weekday:weekday,hour:time,length:minutes,range:first...max(first,last),strideBy:interval)
        let available=store.data.school.teachingDates(all,skip:true)
        let rows=skipBreaks ? available:all
        let overlaps=rows.filter{t in store.data.items.contains{!$0.trashed && $0.completed==nil && t.overlaps($0)}}.count
        return VStack(alignment:.leading,spacing:14){
            Text("排课 · "+term.name).font(.title2.bold())
            Form{
                TextField("课程名称",text:$name)
                TextField("教室",text:$room)
                Stepper("开始 · 第 \(first) 周",value:$first,in:1...term.weeks)
                Stepper("结束 · 第 \(last) 周",value:$last,in:1...term.weeks)
                Picker("频率",selection:$interval){Text("每周").tag(1);Text("隔周").tag(2)}
                Picker("星期",selection:$weekday){
                    ForEach(1...7,id:\.self){d in Text("周"+Habit.labels[d-1]).tag(d)}
                }
                DatePicker("开始时间",selection:$time,displayedComponents:.hourAndMinute)
                Stepper("时长 \(minutes) 分钟",value:$minutes,in:5...720,step:5)
            }
            if available.count<all.count {Toggle("跳过寒暑假内的 \(all.count-available.count) 节课",isOn:$skipBreaks)}
            if overlaps>0 {Text("\(overlaps) 节与其他日程重叠，请核对后再添加。").foregroundStyle(.orange)}
            Text("教学周编号不变，法定节假日请自行核对。").font(.caption)
            HStack{
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("添加 \(rows.count) 节"){var next=store.data;next.items.append(contentsOf:rows);if store.commit(next){done();dismiss()}}.disabled(name.isEmpty || last<first || rows.isEmpty)
            }
        }.padding(24).frame(width:450).onAppear{last=term.weeks}
    }
}
struct MoveClass:View {
    @ObservedObject var store:Store
    let term:Term
    let item:Todo
    @State var time:Date
    @Environment(\.dismiss) var dismiss
    let done:()->Void
    var body:some View {
        let makeup=term.suspended.contains{$0.id==item.id}
        return VStack(spacing:16){
            Text((makeup ? "补课 · ":"调课 · ")+item.title).font(.title2.bold())
            DatePicker("新开始时间",selection:$time)
            if let v=store.data.school.vacation(time){Text("新时间位于"+v.season.rawValue+"，请确认是否上课。").foregroundStyle(.orange)}
            HStack{
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("确认"){
                    if makeup {store.data.resumeLesson(item.id,term:term.id,at:time)}
                    else if let i=store.data.items.firstIndex(where:{$0.id==item.id}){store.data.items[i].schedule(time,minutes:item.minutes)}
                    done();dismiss()
                }
            }
        }.padding(22).frame(width:390)
    }
}
