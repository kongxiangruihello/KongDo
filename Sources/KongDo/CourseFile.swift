import SwiftUI

struct LessonPlan:Codable,Equatable {
    var topic=""
    var outline=""
    var taught=""
    var reflection=""
}
extension Todo {
    var subject:String {lessonPlan?.topic.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""}
    var courseTime:String {
        guard let a=blockStart,let b=due else{return "未排时间"}
        return BellPeriod.clock(BellPeriod.minute(a))+"–"+BellPeriod.clock(BellPeriod.minute(b))
    }
}

struct CourseFile:View {
    @ObservedObject var store:Store
    let initial:Todo
    @State private var selection:UUID?
    @State private var page=0
    @State private var drafts=[UUID:LessonPlan]()
    @State private var baseline=[UUID:LessonPlan]()
    @State private var task:Todo?
    @State private var problem=""
    @Environment(\.dismiss) private var dismiss
    init(store:Store,initial:Todo,startPage:Int=0){
        self.store=store
        self.initial=initial
        _page=State(initialValue:startPage)
    }
    private var sessions:[Todo] {
        store.data.items.filter{!$0.trashed && $0.termID==initial.termID && $0.courseName==initial.courseName}
            .sorted{($0.blockStart ?? .distantFuture)<($1.blockStart ?? .distantFuture)}
    }
    private func field(_ t:Todo,_ path:WritableKeyPath<LessonPlan,String>)->Binding<String>{
        Binding(get:{(drafts[t.id] ?? t.lessonPlan ?? LessonPlan())[keyPath:path]},set:{text in
            if baseline[t.id]==nil {baseline[t.id]=t.lessonPlan ?? LessonPlan()}
            var next=drafts[t.id] ?? t.lessonPlan ?? LessonPlan()
            next[keyPath:path]=text
            if next==baseline[t.id] {drafts[t.id]=nil;baseline[t.id]=nil}
            else {drafts[t.id]=next}
        })
    }
    private func save(){
        var db=store.data
        for (id,plan) in drafts {
            guard let i=db.items.firstIndex(where:{$0.id==id && !$0.trashed}),
                  (db.items[i].lessonPlan ?? LessonPlan())==baseline[id] else{
                problem="课程已在其他位置更改，请保留输入内容后重新打开。";return
            }
            db.items[i].lessonPlan=plan
        }
        if drafts.isEmpty || store.commit(db){dismiss()}else{problem="保存失败，请重试。"}
    }
    private func caption(_ term:Term,_ date:Date)->String{
        let n=term.number(date)
        let label=(1...term.weeks).contains(n) ? "第 \(n) 周":"学期外"
        return label+" · "+date.formatted(.dateTime.month().day().weekday())
    }
    private func lessonList(_ rows:[Todo],term:Term?,current:Todo?)->some View {
        VStack(alignment:.leading,spacing:10){
            Text((term?.name ?? "")+" · 共 "+String(rows.count)+" 次").font(.headline)
            ScrollViewReader{proxy in
                ScrollView{
                    LazyVStack(spacing:6){
                        ForEach(rows){row in
                            Button{selection=row.id}label:{
                                VStack(alignment:.leading,spacing:5){
                                    if let date=row.blockStart,let term {
                                        Text(caption(term,date)).foregroundStyle(.secondary).font(.caption)
                                    }
                                    Text(drafts[row.id]?.topic ?? (row.subject.isEmpty ? "未填写主题":row.subject)).lineLimit(2).font(.headline)
                                    HStack{
                                        Text(row.courseTime).monospacedDigit()
                                        Spacer()
                                        if !row.materials.isEmpty {Image(systemName:"paperclip")}
                                        if row.completed != nil {Image(systemName:"checkmark.circle.fill").foregroundStyle(.teal)}
                                    }.font(.caption)
                                }.padding(10).frame(maxWidth:.infinity,alignment:.leading)
                                    .background(row.classColor.opacity(current?.id==row.id ? 0.19:0.045),in:RoundedRectangle(cornerRadius:9))
                            }.buttonStyle(.plain).id(row.id)
                        }
                    }
                }.onAppear{proxy.scrollTo(initial.id,anchor:.center)}
            }
        }.frame(width:230)
    }
    var body:some View {
        let rows=sessions
        let term=store.data.school.terms.first{$0.id==initial.termID}
        let current=rows.first{$0.id==(selection ?? initial.id)} ?? rows.first
        VStack(spacing:14){
            HStack{
                StudyHeading("课程档案","COURSE FILE")
                Text(initial.title).font(.folio(19)).lineLimit(1)
                Spacer()
                if !drafts.isEmpty {Text("待保存 \(drafts.count) 讲").foregroundStyle(.secondary)}
                Button(drafts.isEmpty ? "关闭":"放弃文字修改"){dismiss()}
                Button("保存并关闭"){save()}.buttonStyle(.borderedProminent).keyboardShortcut("s",modifiers:.command)
            }
            if !problem.isEmpty {Text(problem).foregroundStyle(.orange)}
            Divider()
            HStack(alignment:.top,spacing:16){
                lessonList(rows,term:term,current:current)
                Divider()
                if let row=current {
                    VStack(alignment:.leading,spacing:13){
                        HStack{
                            Text(row.classPlace).lineLimit(1)
                            Spacer()
                            Button("任务与备课清单"){task=row}
                        }
                        Picker("内容",selection:$page){
                            Text("教学大纲").tag(0)
                            Text("备课资料 · \(row.materials.count)").tag(1)
                            Text("课堂记录").tag(2)
                        }.pickerStyle(.segmented).labelsHidden()
                        if page==1 {
                            Text("资料关联即时保存，可直接打开讲稿、课件和文献。").font(.caption).foregroundStyle(.secondary)
                            TaskMaterials(task:Binding(get:{store.data.items.first{$0.id==row.id} ?? row},set:{updated in
                                if let i=store.data.items.firstIndex(where:{$0.id==row.id}){store.data.items[i].resources=updated.resources}
                            }),store:store).id(row.id)
                        } else if page==0 {
                            Text("本讲主题").font(.headline)
                            TextField("例如　第八讲 · 宋代理学的兴起",text:field(row,\.topic)).font(.title3)
                            Text("教学内容与目标").font(.headline)
                            TextEditor(text:field(row,\.outline)).font(.body).border(Color.secondary.opacity(0.18)).id(row.id)
                        } else {
                            Text("实际授课内容").font(.headline)
                            TextEditor(text:field(row,\.taught)).font(.body).border(Color.secondary.opacity(0.18)).id(row.id)
                            Text("课后反思与下次调整").font(.headline)
                            TextEditor(text:field(row,\.reflection)).font(.body).border(Color.secondary.opacity(0.18)).id(row.id)
                            Text("课堂记录仅保存在本次课，不随课程复制或课表导出。").foregroundStyle(.secondary).font(.caption)
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }
            }
        }.padding(22).frame(width:850,height:590).interactiveDismissDisabled(!drafts.isEmpty)
        .sheet(item:$task){row in TaskSheet(store:store,original:row)}
    }
}

struct LessonAgenda {
    let today:[Todo]
    let next:Todo?
    init(_ data:Archive,_ now:Date){
        let day=Civil.cal.startOfDay(for:now),limit=Civil.plus(day,1)
        var upcoming:Todo?,earliest=Date.distantFuture,rows=[Todo]()
        for t in data.items where !t.trashed && t.termID != nil {
            guard let date=t.blockStart,date>=day else{continue}
            if date<limit {rows.append(t)}
            if date>now && date<earliest && t.completed==nil {upcoming=t;earliest=date}
        }
        today=rows.sorted{$0.blockStart!<$1.blockStart!}
        next=upcoming
    }
    static func countdown(_ t:Todo,_ now:Date)->String {
        guard let a=t.blockStart else{return ""}
        if t.completed != nil {return "已授课"}
        if a<=now {return (t.due ?? now)>now ? "上课中":"已结束"}
        let minutes=Int(ceil(a.timeIntervalSince(now)/60))
        if minutes>=1440 {return a.formatted(.dateTime.month().day().weekday())}
        return minutes>=60 ? "\(minutes/60) 小时 \(minutes%60) 分钟后":"\(minutes) 分钟后"
    }
}
struct LessonRibbon:View {
    let agenda:LessonAgenda
    let now:Date
    let open:(Todo)->Void
    var body:some View {
        if !agenda.today.isEmpty || agenda.next != nil {
            VStack(spacing:10){
                ForEach(agenda.today){row in line(row,row.id==agenda.next?.id ? "今日下一节":"今日课程")}
                if let next=agenda.next,!agenda.today.contains(where:{$0.id==next.id}) {line(next,"下一节课")}
            }.padding(14).background(Color.accentColor.opacity(0.06),in:RoundedRectangle(cornerRadius:12))
        }
    }
    private func line(_ row:Todo,_ name:String)->some View {
        Button{open(row)}label:{
            HStack(spacing:14){
                Capsule().fill(row.classColor).frame(width:4,height:26)
                Text(name).font(.folio(16))
                Text(row.courseTime).monospacedDigit()
                Text(row.title+(row.subject.isEmpty ? "":" · "+row.subject)).lineLimit(2)
                Spacer()
                Text(row.classPlace).foregroundStyle(.secondary).lineLimit(1)
                Text(LessonAgenda.countdown(row,now)).foregroundStyle(Color.accentColor)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).help("打开课程档案")
    }
}
