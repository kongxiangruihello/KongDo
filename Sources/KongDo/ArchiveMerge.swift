import Foundation

// Resolve one logical record at a time, retaining local order when both sides reorder.
struct ArchiveMerge {
    private(set) var conflicts=[String]()
    private(set) var changes=0
    let preferIncoming:Bool
    init(preferIncoming:Bool=false){self.preferIncoming=preferIncoming}
    mutating func one<T:Equatable>(_ base:T?,_ local:T?,_ other:T?,_ name:String)->T? {
        if local==other || other==base {return local}
        if local != base {
            conflicts.append(name)
            if !preferIncoming {return local}
        }
        changes+=1
        return other
    }
    mutating func list<T:Identifiable & Equatable>(_ base:[T],_ local:[T],_ other:[T],_ label:(T)->String)throws->[T] where T.ID==UUID {
        func index(_ rows:[T])throws->[UUID:T] {
            let result=Dictionary(rows.map{($0.id,$0)},uniquingKeysWith:{a,_ in a})
            guard result.count==rows.count else{throw Failure("条目标识重复，已停止合并。")}
            return result
        }
        let b=try index(base),l=try index(local),r=try index(other)
        let ordered=local==base ? other+local.filter{r[$0.id]==nil}:local+other.filter{l[$0.id]==nil}
        var result=[T]()
        for row in ordered {
            let id=row.id
            if let value=one(b[id],l[id],r[id],label(row)){result.append(value)}
        }
        return result
    }
    mutating func combine(_ base:Archive,_ local:Archive,_ other:Archive)throws->Archive {
        conflicts=[];changes=0
        var out=local
        out.groups=try list(base.groups,local.groups,other.groups){"清单 · "+$0.name}
        out.items=try list(base.items,local.items,other.items){"任务 · "+$0.title}
        out.smart=try list(base.smart ?? [],local.smart ?? [],other.smart ?? []){_ in "智能清单"}
        out.stages=try list(base.stages ?? [],local.stages ?? [],other.stages ?? []){"旧版分组 · "+$0.title}
        out.habits=try list(base.habits ?? [],local.habits ?? [],other.habits ?? []){"习惯 · "+$0.name}
        out.goals=try list(base.objectives,local.objectives,other.objectives){"项目 · "+$0.name}
        let folders=try list(base.folders,local.folders,other.folders){"项目文件夹 · "+$0.name}
        out.projectFolders=folders.isEmpty ? nil:folders
        out.clearMissingFolders()
        let patterns=try list(base.patterns,local.patterns,other.patterns){"项目模板 · "+$0.name}
        out.projectTemplates=patterns.isEmpty ? nil:patterns
        let resources=try list(base.libraryRows,local.libraryRows,other.libraryRows){"项目资料 · "+$0.title}
        out.projectResources=resources.isEmpty ? nil:resources
        var school=local.school
        school.books=try list(base.school.books,local.school.books,other.school.books){"书稿 · "+$0.name}
        school.terms=try list(base.school.terms,local.school.terms,other.school.terms){"学期 · "+$0.name}
        school.templates=try list(base.school.templates,local.school.templates,other.school.templates){"模板 · "+$0.title}
        school.recesses=try list(base.school.breaks,local.school.breaks,other.school.breaks){"假期 · "+$0.season.rawValue}
        out.school=school
        out.registry.entries=try list(base.records,local.records,other.records){"成果 · "+$0.title}
        out.registry.plans=try list(base.registry.plans,local.registry.plans,other.registry.plans){"聘期 · "+$0.name}
        let dates=try list(base.specialDays,local.specialDays,other.specialDays){"纪念日 · "+$0.name}
        out.anniversaries=dates.isEmpty ? nil:dates
        let pin=one(base.pinnedDay,local.pinnedDay,other.pinnedDay,"纪念日置顶")
        out.pinnedDay=dates.contains{$0.id==pin} ? pin:nil
        let notes=try list(base.notesList,local.notesList,other.notesList){"笔记 · "+$0.name}
        out.markdownNotes=notes.isEmpty ? nil:notes
        out.noteDirectories=one(base.noteDirectories,local.noteDirectories,other.noteDirectories,"笔记文件夹")
        var days=local.logs
        for k in Set(base.logs.keys).union(other.logs.keys).sorted(){
            days[k]=one(base.logs[k],local.logs[k],other.logs[k],"日志 · "+dayTitle(k))
        }
        out.journals=days
        var clock=local.focus ?? FocusBook()
        clock.history=try list(base.focus?.history ?? [],clock.history,other.focus?.history ?? []){"专注 · "+$0.title}
        clock.history.sort{($0.pieces.last?.end ?? .distantPast)>($1.pieces.last?.end ?? .distantPast)}
        out.focus=clock
        return try out.validated()
    }
}

func mergeChecks()throws {
    let base=Archive(items:[Todo(title:"原题"),Todo(title:"第二项")])
    var a=base,b=base
    a.items[0].title="本机";b.items[1].title="另一端"
    b.setLog(DayLog(morning:"备课"),20261231)
    a.focus=FocusBook(active:FocusRun(kind:.up,title:"本机计时",limit:0))
    var merge=ArchiveMerge()
    let both=try merge.combine(base,a,b)
    precondition(merge.conflicts.isEmpty && both.items.map(\.title)==["本机","另一端"] && both.logs.count==1 && both.focus?.active==a.focus?.active)
    b.items.removeFirst()
    let local=try merge.combine(base,a,b)
    precondition(merge.conflicts.count==1 && local.items.count==2)
    var incoming=ArchiveMerge(preferIncoming:true)
    let deleted=try incoming.combine(base,a,b)
    precondition(incoming.conflicts.count==1 && deleted.items.count==1)
    let restored=try merge.combine(Archive(),a,b)
    precondition(restored.items.count==2 && restored.logs.count==1)
    print("Archive checks passed: independent edits, delete conflict, journal, active clock and non-destructive restore")
}
