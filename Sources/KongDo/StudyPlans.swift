import SwiftUI

struct ChapterPlanner:View {
    @ObservedObject var store:Store
    let bookID:UUID
    @State private var rows:[Chapter]
    @Environment(\.dismiss) var dismiss
    init(store:Store,book:Manuscript){
        self.store=store;bookID=book.id;_rows=State(initialValue:book.chapters ?? [])
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            StudyHeading("章节规划","MANUSCRIPT")
            Text("已写 \(rows.filter{$0.valid}.reduce(0){$0+$1.words}) 字  /  计划 \(rows.filter{$0.valid}.reduce(0){$0+$1.target}) 字").font(.title3)
            Text("章节记录独立核对，不重复计入每日字数。拖动列表行调整章节顺序。").foregroundStyle(.secondary)
            HStack{Text("章节名称");Spacer();Text("计划字数").frame(width:90);Text("已写字数").frame(width:90);Text("进度").frame(width:110)}.padding(.horizontal,20)
            List {
                ForEach($rows){$r in
                    HStack{
                        TextField("章节名称",text:$r.name)
                        TextField("目标",value:$r.target,format:.number).frame(width:90)
                        TextField("已写",value:$r.words,format:.number).frame(width:90)
                        ProgressView(value:Double(max(0,min(r.words,r.target))),total:Double(max(1,r.target))).frame(width:78)
                        Button{let id=r.id;rows.removeAll{$0.id==id}}label:{Image(systemName:"minus.circle")}.buttonStyle(.borderless)
                    }.padding(.vertical,5)
                }.onMove{rows.move(fromOffsets:$0,toOffset:$1)}
            }
            HStack{
                Button("增加章节"){rows.append(Chapter())}
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){
                    var data=store.data
                    guard let index=data.school.books.firstIndex(where:{$0.id==bookID}) else{return}
                    data.school.books[index].chapters=rows
                    if store.commit(data){dismiss()}
                }.disabled(!rows.allSatisfy{$0.valid}).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width:660,height:480)
    }
}

struct ReadingDesk:View {
    @ObservedObject var store:Store
    @State private var editing:Todo?
    @State private var detail:Todo?
    @State private var done=false
    var body:some View {
        let list=store.data.items.filter{!$0.trashed && $0.pages != nil && ($0.completed != nil)==done}.sorted{($0.due ?? .distantFuture)<($1.due ?? .distantFuture)}
        return VStack(alignment:.leading,spacing:16){
            HStack{
                Picker("状态",selection:$done){
                    Text("在读").tag(false)
                    Text("已读").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width:180)
                Text("共 \(list.count) 种").foregroundStyle(.secondary)
                Spacer()
                Button("添加文献",systemImage:"plus"){editing=Todo(title:"",labels:"阅读",pages:100)}.buttonStyle(.borderedProminent)
            }
            if list.isEmpty {
                ContentUnavailableView("文献阅读计划",systemImage:"books.vertical",description:Text("记录书目、进度与阅读期限。文献同步出现在任务清单，可关联科研项目并计时。"))
            } else {
                List(list){t in
                    let total=max(1,t.pages ?? 1)
                    let n=min(total,max(0,t.readPages ?? 0))
                    VStack(alignment:.leading,spacing:10){
                        HStack{
                            Button{detail=t}label:{Text(t.title).font(.folio(18)).lineLimit(2)}.buttonStyle(.plain)
                            Spacer()
                            if let due=t.due {Text(due.formatted(date:.abbreviated,time:.omitted)).foregroundStyle(.secondary)}
                            Button("登记进度"){editing=t}
                            Button(done ? "重新阅读":"标为已读"){
                                var data=store.data
                                if let i=data.items.firstIndex(where:{$0.id==t.id}){
                                    data.items[i].readPages=done ? 0:total
                                    data.setCompleted([t.id],!done)
                                    store.commit(data)
                                }
                            }
                        }
                        HStack{
                            ProgressView(value:Double(n),total:Double(total))
                            Text("\(n) / \(total) 页").monospacedDigit()
                        }
                    }.padding(.vertical,9)
                }
            }
        }.padding(20)
        .sheet(item:$detail){TaskSheet(store:store,original:$0)}
        .sheet(item:$editing){t in
            ReadingEditor(store:store,item:t,existing:store.data.items.contains{$0.id==t.id})
        }
    }
}

struct ReadingEditor:View {
    @ObservedObject var store:Store
    @State var item:Todo
    let existing:Bool
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            StudyHeading("阅读进度","READING")
            Form{
                TextField("书名或篇名",text:$item.title)
                if item.richNote==nil {TextField("作者、出处与笔记",text:$item.notes,axis:.vertical).lineLimit(2...5)}
                else {Text("请在任务详情中编辑富文本笔记。").font(.caption)}
                TextField("总页数",value:Binding(get:{item.pages ?? 1},set:{item.pages=$0}),format:.number)
                TextField("已读页数",value:Binding(get:{item.readPages ?? 0},set:{item.readPages=$0}),format:.number)
                Toggle("设定读完日期",isOn:Binding(get:{item.due != nil},set:{v in
                    item.due=v ? Date():nil
                    if !v {item.timed=false;item.lead=nil;item.cycle=nil;item.anchor=nil;item.extraRule=nil;item.remindAtStart=nil}
                }))
                if let d=Binding($item.due){DatePicker("读完日期",selection:d,displayedComponents:.date)}
            }
            HStack{
                Spacer()
                Button("取消"){dismiss()}
                Button("保存"){
                    var data=store.data
                    if existing {
                        guard let i=data.items.firstIndex(where:{$0.id==item.id}) else{return}
                        data.items[i]=item
                    } else {data.items.insert(item,at:0)}
                    if store.commit(data){dismiss()}
                }.disabled(!item.validReading || item.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width:460)
    }
}
extension Todo {
    var validReading:Bool {
        guard let pages else{return readPages==nil}
        return (1...10000000).contains(pages) && (0...pages).contains(readPages ?? 0)
    }
}
struct StudyMetrics:View {
    let report:WorkReport
    var body:some View {
        VStack(alignment:.leading,spacing:8){
            if !report.projectTime.isEmpty {
                Text("科研项目专注").font(.folio(19))
                ForEach(report.projectTime.indices,id:\.self){i in Text(report.projectTime[i])}
            }
            Text("学术成果").font(.folio(19))
            Text(report.outputs.isEmpty ? "在任务详情中选择成果类别，完成后按日期计入回顾。":report.outputs.joined(separator:"    ·    "))
            Text("已完成课程 \(report.finished.filter{$0.termID != nil}.count) 节    ·    已读文献 \(report.finished.filter{$0.pages != nil}.count) 种").foregroundStyle(.secondary)
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading).background(Color.accentColor.opacity(0.07),in:RoundedRectangle(cornerRadius:10))
    }
}

func researchChecks()throws{
    let legacy=Data(#"{"version":1,"groups":[],"items":[{"id":"AA621CE1-2031-4A0E-B05C-7847A3368819","title":"旧任务","timed":false,"priority":4,"notes":"","labels":"","steps":[],"trashed":false}],"academy":{"terms":[],"books":[{"id":"AA621CE1-2031-4A0E-B05C-7847A3368820","name":"旧稿","target":50000,"baseline":200,"daily":500,"log":{},"archived":false}],"templates":[]}}"#.utf8)
    let migrated=try JSONDecoder().decode(Archive.self,from:legacy).validated()
    precondition(migrated.items.first?.title=="旧任务" && migrated.school.books.first?.total==200)
    let day=Civil.week(Date())
    let phase=GoalPhase(title:"写作")
    let g=LongGoal(name:"科研",phases:[phase],research:true)
    let a=Todo(title:"搜集",due:day,phase:phase.id,pages:80,readPages:20)
    let b=Todo(title:"撰稿",due:Civil.plus(day,4),phase:phase.id,projectStart:day,predecessor:a.id,outputKind:"论文")
    precondition(!a.allows(b.id,in:[a,b]) && b.allows(a.id,in:[a,b]))
    precondition(b.plannedDay==day && b.finalDay==Civil.plus(day,4))
    let term=Term(first:day)
    var lesson=term.lessons("课程",room:"教室",weekday:1,hour:day,length:90,range:1...1,strideBy:1)[0]
    lesson.steps=Todo.prep.map{StepItem(title:$0,done:true)}
    let book=Manuscript(name:"书稿",baseline:1500,chapters:[Chapter(name:"导论",words:1000)])
    var data=Archive(items:[a,b,lesson],goals:[g],academy:Academy(terms:[term],books:[book]))
    data.suspendLesson(lesson.id)
    data.resumeLesson(lesson.id,term:term.id,at:Civil.plus(day,7))
    precondition(data.items.last!.prepared && term.number(data.items.last!.blockStart!)==2)
    data.setCompleted([a.id,b.id],true,now:day)
    data.focus=FocusBook(history:[FocusRun(kind:.up,taskID:b.id,title:b.title,limit:0,pieces:[DateInterval(start:day,duration:120)])])
    let report=WorkReport(data,.week,day,cutoff:Civil.plus(day,1))
    precondition(report.projectTime==["科研 · 02:00"])
    precondition(report.outputs==["论文 1 项"] && report.markdown.contains("论文 1 项"))
    precondition(WorkReport(data,.month,day,cutoff:Civil.plus(day,1)).outputs==report.outputs)
    precondition(g.tasks(data.items).count==2 && book.total==1500)
    let copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(data)).validated()
    precondition(data==copy && !Todo(title:"无效",pages:10,readPages:11).validReading)
    print("Research checks passed: phases, dependency cycle, Gantt dates, chapter totals, reading, lesson move, weekly and monthly output, JSON")
}
