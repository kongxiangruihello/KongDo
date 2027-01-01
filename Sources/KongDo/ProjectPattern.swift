import Foundation

extension Archive {
    var patterns:[ProjectPattern]{projectTemplates ?? []}
}
extension LongGoal {
    mutating func movePhase(_ source:UUID,to target:UUID)->Bool {
        guard source != target,let a=phases.firstIndex(where:{$0.id==source}),
              let b=phases.firstIndex(where:{$0.id==target}) else{return false}
        let value=phases.remove(at:a)
        phases.insert(value,at:b)
        return true
    }
}
extension Todo {
    // A missing or reassigned parent never hides the remaining task.
    static func projectRows(_ rows:[Todo])->[Todo] {
        let parents=Set(rows.filter{$0.projectParent==nil}.map(\.id))
        var children=[UUID:[Todo]]()
        var roots=[Todo]()
        for t in rows {
            if let id=t.projectParent,parents.contains(id){children[id,default:[]].append(t)}
            else {roots.append(t)}
        }
        return roots.flatMap{[$0]+(children[$0.id] ?? [])}
    }
}

struct ProjectPattern:Identifiable,Codable,Equatable {
    var id=UUID()
    var name:String
    var goal:LongGoal
    var tasks:[Todo]
    var valid:Bool {
        !goal.phases.isEmpty && Set(goal.phases.map(\.id)).count==goal.phases.count &&
        Set(tasks.map(\.id)).count==tasks.count && goal.tasks(tasks).count==tasks.count &&
        tasks.allSatisfy{$0.validRepeatPlan && $0.validDossier}
    }
    init(_ project:LongGoal,_ items:[Todo]){
        goal=project
        goal.ganttPlan=nil
        name=project.name
        tasks=project.tasks(items).map{source in
            var t=source
            t.completed=nil;t.todayPin=nil;t.later=nil;t.changes=nil;t.blocks=nil
            t.termID=nil;t.readPages=nil;t.resources=nil
            t.steps=source.steps.map{$0.fresh}
            return t
        }
    }
    var firstDate:Date? {
        let dates=tasks.flatMap{[$0.projectStart,$0.due].compactMap{$0}}
        return (dates+[goal.deadline].compactMap{$0}).min()
    }
    func instantiate(in data:inout Archive,title:String,offset:Int,folder:UUID?,alerts:Bool)->UUID {
        var result=goal
        result.id=UUID();result.name=title;result.folderID=folder
        result.archived=false;result.stateName=nil;result.featured=nil;result.position=nil
        result.deadline=goal.deadline.map{Civil.plus($0,offset)}
        var phases=[UUID:UUID]()
        result.phases=goal.phases.map{old in
            let fresh=GoalPhase(title:old.title)
            phases[old.id]=fresh.id
            return fresh
        }
        let ids=Dictionary(uniqueKeysWithValues:tasks.map{($0.id,UUID())})
        let lists=Set(data.groups.filter{!$0.isFolder}.map(\.id))
        let copies=tasks.map{old -> Todo in
            var t=old
            t.id=ids[old.id]!
            t.phase=old.phase.flatMap{phases[$0]}
            t.predecessor=old.predecessor.flatMap{ids[$0]}
            t.projectParent=old.projectParent.flatMap{ids[$0]}
            t.related=old.related?.compactMap{ids[$0]}
            if let list=t.list,!lists.contains(list){t.list=nil}
            t.steps=old.steps.map{$0.fresh}
            t.shiftPlan(offset)
            t.anchor=old.anchor.map{Civil.plus($0,offset)}
            t.until=old.until.map{Civil.plus($0,offset)}
            t.followingDays=old.followingDays?.compactMap{key in
                Recess.date(key).map{Habit.key(Civil.plus($0,offset))}
            }
            if !alerts {t.lead=nil;t.remindAtStart=nil}
            return t
        }
        data.updateGoal(result)
        data.items.insert(contentsOf:copies,at:0)
        return result.id
    }
    static let library:[ProjectPattern]=[
        ("学术专著","史料搜集|框架设计|分章撰写|统稿校订|交付出版","编制史料目录|确定章节目次|完成各章初稿|核对引文与注释|提交出版社"),
        ("学术论文","选题|文献综述|论证|写作|投稿|返修","明确研究问题|梳理学术争议|核查核心证据|完成论文初稿|按期刊规范投稿|提交修改说明"),
        ("科研课题","申报|立项|研究|中期检查|结项","撰写申请书|制定研究计划|整理研究资料|提交中期报告|提交结项材料"),
        ("课程建设","教学大纲|教案|课件|授课|考核|总结","确定学习目标|编写分讲教案|制作教学课件|记录课堂反馈|设计考核方案|完成课程总结"),
        ("学术会议","投稿|会前准备|参会|整理","提交摘要|准备报告与课件|完成发言|整理会议纪要"),
        ("软件开发","需求|设计|开发|测试|发布|维护","明确验收标准|制作交互原型|完成功能开发|运行回归测试|发布版本|汇总反馈"),
        ("阅读计划","书目|阅读|摘录|总结","整理阅读清单|完成分章阅读|核对摘录出处|完成读书报告"),
        ("旅行计划","行程|交通|住宿|准备|出行","制定路线|预订车票|确认住宿|核对行李|完成行程"),
        ("健康管理","目标|计划|执行|评估","记录初始情况|安排日程|记录完成情况|回顾计划执行")
    ].map{(entry:(String,String,String)) -> ProjectPattern in
        let phases=entry.1.components(separatedBy:"|").map{GoalPhase(title:$0)}
        let g=LongGoal(name:entry.0,phases:phases,research:["学术专著","学术论文","科研课题"].contains(entry.0))
        let tasks=zip(phases,entry.2.components(separatedBy:"|")).map{pair in
            Todo(title:pair.1,phase:pair.0.id,milestone:pair.0.id==phases.last?.id)
        }
        return ProjectPattern(g,tasks)
    }
}

func projectPatternChecks() throws {
    precondition(ProjectPattern.library.count==9 && ProjectPattern.library.allSatisfy{$0.valid})
    let now=Civil.cal.startOfDay(for:Date())
    let p=GoalPhase(title:"撰写"),q=GoalPhase(title:"提交")
    var g=LongGoal(name:"书稿",deadline:now,phases:[p,q])
    let moved=g.movePhase(q.id,to:p.id)
    precondition(moved && g.phases.last==p)
    let a=Todo(title:"修订",completed:now,phase:p.id)
    let b=Todo(title:"核对",due:now,priority:1,lead:60,phase:p.id,predecessor:a.id,projectParent:a.id)
    let c=Todo(title:"交稿",due:now,phase:q.id,milestone:true)
    var db=Archive(items:[a,b,c],goals:[g])
    let pattern=ProjectPattern(g,db.items)
    db.projectTemplates=[pattern]
    let id=pattern.instantiate(in:&db,title:"再版",offset:14,folder:nil,alerts:true)
    let copy=db.objectives.last!
    let tasks=copy.tasks(db.items)
    precondition(copy.id==id && id != g.id && copy.deadline==Civil.plus(now,14))
    precondition(tasks.count==3 && tasks[0].completed==nil && tasks[0].id != a.id)
    precondition(tasks[1].projectParent==tasks[0].id && tasks[1].predecessor==tasks[0].id)
    precondition(tasks[1].due==copy.deadline && tasks[1].priority==1 && tasks[1].lead==60)
    precondition(tasks[2].milestone==true && g.tasks(db.items)==[a,b,c])
    precondition(Todo.projectRows([b,a])==[a,b] && Todo.projectRows([b])==[b])
    let decoded=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(db)).validated()
    precondition(decoded==db)
    var fresh=Archive()
    let noAlerts=pattern.instantiate(in:&fresh,title:"试用",offset:-3,folder:nil,alerts:false)
    precondition(fresh.objectives.first?.id==noAlerts && fresh.items[1].lead==nil && fresh.items[1].due==Civil.plus(now,-3))
    let legacy=try JSONDecoder().decode(Archive.self,from:Data(#"{"version":1,"groups":[],"items":[]}"#.utf8)).validated()
    precondition(legacy.patterns.isEmpty)
    var merger=ArchiveMerge()
    let merged=try merger.combine(Archive(),Archive(),db)
    precondition(merged.patterns==[pattern])
    print("Project patterns, independent children, milestone, date offsets, ID remapping and sync passed")
}
