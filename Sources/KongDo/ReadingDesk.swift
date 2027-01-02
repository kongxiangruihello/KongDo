import SwiftUI

// A single entry per view keeps transient selection and hover changes cheap.
// Store discards both entries whenever a new archive is assigned.
struct ListRequest:Equatable {
    let filter:String
    let search:String
    let priority:Bool
    let date:Date
    let zone:TimeZone
}
final class DeskProjection {
    private var tasks:(ListRequest,[Todo])?
    private var desk:(Date,TimeZone,TodayPlan)?
    private(set) var scans=0
    func clear(){tasks=nil;desk=nil}
    func rows(_ key:ListRequest,build:()->[Todo])->[Todo]{
        if let tasks,tasks.0==key {return tasks.1}
        let result=build()
        tasks=(key,result);scans+=1
        return result
    }
    func plan(_ data:Archive,now:Date)->TodayPlan {
        let zone=TimeZone.current
        if let desk,desk.0==now,desk.1==zone {return desk.2}
        let plan=TodayPlan(data,now:now)
        desk=(now,zone,plan);scans+=1
        return plan
    }
}

extension Module {
    static func moving(_ source:Module,before destination:Module,in raw:String)->String {
        var list=sequence(raw)
        guard source != destination else{return raw}
        list.removeAll{$0==source}
        guard let index=list.firstIndex(of:destination) else{return raw}
        list.insert(source,at:index)
        return list.map(\.rawValue).joined(separator:"|")
    }
}

@MainActor func readingDeskChecks()throws {
    let now=Date()
    let store=Store(deferred:true)
    let rows=(0..<12000).map{Todo(title:String($0))}
    let request=ListRequest(filter:"today",search:"",priority:false,date:now,zone:.current)
    store.snapshot=Archive(items:rows)
    for _ in 0..<100 {
        let list=store.projection.rows(request){store.snapshot.items}
        precondition(list.count==12000)
        _=store.projection.plan(store.snapshot,now:now)
    }
    precondition(store.projection.scans==2)
    store.snapshot=Archive()
    let empty=store.projection.rows(request){store.snapshot.items}
    precondition(empty.isEmpty && store.projection.scans==3)
    let order=Module.moving(.notes,before:.tasks,in:"首页|清单|教学与成果")
    precondition(Module.sequence(order).prefix(3).elementsEqual([.overview,.notes,.tasks]))
    precondition(Set(Module.sequence(order)).count==Module.allCases.count)
    print("Reading desk passed: 12000 tasks, 100 redraws, 2 scans, invalidation and rail ordering")
}
