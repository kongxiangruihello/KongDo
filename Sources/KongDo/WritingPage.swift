import SwiftUI

struct WritingPage:View {
    @ObservedObject var store:Store
    @State private var editing:Manuscript?
    @State private var chapters:Manuscript?
    @State private var chapterMode=false
    @State private var output:OutputRecord?
    @State private var selected:UUID?
    @State private var day=Date()
    @State private var amount=0
    @State private var archived=false
    var books:[Manuscript]{store.data.school.books.filter{$0.archived==archived}}
    var active:Manuscript? {books.first{$0.id==selected} ?? books.first}
    func reload(){amount=active?.log[Habit.key(day)] ?? 0}
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            HStack {
                Picker("项目",selection:Binding(get:{active?.id},set:{selected=$0})){
                    if books.isEmpty {Text("暂无项目").tag(nil as UUID?)}
                    ForEach(books){book in Text(book.name).tag(Optional(book.id))}
                }.frame(width:300)
                Toggle("查看归档",isOn:$archived)
                Spacer()
                if let book=active {
                    Menu("登记成果"){
                        ForEach(store.data.records.filter{$0.link==book.id}){r in
                            Button("编辑 · "+r.title){output=r}
                        }
                        Button("新建著作成果"){output=book.outputDraft()}
                    }.fixedSize()
                    Button("章节规划"){chapters=book};Button("编辑"){editing=book}}
                Button("新建写作项目"){editing=Manuscript()}.buttonStyle(.borderedProminent)
            }
            if let book=active {
                VStack(alignment:.leading,spacing:12){
                    Text(book.name).font(.folio(24)).lineLimit(2)
                    WritingStats(book:book)
                    ProgressView(value:Double(min(book.target,book.total)),total:Double(book.target))
                    HStack {
                        Text("\(book.total) / \(book.target) 字").font(.title3.bold())
                        Spacer()
                        if book.total>=book.target {Text("已达标")}
                        else if let date=book.estimate(Date()){Text("预计完成 "+date.formatted(date:.abbreviated,time:.omitted))}
                        else {Text("暂无可用预测")}
                    }
                    Text("按近 14 个自然日的平均增量估算，未记录的日期按零字计算。").font(.caption).foregroundStyle(.secondary)
                }.padding(20).background(.teal.opacity(0.08),in:RoundedRectangle(cornerRadius:16))
                if !archived {
                    HStack{
                        DatePicker("记录日期",selection:$day,in:...Date(),displayedComponents:.date)
                        if !chapterMode {
                        TextField("当日字数",value:$amount,format:.number).frame(width:110)
                        Text("字 · 每日目标 \(book.daily) 字")
                        Spacer()
                        Button("保存当日总量"){
                            if let i=store.data.school.books.firstIndex(where:{$0.id==book.id}){
                                store.data.school.books[i].log[Habit.key(day)]=amount==0 ? nil:amount
                            }
                        }.disabled(!(0...1000000).contains(amount))
                        }
                    }
                }
                HStack{
                    Picker("进度",selection:$chapterMode){
                        Text("每日记录").tag(false)
                        Text("章节进度").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width:190)
                    if !archived {
                        Text(chapterMode ? "「记字数」同时增加章节与当日总量。":"保存会替换所选日期的总量，填 0 可清除。章节数字不变。").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if chapterMode {
                    ChapterProgress(store:store,book:book,date:day,saved:reload)
                } else {
                List(book.log.keys.sorted(by:>),id:\.self){key in
                    let n=book.log[key] ?? 0
                    HStack{
                        Text(String(format:"%04d-%02d-%02d",key/10000,key/100%100,key%100))
                        ProgressView(value:Double(min(book.daily,n)),total:Double(book.daily))
                        Text("\(n) 字").frame(width:120,alignment:.trailing)
                        if n>=book.daily {Image(systemName:"checkmark.seal.fill").foregroundStyle(.teal)}
                    }.padding(.vertical,7)
                }
                }
            } else {ContentUnavailableView("暂无写作项目",systemImage:"book.closed",description:Text("为书稿、论文设置总字数和每日目标。"))}
        }.padding(20)
        .onChange(of:active?.id,initial:true){reload()}
        .onChange(of:day){reload()}
        .onChange(of:store.searchTarget,initial:true){
            if let b=store.data.school.books.first(where:{$0.id==store.searchTarget}) {archived=b.archived;selected=b.id;store.searchTarget=nil}
        }
        .onChange(of:active?.log[Habit.key(day)]){reload()}
        .sheet(item:$output){record in OutputEditor(store:store,value:record)}
        .sheet(item:$chapters){b in ChapterPlanner(store:store,book:b)}
        .sheet(item:$editing){book in
            BookEditor(book:book){v in
                if let i=store.data.school.books.firstIndex(where:{$0.id==v.id}) {store.data.school.books[i]=v}
                else {store.data.school.books.append(v)}
                selected=v.id;archived=v.archived
            }
        }
    }
}
struct BookEditor:View {
    @State var book:Manuscript
    @Environment(\.dismiss) var dismiss
    let save:(Manuscript)->Void
    var body:some View {
        VStack(spacing:16){
            Form {
                TextField("项目名称",text:$book.name)
                TextField("计划总字数",value:$book.target,format:.number)
                TextField("开始记录前已有字数",value:$book.baseline,format:.number)
                TextField("每日目标",value:$book.daily,format:.number)
                Toggle("归档",isOn:$book.archived)
            }
            HStack{
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){save(book);dismiss()}.disabled(book.name.isEmpty || !book.valid)
            }
        }.padding(24).frame(width:400)
    }
}
struct TemplatesPage:View {
    @ObservedObject var store:Store
    @State private var remove:UUID?
    @State private var created:Todo?
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            Text("在任务详情中点“存为模板”，即可重复使用标题、备注、标签、优先级和子任务。").foregroundStyle(.secondary)
            List(store.data.school.templates){t in
                HStack{
                    VStack(alignment:.leading,spacing:5){
                        Text(t.title).font(.headline)
                        Text("\(t.steps.count) 个步骤 · P\(t.priority) "+t.labels).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("创建到收集箱"){
                        let task=t.asTemplate()
                        store.data.items.insert(task,at:0)
                        created=task
                    }
                    Button("删除模板"){remove=t.id}
                }.padding(.vertical,10)
            }
        }.padding(20).sheet(item:$created){t in TaskSheet(store:store,original:t)}
        .alert("删除模板？已创建的任务会保留。",isPresented:Binding(get:{remove != nil},set:{if !$0{remove=nil}})){
            Button("取消",role:.cancel){}
            Button("删除",role:.destructive){if let id=remove {store.data.school.templates.removeAll{$0.id==id}}}
        }
    }
}
extension Dashboard {
    var academicPanel:some View {
        let goals=store.data.objectives.filter{!$0.archived}
        let books=store.data.school.books.filter{!$0.archived}
        return VStack(alignment:.leading,spacing:12){
            HStack{
                HStack{Image(systemName:"book.closed").foregroundStyle(Color.accentColor).frame(width:30,height:30).background(Color.accentColor.opacity(0.1),in:RoundedRectangle(cornerRadius:9));Text("项目与写作").font(.folio(19))}
                Spacer()
                Button("项目"){store.module = .goals}
                Button("写作"){store.projectTool = .writing;store.module = .goals}
            }
            Divider()
            if goals.isEmpty && books.isEmpty {Text("设置项目目标或写作项目后可在这里查看进度。").foregroundStyle(.secondary)}
            DashboardProjects(store:store,now:now)
            ForEach(Array(books.prefix(3))){b in
                HStack{Text(b.name);Spacer();Text("\(b.total) / \(b.target) 字")}
                ProgressView(value:Double(min(b.total,b.target)),total:Double(b.target))
                Text("今日 \(b.log[Habit.key(Date())] ?? 0) / \(b.daily) 字").font(.caption).foregroundStyle(.secondary)
            }
        }.deskCard()
    }
}
