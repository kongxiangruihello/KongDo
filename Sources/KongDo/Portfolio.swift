import Foundation

enum OutputType:String,Codable,CaseIterable {
    case paper="论文",book="著作",project="科研项目",teaching="教学成果",event="学术活动",service="社会服务",prize="科研及其他奖励"
    var stages:[String] {
        switch self {
        case .paper:return ["选题","撰写","投稿","审稿","返修","录用","发表","退稿"]
        case .book:return ["规划","撰写","修订","签约","校样","出版"]
        case .project:return ["申报","立项","在研","中期检查","结项","未立项"]
        case .teaching:return ["筹备","实施","验收","完成","获奖"]
        case .prize:return ["申报","入围","获奖"]
        case .service:return ["计划","受邀","进行中","完成"]
        case .event:return ["筹备","受邀","参加","主讲","主持"]
        }
    }
    var types:[String] {
        switch self {
        case .paper:return ["期刊论文","会议论文","书评","译文"]
        case .book:return ["专著","合著","编著","译著"]
        case .project:return ["纵向课题","横向课题","校级课题"]
        case .teaching:return ["课程建设","教材","教学改革","教学获奖"]
        case .prize:return ["科研奖励","其他奖励"]
        case .service:return ["咨询","评审","公益讲座","社会实践","其他服务"]
        case .event:return ["学术会议","讲座","学术交流"]
        }
    }
    var source:String {
        switch self {
        case .paper:return "期刊、卷期与页码"
        case .book:return "出版社与版次"
        case .project:return "资助单位与项目级别"
        case .teaching:return "课程、授予单位或奖项等级"
        case .prize:return "授予单位与奖项等级"
        case .service:return "服务对象与地点"
        case .event:return "主办单位与地点"
        }
    }
}

struct OutputRecord:Identifiable,Codable,Equatable {
    var id=UUID()
    var kind:OutputType
    var subtype:String
    var stage:String
    var title="",role="",source="",reference="",note=""
    var day=Habit.key(Date())
    var credited=false
    var link:UUID?
    init(_ kind:OutputType){
        self.kind=kind;subtype=kind.types[0];stage=kind.stages[0]
    }
    var valid:Bool {
        !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && kind.types.contains(subtype) && kind.stages.contains(stage) && Recess.date(day) != nil
    }
    var searchText:String {[kind.rawValue,subtype,title,stage,role,source,reference,note,dayTitle(day)].joined(separator:" ")}
    var detail:String {[subtype,role,source,reference].filter{!$0.isEmpty}.joined(separator:" · ")}
    func progress(_ a:Archive)->String? {
        guard let link else{return nil}
        if kind == .book,let b=a.school.books.first(where:{$0.id==link}) {
            let chapters=(b.chapters ?? []).map{"\($0.name) \($0.words)/\($0.target) 字"}
            return (["\(b.name) · \(b.total)/\(b.target) 字"]+chapters).joined(separator:"　")
        }
        if let g=a.objectives.first(where:{$0.id==link}) {
            let tasks=g.tasks(a.items)
            return "\(g.name) · 完成 \(tasks.filter{$0.completed != nil}.count)/\(tasks.count) 项任务"
        }
        return "原关联已失效，请重新选择"
    }
}

enum OutputDetail:String,CaseIterable {
    case textbook="教材",award="获奖",meeting="学术会议"
    func matches(_ record:OutputRecord)->Bool {
        switch self {
        case .textbook:return record.subtype=="教材"
        case .award:return record.stage=="获奖" || record.subtype=="教学获奖" && record.stage=="完成"
        case .meeting:return record.subtype=="学术会议"
        }
    }
}
struct AppointmentPlan:Identifiable,Codable,Equatable {
    var id=UUID()
    var name="聘期考核"
    var first=Habit.key(Date())
    var last=Habit.key(Civil.plus(Civil.cal.date(byAdding:.year,value:3,to:Date()) ?? Date(),-1))
    var targets=[String:Int]()
    var teachingTarget:Int?
    var valid:Bool {
        (0...99999).contains(teachingTarget ?? 0) && !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && first<=last && Recess.date(first) != nil && Recess.date(last) != nil && targets.allSatisfy{(OutputType(rawValue:$0.key) != nil || OutputDetail(rawValue:$0.key) != nil) && (0...9999).contains($0.value)}
    }
}
struct Portfolio:Codable,Equatable {
    var entries=[OutputRecord]()
    var plans=[AppointmentPlan]()
    var valid:Bool {
        Set(entries.map(\.id)).count==entries.count && entries.allSatisfy{$0.valid} &&
        Set(plans.map(\.id)).count==plans.count && plans.allSatisfy{$0.valid}
    }
}
extension Archive {
    var registry:Portfolio {
        get{portfolio ?? Portfolio()}
        set{portfolio=newValue}
    }
    var records:[OutputRecord]{registry.entries}
    mutating func put(_ record:OutputRecord){
        if let i=records.firstIndex(where:{$0.id==record.id}){registry.entries[i]=record}
        else {registry.entries.append(record)}
    }
}
struct OutputReport {
    let title:String
    let entries:[OutputRecord]
    let targets:[String:Int]
    let load:TeachingLoad
    let teachingTarget:Int
    init(_ a:Archive,year:Int,plan:AppointmentPlan?,minutes:Int=45,schoolYear:Bool=false){
        let period=schoolYear ? TeachingLoad.range(year):(year*10000+101)...(year*10000+1231)
        let first=plan?.first ?? period.lowerBound
        let last=plan?.last ?? period.upperBound
        load=TeachingLoad(a,days:first...last,minutes:minutes)
        let heading=schoolYear ? "\(year)–\(year+1) 学年教学科研总结":"\(year) 年度教学科研总结"
        title=(plan?.name ?? heading)+" · "+dayTitle(first)+" 至 "+dayTitle(last)
        targets=plan?.targets ?? [:]
        teachingTarget=plan?.teachingTarget ?? 0
        entries=a.records.filter{$0.credited && (first...last).contains($0.day)}.sorted{$0.day>$1.day}
    }
    var teachingStatus:String? {
        guard teachingTarget>0 else{return nil}
        let missing=teachingTarget*load.unit-load.total.delivered
        let remaining=(Double(max(0,missing))/Double(load.unit)).formatted(.number.precision(.fractionLength(0...2)))
        return "个人教学目标 "+String(teachingTarget)+" 学时 · "+(missing<=0 ? "已达标":"还差 "+remaining+" 学时")
    }
    func count(_ k:OutputType)->Int {entries.filter{$0.kind==k}.count}
    func metric(_ name:String,_ n:Int)->String {
        let goal=targets[name] ?? 0
        guard goal>0 else{return name+" "+String(n)+" 项"}
        return name+" "+String(n)+" / "+String(goal)+" 项 · "+String(n*100/goal)+"% · "+(n>=goal ? "已达标":"还差 "+String(goal-n)+" 项")
    }
    var details:[String] {
        OutputDetail.allCases.map{k in metric(k.rawValue,entries.filter{k.matches($0)}.count)}
    }
    func summary(_ k:OutputType)->String {metric(k.rawValue,count(k))}
    var document:String {
        var lines=["# "+title,"共计入 \(entries.count) 项成果。"+OutputType.allCases.map{summary($0)}.joined(separator:"，")+"。"]
        if load.total.sessions>0 || teachingTarget>0 {lines.append(load.document)}
        if let teachingStatus {lines.append(teachingStatus)}
        lines.append("## 成果分项（已包含在分类统计中）")
        lines.append(details.joined(separator:"，"))
        for kind in OutputType.allCases where count(kind)>0 {
            lines.append("## "+summary(kind))
            for (i,r) in entries.filter({$0.kind==kind}).enumerated(){
                lines.append("\(i+1). \(r.title)\n\(dayTitle(r.day)) · \(r.stage) · \(r.detail)")
            }
        }
        return lines.joined(separator:"\n\n")
    }
    var rows:[[String]] {
        var list=[["日期","类别","类型","名称","阶段","本人角色","来源","编号或链接","统计范围"]]
        list+=entries.map{[dayTitle($0.day),$0.kind.rawValue,$0.subtype,$0.title,$0.stage,$0.role,$0.source,$0.reference,title]}
        return list
    }
}

func portfolioChecks()throws {
    var a=Archive()
    a.setLog(DayLog(morning:"旧版日志"),20261231)
    let old=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(a)).validated()
    precondition(old.records.isEmpty && old.logs.count==1)
    let plan=AppointmentPlan(name:"跨年聘期",first:20261231,last:20270101,targets:["论文":2,"著作":1])
    a.registry.plans=[plan]
    a.school.books=[Manuscript(name:"书稿",log:[20261231:300])]
    a.goals=[LongGoal(name:"课题",research:true)]
    var paper=OutputRecord(.paper)
    paper.title="版本 <甲> & 校勘";paper.day=20261231;paper.stage="发表";paper.credited=true
    a.put(paper)
    paper.note="内部意见";a.put(paper)
    var book=OutputRecord(.book)
    book.title="新著";book.day=20270101;book.link=a.school.books.first?.id;book.credited=true;a.put(book)
    var project=OutputRecord(.project)
    project.title="待认定";project.day=20261231;project.link=a.objectives.first?.id;a.put(project)
    for kind in [OutputType.teaching,.event] {
        var r=OutputRecord(kind);r.title=kind.rawValue;r.day=20261230;r.credited=true;a.put(r)
    }
    precondition(a.records.count==5 && book.progress(a)?.contains("300/")==true && project.progress(a)?.contains("课题")==true)
    let copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(a)).validated()
    precondition(copy==a && SearchEntry.find("校勘 发表",in:copy).first?.id==paper.id)
    let report=OutputReport(copy,year:2026,plan:plan)
    precondition(report.entries==[book,paper] && report.summary(.paper).contains("还差 1") && report.summary(.book).contains("已达标"))
    precondition(OutputReport(copy,year:2026,plan:nil).entries.count==3 && OutputReport(copy,year:2027,plan:nil).entries==[book])
    precondition(!report.document.contains("内部意见") && report.rows.count==3)
    try JournalFile.make(report.document,"docx").write(to:URL(fileURLWithPath:"portfolio-test.docx"))
    try Exchange.workbook(report.rows).write(to:URL(fileURLWithPath:"portfolio-test.xlsx"))
    a.registry.plans[0].first=20270102
    precondition(!a.registry.valid)
    a.registry.plans=[];a.registry.entries.append(book)
    precondition(!a.registry.valid)
    print("Portfolio checks passed: legacy archive, round trip, links, inclusive dates, credit, targets, search, export and validation")
}
