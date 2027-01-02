import Foundation

struct ProjectFolder:Identifiable,Equatable,Codable {
    var id=UUID()
    var name:String
}

extension Archive {
    var folders:[ProjectFolder] {projectFolders ?? []}

    mutating func clearMissingFolders(){
        let valid=Set(folders.map(\.id))
        guard var rows=goals else{return}
        for i in rows.indices {
            if let f=rows[i].folderID,!valid.contains(f){rows[i].folderID=nil}
        }
        goals=rows
    }
    mutating func removeFolder(_ id:UUID){
        projectFolders=folders.filter{$0.id != id}
        clearMissingFolders()
    }
    var orderedProjects:[LongGoal] {
        objectives.sorted{ a,b in
            if (a.featured==true) != (b.featured==true){return a.featured==true}
            return (a.position ?? Int.max)<(b.position ?? Int.max)
        }
    }
    // Only change slots belonging to the visible subset. Persist rank for cloud merges.
    mutating func reorderProject(_ from:UUID,_ to:UUID,visible:[UUID])->Bool {
        var rows=orderedProjects
        let allowed=Set(visible)
        let slots=rows.indices.filter{allowed.contains(rows[$0].id)}
        var group=slots.map{rows[$0]}
        guard from != to,let a=group.firstIndex(where:{$0.id==from}),
              let b=group.firstIndex(where:{$0.id==to}),
              (group[a].featured==true)==(group[b].featured==true) else{return false}
        let moving=group.remove(at:a)
        group.insert(moving,at:b)
        for (i,g) in zip(slots,group){rows[i]=g}
        for i in rows.indices {rows[i].position=i}
        goals=rows
        return true
    }
    func projectIndex(now:Date)->[ProjectSummary] {
        var map=[UUID:[Todo]]()
        for t in items where !t.trashed {
            if let id=t.phase {map[id,default:[]].append(t)}
        }
        let today=Civil.cal.startOfDay(for:now)
        return orderedProjects.map { g in
            let tasks=g.phases.flatMap{map[$0.id] ?? []}
            return ProjectSummary(g,tasks,today)
        }
    }
}

struct ProjectSummary:Identifiable {
    let goal:LongGoal
    var id:UUID {goal.id}
    let done:Int
    let total:Int
    let next:String?
    let status:String
    let signal:ProjectSignal
    let remaining:Int?
    var late:Bool {status != "已完成" && (remaining ?? 0)<0}
    var soon:Bool {status != "已完成" && (0...6).contains(remaining ?? -1)}
    var ratio:Double {total>0 ? Double(done)/Double(total) : 0}
    init(_ g:LongGoal,_ tasks:[Todo],_ today:Date){
        goal=g
        signal=ProjectSignal.evaluate(g,tasks,today:today)
        total=tasks.count
        let pending=tasks.filter{$0.isPending}
        done=tasks.filter{$0.completed != nil}.count
        next=pending.min{($0.due ?? .distantFuture)<($1.due ?? .distantFuture)}?.title
        remaining=g.deadline.flatMap{Civil.cal.dateComponents([.day],from:today,to:Civil.cal.startOfDay(for:$0)).day}
        status=g.stateName ?? (!tasks.isEmpty && done==tasks.count ? "已完成":"进行中")
    }
}

func projectDeskChecks() throws {
    let f=ProjectFolder(name:"研究")
    let today=Civil.cal.startOfDay(for:Date())
    let a=LongGoal(name:"甲",deadline:Civil.plus(today,-1),folderID:f.id)
    let b=LongGoal(name:"乙",deadline:today,featured:true)
    let c=LongGoal(name:"丙",deadline:Civil.plus(today,7))
    var task=Todo(title:"修订")
    task.phase=a.phases[0].id
    var db=Archive(items:[task],goals:[a,b,c],projectFolders:[f])
    let rows=db.projectIndex(now:today)
    precondition(rows.map(\.id)==[b.id,a.id,c.id] && rows[0].soon && rows[1].late && !rows[2].soon)
    let ids=rows.map(\.id)
    let cross=db.reorderProject(a.id,b.id,visible:ids)
    let moved=db.reorderProject(a.id,c.id,visible:ids)
    precondition(!cross && moved && db.orderedProjects.map(\.id)==[b.id,c.id,a.id])
    let copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(db)).validated()
    precondition(copy==db)
    db.removeFolder(f.id)
    db.items[0].completed=today
    let last=db.projectIndex(now:today).last!
    precondition(last.goal.folderID==nil && last.done==1 && !last.late && last.status=="已完成")
    var merge=ArchiveMerge()
    let merged=try merge.combine(copy,copy,db)
    precondition(merged.folders.isEmpty && merged.orderedProjects.last?.id==a.id && merged.items==db.items)
    print("Project workspace verified: pin, sort, dates, progress, folders, archive and merge")
}
