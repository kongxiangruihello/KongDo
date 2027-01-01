import SwiftUI

struct Chapter:Identifiable,Codable,Equatable {
    var id=UUID()
    var name=""
    var target=5000
    var words=0
    var valid:Bool {!name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && (1...100000000).contains(target) && (0...100000000).contains(words)}
}

extension Todo {
    static let outputs=["论文","著作","课题","报告","教材","其他成果"]
    static let prep=["确定教学目标","整理阅读材料","准备讲稿与课件","设计课堂讨论"]
    var prepared:Bool {!steps.isEmpty && steps.allSatisfy{$0.done}}
    var plannedDay:Date? {(projectStart ?? blockStart).map{Civil.cal.startOfDay(for:$0)}}
    var finalDay:Date? {due.map{Civil.cal.startOfDay(for:$0)}}
    func allows(_ proposed:UUID?,in tasks:[Todo])->Bool {
        var seen:Set<UUID>=[id]
        let map=Dictionary(tasks.map{($0.id,$0)},uniquingKeysWith:{a,_ in a})
        var cursor=proposed
        while let next=cursor {
            guard seen.insert(next).inserted else{return false}
            cursor=map[next]?.predecessor
        }
        return true
    }
}
extension WorkReport {
    var outputs:[String] {
        Todo.outputs.compactMap{kind in
            let n=finished.filter{$0.outputKind==kind}.count
            return n==0 ? nil:"\(kind) \(n) 项"
        }
    }
}

struct ProjectSchedule:View {
    @ObservedObject var store:Store
    let task:Todo
    let tasks:[Todo]
    @State private var start:Date
    @State private var end:Date
    @State private var previous:UUID?
    @Environment(\.dismiss) var dismiss
    init(store:Store,task:Todo,tasks:[Todo]){
        self.store=store;self.task=task;self.tasks=tasks
        _start=State(initialValue:task.plannedDay ?? task.finalDay ?? Date())
        _end=State(initialValue:task.finalDay ?? task.plannedDay ?? task.finalDay ?? Date())
        _previous=State(initialValue:tasks.contains{$0.id==task.predecessor} ? task.predecessor:nil)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            Text(task.title).font(.folio(20)).lineLimit(2)
            if task.milestone != true {DatePicker("计划开始",selection:$start,displayedComponents:.date)}
            DatePicker("截止日期",selection:$end,displayedComponents:.date).disabled(task.termID != nil)
            Picker("前置任务",selection:$previous){
                Text("无").tag(nil as UUID?)
                ForEach(tasks.filter{$0.id != task.id}){t in Text(t.title).tag(Optional(t.id))}
            }
            Text("截止日期同步到清单和日历。定时任务保留原截止时刻与时长，课程请在课表调课。").font(.caption).foregroundStyle(.secondary)
            let cycle = !task.allows(previous,in:store.data.items)
            let reversed=task.milestone != true && Civil.cal.startOfDay(for:start)>Civil.cal.startOfDay(for:end)
            if cycle || reversed {Text(cycle ? "请避免循环依赖":"开始日期不能晚于截止日期").foregroundStyle(.orange)}
            HStack{
                Spacer()
                Button("取消"){dismiss()}
                Button("保存"){
                    var next=store.data
                    guard let i=next.items.firstIndex(where:{$0.id==task.id}),next.items[i]==task else{return}
                    next.items[i].projectStart=task.milestone==true ? nil:Civil.cal.startOfDay(for:start)
                    next.items[i].predecessor=previous
                    if task.termID==nil {
                        let shift=Civil.cal.dateComponents([.day],from:task.finalDay ?? Civil.cal.startOfDay(for:end),to:Civil.cal.startOfDay(for:end)).day ?? 0
                        next.items[i].due=task.due.map{Civil.plus($0,shift)} ?? Civil.cal.startOfDay(for:end)
                        if shift != 0 {next.items[i].anchor=nil}
                    }
                    if store.commit(next){dismiss()}
                }.disabled(cycle || reversed).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width:440)
    }
}
