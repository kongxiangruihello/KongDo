import SwiftUI

extension GoalPhase {
    var outlineName:String {parentID==nil ? title:"    ↳ "+title}
}
extension LongGoal {
    var validOutline:Bool {
        guard !phases.isEmpty else{return false}
        var root:UUID?
        for p in phases {
            if let parent=p.parentID {
                guard parent==root && parent != p.id else{return false}
            } else {root=p.id}
        }
        return true
    }
    func phaseName(_ phase:GoalPhase)->String {
        guard let id=phase.parentID,let root=phases.first(where:{$0.id==id}) else{return phase.title}
        return root.title+" › "+phase.title
    }
    func visiblePhases(_ folded:Set<UUID>)->[GoalPhase] {
        phases.filter{p in p.parentID.map{!folded.contains($0)} ?? true}
    }
    @discardableResult mutating func addChild(_ parent:UUID,title:String)->UUID? {
        guard let i=phases.firstIndex(where:{$0.id==parent && $0.parentID==nil}) else{return nil}
        let end=phases.dropFirst(i+1).firstIndex{$0.parentID==nil} ?? phases.count
        let child=GoalPhase(title:title,parentID:parent)
        phases.insert(child,at:end)
        return child.id
    }
    mutating func removePhase(_ id:UUID){
        guard phases.count>1 else{return}
        phases.removeAll{$0.id==id}
        for i in phases.indices where phases[i].parentID==id {phases[i].parentID=nil}
    }
    mutating func movePhase(_ source:UUID,to target:UUID)->Bool {
        guard source != target,let a=phases.firstIndex(where:{$0.id==source}),
              let b=phases.firstIndex(where:{$0.id==target}),
              phases[a].parentID==phases[b].parentID else{return false}
        if phases[a].parentID != nil {
            let row=phases.remove(at:a)
            phases.insert(row,at:b)
        } else {
            var roots=phases.filter{$0.parentID==nil}
            let groups=Dictionary(grouping:phases,by:{$0.parentID})
            guard let i=roots.firstIndex(where:{$0.id==source}),let j=roots.firstIndex(where:{$0.id==target}) else{return false}
            let root=roots.remove(at:i)
            roots.insert(root,at:j)
            phases=roots.flatMap{[$0]+(groups[$0.id] ?? [])}
        }
        return true
    }
    func totalsByPhase(_ tasks:[Todo])->[UUID:[Todo]] {
        let parents=Dictionary(uniqueKeysWithValues:phases.compactMap{p in p.parentID.map{(p.id,$0)}})
        var result=[UUID:[Todo]]()
        for task in tasks {
            guard let id=task.phase else{continue}
            result[id,default:[]].append(task)
            if let parent=parents[id]{result[parent,default:[]].append(task)}
        }
        return result
    }
}
struct SubphaseForm:View {
    let parent:GoalPhase
    let save:(String)->Void
    @State private var title=""
    @Environment(\.dismiss) private var dismiss
    var name:String {title.trimmingCharacters(in:.whitespacesAndNewlines)}
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            Text("添加子阶段").font(.folio(21))
            Text("所属阶段 · "+parent.title).foregroundStyle(.secondary)
            TextField("子阶段名称",text:$title)
            HStack{
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("添加"){save(name);dismiss()}.keyboardShortcut(.defaultAction).disabled(name.isEmpty)
            }
        }.padding(24).frame(width:390)
    }
}

@MainActor func subphaseChecks()throws {
    let now=Civil.cal.startOfDay(for:Date())
    let p=GoalPhase(title:"写作"),q=GoalPhase(title:"出版")
    var g=LongGoal(name:"新著",deadline:Civil.plus(now,-1),phases:[p,q])
    let a=g.addChild(p.id,title:"初稿")!
    let b=g.addChild(p.id,title:"修订")!
    let nested=g.addChild(a,title:"不允许")
    let moved=g.movePhase(a,to:b)
    let movedParent=g.movePhase(p.id,to:q.id)
    let crossed=g.movePhase(q.id,to:b)
    precondition(nested==nil && moved && movedParent && !crossed && g.validOutline)
    precondition(g.phases.map(\.id)==[q.id,p.id,b,a] && g.visiblePhases([p.id])==[q,p])
    let main=Todo(title:"提纲",due:now,phase:p.id)
    let child=Todo(title:"校对",due:now,completed:now,phase:a)
    let block=WorkBlock(start:now,minutes:30)
    let work=Todo(title:"修改",phase:b,blocks:[block])
    let db=Archive(items:[main,child,work],goals:[g])
    let totals=g.totalsByPhase(db.items)
    precondition(totals[p.id]?.count==3 && totals[a]?.count==1 && g.tasks(db.items).count==3)
    precondition(GanttGrid(g,db.items,.week,[p.id],now:now).rows.count==2)
    precondition(db.owner(of:child)==g && main.destinationFilter=="inbox" && child.destinationFilter=="done")
    precondition(main.calendarLink==main.id && work.calendarLink==block.id && child.calendarLink==nil)
    let summary=db.projectIndex(now:now)[0]
    precondition(summary.done==1 && summary.total==3 && summary.signal.rank==5)
    var copied=Archive()
    let pattern=ProjectPattern(g,db.items)
    _=pattern.instantiate(in:&copied,title:"重印",offset:7,folder:nil,alerts:false)
    let clone=copied.objectives[0]
    precondition(clone.validOutline && clone.phases[2].parentID==clone.phases[1].id && clone.phases[1].id != p.id)
    let restored=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(db)).validated()
    precondition(restored==db)
    var updated=db
    g.removePhase(p.id)
    updated.updateGoal(g)
    precondition(g.validOutline && g.phases.allSatisfy{$0.parentID==nil} && updated.items[0].phase==nil && updated.items[1]==child)
    var invalid=g
    invalid.phases[0].parentID=UUID()
    precondition(!invalid.validOutline)
    let folder=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString)
    defer{try? FileManager.default.removeItem(at:folder)}
    let device=Store(folder:folder)
    device.snapshot=db
    device.showListTask(child.id)
    precondition(device.listFilter=="done" && device.listSelection==child.id && device.module == .tasks)
    device.showSchedule(work)
    precondition(device.module == .calendar && device.calendarTarget==block.id)
    device.showProject(g.id)
    precondition(device.module == .goals && device.searchTarget==g.id)
    let live=FocusRun(kind:.tomato,taskID:main.id,title:main.title,limit:1500,since:Date())
    device.snapshot.focus=FocusBook(active:live)
    device.projectTimer(work.id)
    precondition(device.book.active==live)
    let projects=(0..<100).map{LongGoal(name:"项目 \($0)")}
    let tasks=(0..<10000).map{Todo(title:"任务 \($0)",phase:projects[$0%100].phases[0].id)}
    let large=Archive(items:tasks,goals:projects)
    let begin=Date()
    let index=large.projectIndex(now:now)
    precondition(index.count==100 && index.allSatisfy{$0.total==100})
    print("Subphase checks passed: reorder, collapse, totals, copy, promotion, backup, navigation, timer isolation. 100 projects / 10000 tasks indexed in \(Int(Date().timeIntervalSince(begin)*1000)) ms")
}
