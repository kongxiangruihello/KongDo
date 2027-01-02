import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct CourseScheduleFile {
    let title:String
    var table=[["教学周","日期","星期","时间","课程","本讲主题","地点"]]
    init(_ term:Term,_ lessons:[Todo],week:Int?){
        title=term.name+" · "+(week.map{"第 "+String($0)+" 周"} ?? "全学期")+"课程表"
        let sorted=lessons.filter{!$0.trashed && $0.termID==term.id}.sorted{($0.blockStart ?? .distantFuture)<($1.blockStart ?? .distantFuture)}
        for row in sorted {
            guard let a=row.blockStart else{continue}
            let n=term.number(a)
            guard week==nil || n==week else{continue}
            let label=(1...term.weeks).contains(n) ? "第 "+String(n)+" 周":"学期外"
            table.append([label,dayTitle(Habit.key(a)),"周"+Habit.labels[Habit.weekday(a)-1],row.courseTime,row.title,row.subject,row.classInfo?.location ?? ""])
        }
    }
    func pdf()throws->Data {
        var lines=[(title,19),("共 "+String(table.count-1)+" 次课程",11),("",7)]
        var previous=""
        for r in table.dropFirst(){
            if previous != r[0] {previous=r[0];lines.append((previous,15))}
            lines.append((r[1]+"   "+r[2]+"   "+r[3]+"     "+r[6],11))
            lines.append((r[4]+(r[5].isEmpty ? "":"　·　"+r[5]),13))
            lines.append(("",6))
        }
        return try JournalFile.pdf(lines)
    }
}

struct CourseActions:View {
    @ObservedObject var store:Store
    let term:Term
    let week:Int
    let copy:()->Void
    let extend:(Todo)->Void
    var body:some View {
        Menu("课程管理"){
            if term.weeks>1 {
                Menu("从第一周续排…"){
                    let rows=WeekSchedule(term,1,store.data.items).lessons.filter(\.timed)
                    if rows.isEmpty {Text("第一周暂无课程")}
                    ForEach(rows){row in
                        Button(row.title+" · "+LessonRevision.line(row)){extend(row)}
                    }
                }
            }
            Button("从其他学期复制…",action:copy)
            Divider()
            options("第 "+String(week)+" 周",week)
            options("全学期",nil)
        }.fixedSize()
    }
    private func options(_ name:String,_ number:Int?)->some View {
        Menu(name+"课表"){
            Button("导出 PDF…"){run(number,"pdf")}
            Button("导出 Excel…"){run(number,"xlsx")}
            Button("打印…"){run(number,"print")}
        }
    }
    private func run(_ n:Int?,_ kind:String){
        let file=CourseScheduleFile(term,store.data.items,week:n)
        guard file.table.count>1 else{store.feedback("所选范围内暂无课程");return}
        do {
            if kind=="print" {
                guard let doc=PDFDocument(data:try file.pdf()),
                      let job=doc.printOperation(for:NSPrintInfo.shared,scalingMode:.pageScaleToFit,autoRotate:true) else{throw Failure("无法生成打印任务")}
                job.showsPrintPanel=true
                job.run()
                return
            }
            let panel=NSSavePanel()
            if let type=UTType(filenameExtension:kind){panel.allowedContentTypes=[type]}
            panel.nameFieldStringValue=file.title.replacingOccurrences(of:"/",with:"-")+"."+kind
            guard panel.runModal() == .OK,let url=panel.url else{return}
            let bytes=try kind=="pdf" ? file.pdf():Exchange.workbook(file.table)
            try bytes.write(to:url,options:.atomic)
        }catch{store.message=error.localizedDescription}
    }
}

@MainActor func courseFileChecks()throws {
    let source=Term(name:"上学期",first:Recess.date(20260831)!,weeks:18)
    let target=Term(name:"新学期",first:Recess.date(20270301)!,weeks:3)
    var db=Archive()
    db.school.terms=[source,target]
    let info=LessonInfo(campus:"松江",room:"201",color:2)
    db.items=source.timetable("中华文明史",info:info,weekday:3,range:1...4,pattern:.every,slots:0...1,time:source.first,minutes:90)
    let original=db.items[0].id
    db.items[0].lessonPlan=LessonPlan(topic:"宋代理学",outline:"思想史背景",taught:"实际内容",reflection:"内部反思")
    db.items[0].resources=[MaterialRef(name:"参考文献",address:"https://example.org/paper")]
    db.items[0].steps=[StepItem(title:"准备课件",done:true)]
    db.items[0].completed=source.first
    db.items[0].notes="内部备注"
    db.school.recesses=[Recess(.winter,from:Civil.plus(target.first,9),to:Civil.plus(target.first,10))]
    db.suspendLesson(db.items[2].id)
    let plan=CourseCopyPlan(db,from:source,to:target,title:nil,skip:true,links:true)
    precondition(plan.rows.count==1 && plan.outside==1 && plan.holiday==1)
    let t=plan.rows[0]
    precondition(t.id != original && t.completed==nil && t.steps.first?.done==false && t.materials==db.items[0].materials)
    precondition(t.subject=="宋代理学" && t.lessonPlan?.outline=="思想史背景" && t.lessonPlan?.reflection=="" && t.lessonPlan?.taught=="" && t.notes.isEmpty)
    precondition(t.teachingMinutes==90 && Habit.key(t.blockStart!)==20270303)
    db.items+=plan.rows
    let second=CourseCopyPlan(db,from:source,to:target,title:nil,skip:true,links:true)
    precondition(second.rows.isEmpty && second.duplicate==1)
    let copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(db)).validated()
    precondition(copy==db && SearchEntry.find("宋代 松江",in:db).count==2)
    let before=t.blockStart!.addingTimeInterval(-600)
    let agenda=LessonAgenda(copy,before)
    precondition(agenda.today.count==1 && agenda.next?.id==t.id && LessonAgenda.countdown(t,before).hasPrefix("10 "))
    precondition(LessonAgenda.countdown(t,t.blockStart!)=="上课中")
    let schedule=CourseScheduleFile(source,db.items,week:1)
    precondition(schedule.table.count==2 && CourseScheduleFile(source,db.items,week:nil).table.count==4)
    let bytes=try schedule.pdf()
    guard let pdf=PDFDocument(data:bytes),pdf.pageCount>0,let text=pdf.string else{throw Failure("无法读取课表 PDF")}
    precondition(text.contains("宋代理学") && !text.contains("内部反思") && !text.contains("example.org"))
    try Exchange.workbook(schedule.table).write(to:URL(fileURLWithPath:"course-test.xlsx"))
    print("Course file checks passed: lessons, search, copy, exclusions, links, countdown, PDF schedule")
}
