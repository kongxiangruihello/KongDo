import SwiftUI

struct SearchEntry:Identifiable {
    var id:UUID
    var title:String
    var type:String
    var target:Module
    var details:String
    var hasMaterials=false
    func matches(_ scope:Int)->Bool {
        switch scope {
        case 1:return target == .tasks
        case 2:return hasMaterials
        case 3:return target == .academic || type=="课程"
        case 4:return target == .journal || target == .notes
        case 5:return target == .goals || target == .habits || type=="文献"
        default:return true
        }
    }
    static func find(_ query:String,in data:Archive)->[Self] {
        guard !query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return []}
        return matches(query,rows:catalog(data))
    }
    static func catalog(_ data:Archive)->[Self]{
        var hits=[Self]()
        hits.reserveCapacity(data.items.count)
        func add(_ id:UUID,_ title:String,_ type:String,_ target:Module,_ detail:String,_ attached:Bool=false){
            hits.append(Self(id:id,title:title,type:type,target:target,details:detail,hasMaterials:attached))
        }
        for note in data.activeNotes {add(note.id,note.name,"笔记",.notes,note.searchable)}
        for d in data.logs.keys.sorted(by:>) {
            if let log=data.logs[d] {add(log.id,dayTitle(d),"日志",.journal,log.lines(true).joined(separator:" "))}
        }
        for r in data.records {add(r.id,r.title,"成果",.academic,r.searchText)}
        let names=Dictionary(uniqueKeysWithValues:data.groups.map{($0.id,$0.name)})
        for g in data.objectives {add(g.id,g.name,"项目",.goals,g.note+" "+g.phases.map(\.title).joined(separator:" "))}
        for r in data.libraryRows {add(r.id,r.title,"项目资料",.goals,r.searchText,true)}
        for h in data.habits ?? [] {add(h.id,h.name,"习惯",.habits,h.rhythm.rawValue)}
        for b in data.school.books {add(b.id,b.name,"写作",.goals,"\(b.total) 字 "+(b.chapters ?? []).map(\.name).joined(separator:" "))}
        for t in data.school.terms {add(t.id,t.name,"学期",.academic,"\(t.weeks) 周")}
        for t in data.items where !t.trashed {
            if Task.isCancelled {return []}
            let kind=t.skipped != nil ? "已跳过":t.termID != nil ? "课程":t.completed != nil ? "已完成":t.pages != nil ? "文献":"待办"
            let detail=[t.list.flatMap{names[$0]} ?? "收集箱",t.labels,t.notes,t.steps.map(\.title).joined(separator:" ")].joined(separator:" ")
            let refs=t.materials.map{$0.name+" "+$0.address}.joined(separator:" ")
            let lesson=[t.subject,t.lessonPlan?.outline ?? "",t.classInfo?.location ?? ""].joined(separator:" ")
            add(t.id,t.title,kind,.tasks,lesson+" "+detail+" "+(t.outputKind ?? "")+" "+refs,!t.materials.isEmpty)
        }
        return hits
    }
    static func matches(_ query:String,rows:[Self])->[Self]{
        let tokens=query.split(whereSeparator:{$0.isWhitespace}).map(String.init)
        guard !tokens.isEmpty else{return []}
        let exact=query.trimmingCharacters(in:.whitespacesAndNewlines)
        var primary=[Self](),secondary=[Self]()
        for row in rows {
            if Task.isCancelled {return []}
            let titleMatch=row.title.localizedStandardContains(exact)
            if titleMatch && tokens.count==1 {primary.append(row);continue}
            let text=row.title+" "+row.type+" "+row.details
            guard tokens.allSatisfy({text.localizedStandardContains($0)}) else{continue}
            if titleMatch {primary.append(row)}else{secondary.append(row)}
        }
        return primary+secondary
    }
}
private actor SearchSession {
    private var source:Archive?
    private var rows=[SearchEntry]()
    func search(_ text:String,_ data:Archive)->[SearchEntry] {
        guard !Task.isCancelled else{return []}
        if source != data {
            let fresh=SearchEntry.catalog(data)
            guard !Task.isCancelled else{return []}
            rows=fresh;source=data
        }
        return SearchEntry.matches(text,rows:rows)
    }
}
private struct SearchRequest:Equatable {let query:String;let archive:Archive}
struct GlobalSearch:View {
    @ObservedObject var store:Store
    @State private var text=""
    @State private var session=SearchSession()
    @State private var searching=false
    @State private var results=[SearchEntry]()
    @State private var scope=0
    @State private var project:UUID?
    @State private var kind=""
    @State private var item:Todo?
    @State private var resourceHit:ProjectResource?
    @FocusState private var input:Bool
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack{
            HStack{
                Image(systemName:"magnifyingglass")
                TextField("搜索任务、附件、笔记、日志、成果、书稿、项目和习惯",text:$text).textFieldStyle(.plain).focused($input)
                if searching {ProgressView().controlSize(.small)}
                if !text.isEmpty {Button{ text="";input=true }label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).help("清空搜索")}
                Button("关闭"){dismiss()}.keyboardShortcut(.cancelAction)
            }.font(.title3)
            Divider()
            Picker("结果范围",selection:$scope){
                Text("全部").tag(0)
                Text("任务").tag(1)
                Text("含附件").tag(2)
                Text("教学与成果").tag(3)
                Text("日志与笔记").tag(4)
                Text("项目与习惯").tag(5)
            }.pickerStyle(.segmented).labelsHidden()
            HStack{
                Picker("项目",selection:$project){
                    Text("所有项目及未关联内容").tag(nil as UUID?)
                    ForEach(store.data.orderedProjects){g in Text(g.name).tag(Optional(g.id))}
                }
                Picker("类型",selection:$kind){
                    Text("所有类型").tag("")
                    ForEach(["笔记","项目","项目资料","待办","已完成","成果","课程","文献","写作","学期","日志","习惯"],id:\.self){name in Text(name).tag(name)}
                }
                Button("重置筛选"){project=nil;kind="";scope=0}
            }
            let keys=project.map{store.data.projectKeys($0)}
            let visible=results.filter{r in r.matches(scope) && (kind.isEmpty || kind==r.type) && (keys?.contains(r.id) ?? true)}
            List(visible){r in
                Button{
                    if r.target == .tasks {item=store.data.items.first{$0.id==r.id}}
                    else if let row=store.data.libraryRows.first(where:{$0.id==r.id}) {resourceHit=row}
                    else {
                        store.searchTarget=r.id
                        if r.type=="写作" {store.projectTool = .writing}
                        store.module=r.target
                        dismiss()
                    }
                }label:{
                    HStack{
                        Text(r.type).foregroundStyle(.teal).frame(width:55)
                        VStack(alignment:.leading){
                            Text(r.title).font(.headline)
                            Text(r.details).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Text("共 \(visible.count) 项 · 多个关键词用空格分隔").font(.caption)
        }.frame(width:680,height:480).padding(20)
        .onAppear{input=true}
        .task(id:SearchRequest(query:text,archive:store.data)){
            results=[]
            guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{searching=false;return}
            searching=true
            try? await Task.sleep(for:.milliseconds(120))
            guard !Task.isCancelled else{return}
            let found=await session.search(text,store.data)
            if !Task.isCancelled {results=found;searching=false}
        }
        .sheet(item:$resourceHit){ResourceEditor(store:store,row:$0)}
        .sheet(item:$item){t in
            if t.termID != nil {CourseFile(store:store,initial:t)} else {TaskSheet(store:store,original:t)}
        }
    }
}

extension Archive {
    func badges(_ now:Date)->[String:Int] {
        let day=Civil.cal.startOfDay(for:now)
        let next=Civil.plus(day,1),after=Civil.plus(day,2),week=Civil.plus(day,7)
        var result=[String:Int]()
        for task in items {
            if task.trashed {result["trash",default:0]+=1;continue}
            if task.skipped != nil {result["skipped",default:0]+=1;continue}
            if task.completed != nil {result["done",default:0]+=1;continue}
            result["all",default:0]+=1
            result[task.list?.uuidString ?? "inbox",default:0]+=1
            for tag in Set(task.tags){result["#"+tag,default:0]+=1}
            if let due=task.due {
                if due<day {result["late",default:0]+=1}
                else {
                    if due<week {result["week",default:0]+=1}
                    if due<next {result["today",default:0]+=1}
                    else if due<after {result["tomorrow",default:0]+=1}
                }
            }
            for rule in smart ?? [] where rule.accepts(task,now:now){result[rule.id.uuidString,default:0]+=1}
        }
        return result
    }
}

struct FilterDays {
    let today:Date
    let tomorrow:Date
    let after:Date
    let week:Date
    init(_ now:Date){
        let day=Civil.cal.startOfDay(for:now)
        today=day;tomorrow=Civil.plus(day,1);after=Civil.plus(day,2);week=Civil.plus(day,7)
    }
    func includes(_ t:Todo,_ key:String)->Bool{
        if !t.trashed && t.skipped != nil {return key=="skipped"}
        if t.trashed || t.completed != nil {return t.trashed ? key=="trash":key=="done"}
        switch key {
        case "today":return t.due.map{$0>=today && $0<tomorrow} ?? false
        case "tomorrow":return t.due.map{$0>=tomorrow && $0<after} ?? false
        case "late":return t.due.map{$0<today} ?? false
        case "week":return t.due.map{$0>=today && $0<week} ?? false
        default:return t.matches(key,"",now:today)
        }
    }
}
extension Todo {
    func containsAll(_ terms:[String])->Bool{
        terms.allSatisfy{token in
            title.localizedStandardContains(token) || labels.localizedStandardContains(token) ||
            skipped?.reason.localizedStandardContains(token)==true || notes.localizedStandardContains(token) || steps.contains{$0.title.localizedStandardContains(token)} || materials.contains{$0.name.localizedStandardContains(token) || $0.address.localizedStandardContains(token)}
        }
    }
}
