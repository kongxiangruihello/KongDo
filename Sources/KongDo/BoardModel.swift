import Foundation

struct Stage:Codable,Identifiable,Equatable {
    var id=UUID()
    var title:String
}
extension Todo {
    var lane:String {completed != nil ? "done":stage ?? "todo"}
}
extension Archive {
    var lanes:[String] { ["todo","doing"]+(stages ?? []).map{$0.id.uuidString}+["done"] }
    func laneTitle(_ id:String)->String {
        switch id {
        case "done":return "已完成"
        case "doing":return "进行中"
        default:return stages?.first{$0.id.uuidString==id}?.title ?? "待处理"
        }
    }
    mutating func removeStage(_ id:String){
        stages?.removeAll{$0.id.uuidString==id}
        for i in items.indices where items[i].stage==id {items[i].stage=nil}
    }
    mutating func place(_ id:UUID,in lane:String,before target:UUID?=nil){
        guard let i=items.firstIndex(where:{$0.id==id}),!items[i].trashed,id != target else{return}
        guard lanes.contains(lane) else{return}
        if lane=="done" {setCompleted([id],true)}
        else {items[i].completed=nil;items[i].stage=lane=="todo" ? nil:lane}
        if let target,items.contains(where:{$0.id==target}) {
            let moving=items.remove(at:i)
            if let j=items.firstIndex(where:{$0.id==target}){items.insert(moving,at:j)}
            else {items.append(moving)}
        }
    }
}
func boardChecks() throws {
    let day=Civil.cal.startOfDay(for:Date())
    let t=Todo(title:"课程",due:day,priority:2,cycle:.weekly)
    let b=Todo(title:"阅读",due:Civil.plus(day,1))
    precondition(String(Module.allCases.map(\.shortcut))=="012456789j")
    precondition(Module(rawValue:"四象限")==nil)
    let stage=Stage(title:"复核")
    var a=Archive(items:[t,b],stages:[stage])
    a.items[0].manualQuadrant=2
    let prior=a
    a.place(b.id,in:"1",before:t.id)
    precondition(a==prior)
    a.place(b.id,in:"todo",before:t.id)
    precondition(a.items[0]==b && a.items[1].priority==2 && a.items[1].due==day)
    a.place(t.id,in:stage.id.uuidString)
    let saved=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(a)).validated()
    precondition(saved==a && saved.items[1].lane==stage.id.uuidString)
    a.place(t.id,in:"done")
    a.place(t.id,in:"done")
    precondition(a.items.count==3 && a.items[1].lane=="done" && a.items[2].lane=="todo")
    a.removeStage(stage.id.uuidString)
    a.place(t.id,in:"doing")
    precondition(a.items[1].completed==nil && a.items[1].lane=="doing")
    print("Boards: shortcuts, legacy data, ordering, persistence, completion, recurrence and reopening passed")
}
