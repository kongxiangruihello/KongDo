import SwiftUI

enum LessonSpan:String,CaseIterable {
    case single="仅本周",through="重复至学期末",custom="自定义教学周"
    func end(first:Int,last:Int,term:Term)->Int {
        switch self {
        case .single:return first
        case .through:return term.weeks
        case .custom:return max(first,last)
        }
    }
}

extension Term {
    func weekBounds(_ number:Int)->String {
        let start=Civil.plus(Civil.week(first),7*(number-1))
        return dayTitle(Habit.key(start))+" — "+dayTitle(Habit.key(Civil.plus(start,6)))
    }
}

struct PlannedLesson:Identifiable {
    let id:Int
    let row:Todo
    let date:Date
    let duplicate:Bool
    let conflict:Bool
    let vacation:Bool
    let holiday:String
    func reason(_ breaks:Bool,_ holidays:Bool,_ excluded:Set<Int>)->String? {
        if duplicate {return "已有同名课"}
        if breaks && vacation {return "寒暑假"}
        if holidays && !holiday.isEmpty {return holiday}
        if excluded.contains(id) {return "跳过"}
        return nil
    }
}

extension Archive {
    func lessonPreview(_ rows:[Todo],term:Term)->[PlannedLesson] {
        let suspended=school.terms.first{$0.id==term.id}?.suspended ?? term.suspended
        let prior=items.filter{!$0.trashed && $0.termID==term.id}+suspended
        let pending=items.filter{!$0.trashed && $0.completed==nil}
        return rows.compactMap{row in
            guard let date=row.blockStart else{return nil}
            let label=Civil.label(date)
            let holiday=label.contains("休 · ") ? String(label.prefix(while:{$0 != "休"})):""
            let duplicate=prior.contains{$0.courseName==row.courseName && $0.blockStart==date}
            let conflict=pending.contains{other in
                row.overlaps(other) || other.work.contains{!$0.done && $0.end>date && $0.start<(row.due ?? date)}
            }
            return PlannedLesson(id:term.number(date),row:row,date:date,duplicate:duplicate,conflict:conflict,
                vacation:school.breaks.contains{$0.containsClass(row)},holiday:holiday)
        }
    }
}

enum LessonScope:String,CaseIterable {
    case one="仅本次",later="本次及以后",series="全部课程"
}

extension Todo {
    func sharesRun(with base:Todo)->Bool {
        guard let termID,termID==base.termID,courseName==base.courseName else{return false}
        if let series=base.classInfo?.series {return classInfo?.series==series}
        guard classInfo?.series==nil,let a=blockStart,let b=base.blockStart else{return false}
        return minutes==base.minutes && classPlace==base.classPlace &&
            Habit.weekday(a)==Habit.weekday(b) && BellPeriod.minute(a)==BellPeriod.minute(b)
    }
}
extension Archive {
    func runRows(_ item:Todo,_ scope:LessonScope)->[Todo] {
        items.filter{row in
            guard !row.trashed else{return false}
            if row.id==item.id {return row==item}
            guard scope != .one,item.completed==nil,row.completed==nil,row.sharesRun(with:item),
                  let start=row.blockStart,let anchor=item.blockStart else{return false}
            return scope == .series || start>=anchor
        }.sorted{($0.blockStart ?? .distantFuture)<($1.blockStart ?? .distantFuture)}
    }
    mutating func replaceLessons(_ originals:[Todo],with changes:[Todo])->Bool {
        guard !originals.isEmpty,originals.count==changes.count else{return false}
        let indices=Dictionary(uniqueKeysWithValues:items.indices.map{(items[$0].id,$0)})
        for (a,b) in zip(originals,changes) {
            guard a.id==b.id,let i=indices[a.id],items[i]==a else{return false}
        }
        for row in changes {if let i=indices[row.id]{items[i]=row}}
        return true
    }
}

struct LessonShift {
    let originals:[Todo]
    let shifted:[Todo]
    let clashes:[Todo]
    let warnings:[String]
    init(_ db:Archive,term:Term,item:Todo,time:Date,scope:LessonScope,makeup:Bool){
        let old=makeup ? [item]:db.runRows(item,scope)
        let cal=Civil.cal
        let base=item.blockStart ?? time
        let delta=cal.dateComponents([.day],from:cal.startOfDay(for:base),to:cal.startOfDay(for:time)).day ?? 0
        let changes=old.map{row -> Todo in
            var copy=row
            let day=Civil.plus(row.blockStart ?? base,delta)
            let proposed=row.id==item.id ? time:ScheduleDraft.combine(day,time)
            copy.schedule(proposed,minutes:row.minutes)
            return copy
        }
        let ids=Set(old.map(\.id))
        var comparison=db
        comparison.items.removeAll{ids.contains($0.id)}
        var hits=[Todo](),notes=[String]()
        for row in changes {
            let others=comparison.lessonConflicts(row)+changes.filter{row.overlaps($0)}
            hits.append(contentsOf:others)
            var labels=[String]()
            if !others.isEmpty {labels.append("冲突")}
            if let start=row.blockStart {
                if !(1...term.weeks).contains(term.number(start)) {labels.append("学期外")}
                if let vacation=db.school.vacation(start){labels.append(vacation.season.rawValue)}
                if Civil.label(start).contains("休 · "){labels.append("节假日")}
            }
            notes.append(labels.joined(separator:" · "))
        }
        originals=old;shifted=changes;clashes=hits;warnings=notes
    }
}

struct RunSelector:View {
    let item:Todo
    @Binding var scope:LessonScope
    var body:some View {
        VStack(alignment:.leading,spacing:6){
            Picker("修改范围",selection:$scope){
                ForEach(LessonScope.allCases,id:\.self){value in Text(value.rawValue).tag(value)}
            }.pickerStyle(.segmented).labelsHidden()
            Text(item.classInfo?.series==nil ? "旧课按本学期同名、同星期、同时间、同时长和同地点匹配。":"仅限本学期同一排课批次的同名课程。")
            Text("批量修改跳过已授课、停课和回收站。")
        }.font(.caption).foregroundStyle(.secondary)
    }
}

struct LessonDates:View {
    let rows:[Todo]
    var warnings:[String]=[]
    var body:some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:5){
                ForEach(rows.indices,id:\.self){i in
                    HStack{
                        Text(LessonRevision.line(rows[i])).lineLimit(1).help(LessonRevision.line(rows[i]))
                        Spacer()
                        if warnings.indices.contains(i){Text(warnings[i]).foregroundStyle(.orange)}
                    }
                }
            }
        }.font(.callout).frame(height:115)
    }
}

func lessonSeriesChecks()throws {
    func check(_ ok:Bool,line:Int = #line)throws {
        if !ok {throw Failure("排课验证未通过，LessonSeries.swift 第 "+String(line)+" 行")}
    }
    let first=Recess.date(20270301)!
    let term=Term(name:"春季",first:first,weeks:18)
    try check(term.weekBounds(18)=="2027-06-28 — 2027-07-04")
    try check(LessonSpan.single.end(first:4,last:10,term:term)==4)
    try check(LessonSpan.through.end(first:4,last:10,term:term)==18)
    try check(LessonSpan.custom.end(first:4,last:10,term:term)==10)
    let series=UUID()
    let info=LessonInfo(campus:"松江",room:"201",series:series)
    var rows=term.timetable("思想史",info:info,weekday:3,range:1...18,pattern:.every,slots:0...1,time:first,minutes:90)
    try check(rows.count==18 && Habit.key(rows[0].blockStart!)==20270303 && Habit.key(rows[17].blockStart!)==20270630)
    var db=Archive()
    db.school.terms=[term]
    let day=rows[8].blockStart!
    db.school.recesses=[Recess(.summer,from:day,to:day)]
    let preview=db.lessonPreview(rows,term:term)
    try check(preview.filter{$0.reason(true,false,[2,4])==nil}.count==15)
    try check(preview.filter{$0.reason(false,false,[2,4])==nil}.count==16)
    let holiday=preview.first{$0.id==10}!
    try check(holiday.reason(false,true,[]) != nil && holiday.reason(false,false,[])==nil)
    rows[0].completed=first
    rows[1].lessonPlan=LessonPlan(topic:"专题")
    rows[2].trashed=true
    db.items=rows
    db.suspendLesson(rows[4].id)
    try check(db.lessonPreview(rows,term:term).filter(\.duplicate).count==17)
    let stopped=db.lessonPreview([rows[4]],term:term)
    try check(stopped.first?.duplicate==true)
    var other=rows[6]
    other.id=UUID();other.classInfo?.series=UUID()
    db.items.append(other)
    let anchor=rows[3]
    try check(db.runRows(anchor,.one)==[anchor])
    try check(db.runRows(anchor,.later).count==14 && db.runRows(anchor,.series).count==15)
    let plan=LessonShift(db,term:term,item:anchor,time:Civil.plus(anchor.blockStart!,1),scope:.series,makeup:false)
    try check(plan.shifted.count==15 && plan.shifted.first?.subject=="专题")
    try check(plan.shifted.allSatisfy{Habit.weekday($0.blockStart!)==4 && $0.teachingMinutes==90})
    try check(db.replaceLessons(plan.originals,with:plan.shifted))
    try check(!db.replaceLessons(plan.originals,with:plan.shifted))
    try check(db.items.contains(other) && db.items.contains(rows[0]) && db.items.contains(rows[2]))
    let decoded=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(db))
    try check(decoded==db)
    var legacy=rows[1];legacy.classInfo?.series=nil
    var next=rows[3];next.classInfo?.series=nil
    try check(legacy.sharesRun(with:next))
    next.classInfo?.room="305"
    try check(!legacy.sharesRun(with:next))
    print("Series checks passed: March 3 to June 30, 18 Wednesdays, exclusions, holidays, scopes, stale edits and legacy grouping")
}
