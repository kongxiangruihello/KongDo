import SwiftUI

struct SearchEntry:Identifiable {
    var id:UUID
    var title:String
    var type:String
    var target:Module
    var details:String
    static func find(_ query:String,in data:Archive)->[Self] {
        let tokens=query.split(whereSeparator:{$0.isWhitespace}).map(String.init)
        guard !tokens.isEmpty else{return []}
        var hits=[Self]()
        func add(_ id:UUID,_ title:String,_ type:String,_ target:Module,_ detail:String){
            let text=title+" "+type+" "+detail
            if tokens.allSatisfy({text.localizedStandardContains($0)}){
                hits.append(Self(id:id,title:title,type:type,target:target,details:detail))
            }
        }
        let names=Dictionary(uniqueKeysWithValues:data.groups.map{($0.id,$0.name)})
        for g in data.objectives {add(g.id,g.name,"目标",.goals,g.note+" "+g.phases.map(\.title).joined(separator:" "))}
        for h in data.habits ?? [] {add(h.id,h.name,"习惯",.habits,h.rhythm.rawValue)}
        for b in data.school.books {add(b.id,b.name,"写作",.academic,"\(b.total) 字")}
        for t in data.school.terms {add(t.id,t.name,"学期",.academic,"\(t.weeks) 周")}
        for t in data.items where !t.trashed {
            let kind=t.completed != nil ? "已完成":t.termID==nil ? "待办":"课程"
            let detail=[t.list.flatMap{names[$0]} ?? "收集箱",t.labels,t.notes,t.steps.map(\.title).joined(separator:" ")].joined(separator:" ")
            add(t.id,t.title,kind,.tasks,detail)
        }
        return hits
    }
}
struct GlobalSearch:View {
    @ObservedObject var store:Store
    @State private var text=""
    @State private var results=[SearchEntry]()
    @State private var item:Todo?
    @FocusState private var input:Bool
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack{
            HStack{
                Image(systemName:"magnifyingglass")
                TextField("搜索任务、备注、标签、子任务、课程、目标、习惯和书稿",text:$text).textFieldStyle(.plain).focused($input)
                Button("关闭"){dismiss()}.keyboardShortcut(.cancelAction)
            }.font(.title3)
            Divider()
            List(results){r in
                Button{
                    if r.target == .tasks {item=store.data.items.first{$0.id==r.id}}
                    else {
                        store.searchTarget=r.id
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
            Text("共 \(results.count) 项 · 多个关键词用空格分隔").font(.caption)
        }.frame(width:680,height:480).padding(20)
        .onAppear{input=true}
        .task(id:text){
            try? await Task.sleep(for:.milliseconds(160))
            guard !Task.isCancelled else{return}
            let data=store.data,q=text
            let matches=await Task.detached(priority:.userInitiated){SearchEntry.find(q,in:data)}.value
            if !Task.isCancelled {results=matches}
        }
        .sheet(item:$item){t in TaskSheet(store:store,original:t)}
    }
}

extension Archive {
    func badges(_ now:Date)->[String:Int] {
        let day=Civil.cal.startOfDay(for:now)
        let next=Civil.plus(day,1),after=Civil.plus(day,2),week=Civil.plus(day,7)
        var result=[String:Int]()
        for task in items {
            if task.trashed {result["trash",default:0]+=1;continue}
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
