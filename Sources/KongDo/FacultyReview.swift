import SwiftUI

struct LessonRevision:Identifiable,Codable,Equatable {
    var id=UUID()
    let lesson:UUID
    let title:String
    let date:Date
    let action:String
    let before:String
    let after:String
    let reason:String
    static func line(_ t:Todo)->String{
        guard let start=t.blockStart else{return "未排时间"}
        let location=t.classInfo?.location ?? ""
        return [dayTitle(Habit.key(start)),t.courseTime,location].filter{!$0.isEmpty}.joined(separator:" · ")
    }
}
extension Archive {
    mutating func recordLessonChanges(_ old:Archive,reason:String="",makeup:Bool=false,now:Date=Date()){
        guard !school.terms.isEmpty,old.items != items || old.school.terms != school.terms else{return}
        let previous:[UUID:Todo]=Dictionary(old.items.compactMap{t in t.termID==nil ? nil:(t.id,t)},uniquingKeysWith:{a,_ in a})
        let active:[UUID:Todo]=Dictionary(items.compactMap{t in t.termID==nil ? nil:(t.id,t)},uniquingKeysWith:{a,_ in a})
        for i in school.terms.indices {
            let term=school.terms[i]
            guard let prior=old.school.terms.first(where:{$0.id==term.id}) else{continue}
            var log=[LessonRevision]()
            func append(_ action:String,_ a:Todo,_ b:Todo){
                let prefix=(action=="恢复" || action=="补课") ? "停课前 · ":""
                let after=action=="停课" ? "已停课":LessonRevision.line(b)
                log.append(LessonRevision(lesson:b.id,title:b.title,date:now,action:action,before:prefix+LessonRevision.line(a),after:after,reason:reason))
            }
            for t in term.suspended {
                if let a=previous[t.id],a.termID==term.id {append("停课",a,t)}
            }
            for a in prior.suspended {
                if let b=active[a.id],b.termID==term.id {append(makeup || a.blockStart != b.blockStart ? "补课":"恢复",a,b)}
            }
            for b in active.values where b.termID==term.id && !b.trashed {
                guard let a=previous[b.id],a.termID==term.id,!a.trashed else{continue}
                if a.blockStart != b.blockStart || a.due != b.due {append("调课",a,b)}
                else if a.classInfo?.location != b.classInfo?.location {append("换教室",a,b)}
            }
            if !log.isEmpty {school.terms[i].revisions=log.sorted{$0.title<$1.title}+(term.revisions ?? [])}
        }
    }
}

struct LessonHistory:View {
    let term:Term
    @Environment(\.dismiss) private var dismiss
    @State private var query=""
    var body:some View {
        let records=(term.revisions ?? []).filter{r in
            query.isEmpty || [r.title,r.reason,r.before,r.after,r.action].joined(separator:" ").localizedStandardContains(query)
        }
        VStack(alignment:.leading,spacing:14){
            HStack{
                StudyHeading("课程变更记录","COURSE HISTORY")
                Spacer()
                Button("完成"){dismiss()}.keyboardShortcut(.cancelAction)
            }
            Text(term.name+" · 从 5.2 起记录调课、停课、补课、恢复和教室变更").foregroundStyle(.secondary)
            TextField("查找课程、日期、地点或原因",text:$query)
            if records.isEmpty {ContentUnavailableView("暂无匹配的变更记录",systemImage:"clock.arrow.circlepath")}
            else {
                List(records){row in
                    VStack(alignment:.leading,spacing:6){
                        HStack{
                            Text(row.action).foregroundStyle(Color.accentColor)
                            Text(row.title).font(.headline)
                            Spacer()
                            Text(row.date.formatted()).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(row.before).foregroundStyle(.secondary)
                        Label(row.after,systemImage:"arrow.turn.down.right")
                        if !row.reason.isEmpty {Text(row.reason).font(.callout)}
                    }.padding(.vertical,8).textSelection(.enabled)
                }
            }
        }.padding(22).frame(width:640,height:490)
    }
}
extension CourseHours {
    func remaining(_ unit:Int)->String{
        let hours=(Double(minutes-delivered)/Double(max(1,unit))).formatted(.number.precision(.fractionLength(0...2)))
        return "剩余 \(sessions-taught) 次 · \(hours) 学时"
    }
}
extension Recess {
    func dayIndex(_ now:Date)->Int{
        min(days,max(0,(Civil.cal.dateComponents([.day],from:start,to:Civil.cal.startOfDay(for:now)).day ?? 0)+1))
    }
    func openingLabel(_ now:Date)->String {
        guard let opening,let date=Self.date(opening) else{return "未设置开学日"}
        let n=Civil.cal.dateComponents([.day],from:Civil.cal.startOfDay(for:now),to:date).day ?? 0
        return n==0 ? "今天开学":dayTitle(opening)+" 开学"+(n>0 ? " · 还有 \(n) 天":"")
    }
}
extension AppointmentPlan {
    mutating func threeYears(){
        guard let day=Recess.date(first),let later=Civil.cal.date(byAdding:.year,value:3,to:day) else{return}
        let key=Habit.key(Civil.plus(later,-1))
        if Recess.date(key) != nil {last=key}
    }
}
extension OutputRecord {
    var identifierKey:String {
        var text=reference.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        for prefix in ["https://doi.org/","http://doi.org/","doi:","isbn-13:","isbn-10:","isbn:"] where text.hasPrefix(prefix){
            text=String(text.dropFirst(prefix.count)).trimmingCharacters(in:.whitespaces)
        }
        if kind == .book {text=text.filter{!$0.isWhitespace && $0 != "-"}}
        return text
    }
}

func facultyReviewChecks()throws{
    let first=Recess.date(20260831)!
    let term=Term(name:"秋季",first:first)
    let lessons=term.lessons("思想史",room:"",weekday:2,hour:first,length:90,range:1...2,strideBy:1)
    var db=Archive(items:lessons,academy:Academy(terms:[term]))
    var old=db
    db.suspendLesson(lessons[0].id)
    db.recordLessonChanges(old)
    old=db
    db.resumeLesson(lessons[0].id,term:term.id,at:Civil.plus(first,2))
    db.recordLessonChanges(old,reason:"临时调整",makeup:true)
    old=db
    db.items[0].schedule(Civil.plus(first,9),minutes:90)
    db.items[1].classInfo=LessonInfo(campus:"松江",room:"201")
    db.recordLessonChanges(old)
    let events=db.school.terms[0].revisions ?? []
    precondition(events.count==4 && Set(events.map(\.action))==["停课","补课","调课","换教室"])
    db.setCompleted([db.items[0].id],true)
    for key in [20260831,20260901,20270831,20270901] {
        var paper=OutputRecord(.paper)
        paper.title="论文 "+String(key);paper.day=key;paper.credited=true;paper.note="内部意见";db.put(paper)
    }
    var a=OutputRecord(.paper);a.title="成果";a.reference="https://doi.org/10.1234/test";db.put(a)
    var b=OutputRecord(.paper);b.title="成果修订";b.reference="DOI: 10.1234/TEST"
    precondition(db.hasSimilar(b) && !db.hasSimilar(a))
    let report=OutputReport(db,year:2026,plan:nil,schoolYear:true)
    precondition(report.entries.map(\.day)==[20270831,20260901] && report.rows.count==3)
    precondition(report.load.total.sessions==2 && report.load.total.remaining(45).contains("剩余 1 次"))
    precondition(!report.document.contains("临时调整") && !report.document.contains("内部意见"))
    var plan=AppointmentPlan(first:20260901)
    plan.threeYears();plan.teachingTarget=6
    precondition(plan.last==20290831 && plan.valid)
    db.registry.plans=[plan]
    precondition(OutputReport(db,year:2026,plan:plan).teachingStatus?.contains("还差 4 学时")==true)
    var winter=Recess(.winter,from:Recess.date(20261230)!,to:Recess.date(20270102)!)
    winter.opening=20270105
    let jan=Recess.date(20270101)!
    precondition(winter.valid && winter.dayIndex(jan)==3 && winter.openingLabel(jan).contains("还有 4 天"))
    db.school.recesses=[winter]
    let copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(db)).validated()
    precondition(copy==db)
    print("Faculty review checks passed: lesson history, academic year, credit, duplicate DOI, teaching target, vacation and storage")
}
