import SwiftUI

struct OutputOption:Identifiable {
    let kind:OutputType
    let subtype:String?
    var id:String {subtype ?? kind.rawValue}
    init(_ kind:OutputType,_ subtype:String?=nil){self.kind=kind;self.subtype=subtype}
    static var options:[Self] {
        [Self(.paper),Self(.book),Self(.teaching,"教材"),Self(.project),Self(.teaching,"教学获奖"),
         Self(.prize,"科研奖励"),Self(.prize,"其他奖励"),Self(.event,"学术会议"),Self(.teaching),Self(.event,"讲座"),Self(.event,"学术交流"),Self(.service)]
    }
    func draft(_ goal:LongGoal?=nil)->OutputRecord {
        var r=OutputRecord(kind)
        if let subtype {
            r.subtype=subtype
            if subtype.hasSuffix("获奖") || kind == .prize{r.stage="获奖"}
        }
        if let goal {r.title=goal.name;r.link=goal.id}
        return r
    }
}

struct ProjectOutputMenu:View {
    @ObservedObject var store:Store
    let goal:LongGoal
    @State private var output:OutputRecord?
    var body:some View {
        let linked=store.data.records.filter{$0.link==goal.id}
        Menu {
            if !linked.isEmpty {
                Section("已关联 · 点击编辑"){
                    ForEach(linked){r in Button(r.subtype+" · "+r.title+" · "+dayTitle(r.day)){output=r}}
                }
            }
            Section("按项目名称新建"){
                ForEach(OutputOption.options){option in
                    Button(option.id){output=option.draft(goal)}
                }
            }
        } label:{
            Label(linked.isEmpty ? "转为成果":"关联成果（"+String(linked.count)+"）",systemImage:"rosette")
        }.fixedSize()
        .sheet(item:$output){record in OutputEditor(store:store,value:record)}
    }
}

extension Archive {
    func hasSimilar(_ value:OutputRecord)->Bool {
        let name=value.title.trimmingCharacters(in:.whitespacesAndNewlines)
        let key=value.identifierKey
        return records.contains{r in
            guard r.id != value.id,r.kind==value.kind else{return false}
            if !key.isEmpty && r.identifierKey==key {return true}
            return !name.isEmpty && r.subtype==value.subtype &&
                r.title.trimmingCharacters(in:.whitespacesAndNewlines).localizedCaseInsensitiveCompare(name) == .orderedSame
        }
    }
}

func facultyChecks()throws {
    var db=Archive()
    let goal=LongGoal(name:"思想史专题")
    db.goals=[goal]
    let start=Recess.date(20260831)!
    let term=Term(name:"秋季",first:start)
    db.school.terms=[term]
    let lessons=term.lessons("经学史",room:"内部地点",weekday:1,hour:start,length:90,range:1...4,strideBy:1)
    db.items=lessons
    db.setCompleted([lessons[1].id],true)
    db.items[3].trashed=true
    db.suspendLesson(lessons[2].id)
    let year=TeachingLoad.range(2026)
    let first=TeachingLoad(db,days:year,minutes:45)
    precondition(first.total.sessions==1 && first.total.delivered==90 && first.total.line(45).contains("2 学时"))
    precondition(TeachingLoad.schoolYear(start)==2025 && TeachingLoad.schoolYear(Civil.plus(start,1))==2026)
    db.resumeLesson(lessons[2].id,term:term.id,at:Recess.date(20270105)!)
    let full=TeachingLoad(db,term:term.id,minutes:45)
    precondition(full.total.sessions==3 && full.courses.count==1 && full.total.taught==1)
    for option in OutputOption.options {
        var r=option.draft(goal)
        precondition(r.valid && r.link==goal.id && !r.credited && r.progress(db)?.contains(goal.name)==true)
        r.day=20261231;r.credited=true;r.note="私人备注";db.put(r)
        precondition(!db.hasSimilar(r) && db.hasSimilar(option.draft(goal)))
    }
    let plan=AppointmentPlan(first:20260101,last:20261231,targets:["教材":2,"获奖":3,"学术会议":1,"社会服务":1])
    db.registry.plans=[plan]
    let restored=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(db)).validated()
    let report=OutputReport(restored,year:2026,plan:plan)
    precondition(report.details[0].contains("50%") && report.details[1].contains("100%") && report.details[2].contains("已达标"))
    precondition(report.entries.count==OutputOption.options.count && report.count(.service)==1)
    precondition(report.load.total.sessions==2 && report.load.total.taught==1)
    let annual=OutputReport(restored,year:2026,plan:nil)
    try JournalFile.make(annual.document,"docx").write(to:URL(fileURLWithPath:"faculty-test.docx"))
    print("Faculty checks passed: school year, suspension, replacement, teaching minutes, linked outputs, targets and service")
}
