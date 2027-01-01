import SwiftUI

enum TimePhrase {
    static func number(_ raw:String)->Int? {
        if let n=Int(raw){return n}
        let digits=Array("零一二三四五六七八九")
        let s=raw.replacingOccurrences(of:"两",with:"二")
        if s.count==1,let c=s.first,let n=digits.firstIndex(of:c){return n}
        let parts=s.components(separatedBy:"十")
        guard parts.count==2 else{return nil}
        let a=parts[0].isEmpty ? 1:digits.firstIndex(where:{String($0)==parts[0]})
        let b=parts[1].isEmpty ? 0:digits.firstIndex(where:{String($0)==parts[1]})
        guard let a,let b else{return nil}
        return a*10+b
    }
    static func reminder(_ raw:String)->Int? {
        if raw=="到时提醒" || raw=="到期提醒" {return 0}
        let s=raw.filter{!$0.isWhitespace}.dropFirst(2).dropLast(2)
        if s=="半小时" {return 30}
        let unit=s.hasSuffix("小时") ? 60:s.hasSuffix("天") ? 1440:1
        guard let n=number(String(s.dropLast(unit==1440 ? 1:2))),n>0,n<=525600/unit else{return nil}
        return n*unit
    }
    static let clock=#"(?:早上|上午|中午|下午|晚上)?(?:2[0-3]|1[0-9]|0?[0-9]|十二|十一|[一二三四五六七八九十两])(?:[:：][0-5][0-9]|点(?:半|一刻|三刻|[0-5]?[0-9]分?|[一二三四五六七八九十]{1,3}分)?)"#
    static func minute(_ raw:String,inheritPM:Bool=false)->Int? {
        var s=raw
        let prefix=["早上","上午","中午","下午","晚上"].first{s.hasPrefix($0)}
        if let prefix {s.removeFirst(prefix.count)}
        let parts=s.components(separatedBy:CharacterSet(charactersIn:"点:："))
        guard parts.count==2,var hour=number(parts[0]) else{return nil}
        let pm=prefix.map{["下午","晚上","中午"].contains($0)} ?? inheritPM
        if pm && hour<12 {hour+=12}
        if (prefix=="上午" || prefix=="早上") && hour==12 {hour=0}
        let m=parts[1].replacingOccurrences(of:"分",with:"")
        guard let minute=["":0,"一刻":15,"半":30,"三刻":45][m] ?? number(m),minute<60 else{return nil}
        return hour*60+minute
    }
    static func extract(_ text:inout String)->(Int,Int?)? {
        let pair="(?<![0-9])" + clock + #"\s*(?:到|至|[-–—~～])\s*"# + clock + "(?![0-9])"
        if let span=text.range(of:pair,options:.regularExpression) {
            let parts=String(text[span]).filter{!$0.isWhitespace}.components(separatedBy:CharacterSet(charactersIn:"到至-–—~～"))
            guard parts.count==2,let start=minute(parts[0]),let finish=minute(parts[1],inheritPM:start>=720 && parts[1].contains("点")),finish != start else{return nil}
            text.removeSubrange(span)
            return (start,finish)
        }
        guard let span=text.range(of:"(?<![0-9])"+clock+"(?![0-9])",options:.regularExpression),
              let start=minute(String(text[span])) else{return nil}
        text.removeSubrange(span)
        return (start,nil)
    }
}

enum DaySection:String,CaseIterable,Identifiable {
    case pinned="置顶",all="全天",morning="上午",afternoon="下午",evening="晚上"
    var id:String {rawValue}
    static func bucket(_ row:Todo,_ date:Date)->Self {
        if row.isPinned(date){return .pinned}
        guard row.timed,let point=row.duration==nil ? row.due:row.blockStart else{return .all}
        let hour=Civil.cal.component(.hour,from:point)
        return hour<12 ? .morning:hour<18 ? .afternoon:.evening
    }
    static func groups(_ rows:[Todo],_ date:Date,priority:Bool)->[Self:[Todo]]{
        var result=Dictionary(grouping:rows,by:{bucket($0,date)})
        if !priority {
            for key in [Self.morning,.afternoon,.evening] {
                result[key]?.sort{a,b in
                    let x=a.duration==nil ? a.due:a.blockStart
                    let y=b.duration==nil ? b.due:b.blockStart
                    return (x ?? date)<(y ?? date)
                }
            }
        }
        return result
    }
}

struct ReplanRequest:Identifiable {
    let id=UUID()
    let ids:Set<UUID>
    var remove=false
    var overdue=false
    var wrapUp=false
}
enum ReplanChoice:Equatable {
    case date(Date),shift(Int),clear
}
extension Todo {
    mutating func replan(_ action:ReplanChoice,now:Date)->String? {
        guard !trashed,completed==nil else{return "已完成或已删除"}
        guard termID==nil else{return "请在课程表调课"}
        let date:Date
        switch action {
        case .clear:
            clearSchedule();later=nil;todayPin=nil;projectStart=nil
            return nil
        case .date(let day):date=day
        case .shift(let days):date=Civil.plus(due ?? now,days)
        }
        let day=Civil.cal.startOfDay(for:date)
        if let first=followingDays?.first,first<=Habit.key(day){return "与后续指定日期冲突"}
        if let until,Habit.key(day)>Habit.key(until){return "超出重复截止日"}
        if let due {
            shiftPlan(GanttGrid.days(Civil.cal.startOfDay(for:due),day))
        } else {due=day}
        if todayPin != Habit.key(day) {todayPin=nil}
        return nil
    }
}
struct ReplanPreview {
    struct Row:Identifiable {
        let before:Todo
        let after:Todo
        let reason:String?
        var id:UUID {before.id}
    }
    let rows:[Row]
    var edits:[Row]{rows.filter{$0.reason==nil && $0.before != $0.after}}
    init(_ items:[Todo],ids:Set<UUID>,action:ReplanChoice,now:Date){
        rows=items.compactMap{item -> Row? in
            guard ids.contains(item.id) else{return nil}
            var next=item
            let reason=next.replan(action,now:now)
            return Row(before:item,after:next,reason:reason)
        }
    }
    func apply(to data:inout Archive,selected:Set<UUID>?=nil)->Bool {
        let changes=Dictionary(uniqueKeysWithValues:edits.filter{selected?.contains($0.id) ?? true}.map{($0.id,$0)})
        guard !changes.isEmpty else{return false}
        let indices=data.items.indices.filter{changes[data.items[$0].id] != nil}
        guard indices.count==changes.count,indices.allSatisfy({data.items[$0]==changes[data.items[$0].id]?.before}) else{return false}
        for i in indices {data.items[i]=changes[data.items[i].id]!.after}
        return true
    }
}
struct ReplanSheet:View {
    @ObservedObject var store:Store
    let request:ReplanRequest
    let finished:()->Void
    @State private var selected:Set<UUID>
    @State private var date=Date()
    @State private var mode=0
    @State private var shift=1
    @State private var error=""
    @Environment(\.dismiss) private var dismiss
    init(store:Store,request:ReplanRequest,finished:@escaping ()->Void){
        self.store=store;self.request=request;self.finished=finished
        _selected=State(initialValue:request.ids)
        _date=State(initialValue:request.wrapUp ? Civil.plus(Date(),1):Date())
        _mode=State(initialValue:request.remove ? 2:0)
    }
    private func stamp(_ t:Todo)->String {
        t.due?.formatted(date:.abbreviated,time:t.timed ? .shortened:.omitted) ?? "无日期"
    }
    var body:some View {
        let action:ReplanChoice=mode==2 ? .clear:mode==1 ? .shift(shift):.date(date)
        let preview=ReplanPreview(store.data.items,ids:request.ids,action:action,now:Date())
        let changes=preview.edits.filter{selected.contains($0.id)}
        VStack(alignment:.leading,spacing:14){
            HStack{
                StudyHeading(request.wrapUp ? "今日收尾":request.overdue ? "整理逾期":"调整日期","SCHEDULE")
                Spacer()
                Picker("操作",selection:$mode){
                    Text("指定日期").tag(0);Text("顺延").tag(1);Text("取消日期").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width:295)
            }
            if mode==0 {
                HStack{
                    Button("今天"){date=Date()}
                    Button("明天"){date=Civil.plus(Date(),1)}
                    Button("下周一"){date=Civil.plus(Civil.week(Date()),7)}
                    Spacer()
                    DatePicker("日期",selection:$date,displayedComponents:.date)
                }
            } else if mode==1 {
                Stepper("从原截止日顺延 \(shift) 天，无日期时从今天算起",value:$shift,in:1...365)
            } else {
                Text("将清除任务日期、项目开始日、重复规则、提醒和今日置顶，保留任务及独立时间块。").foregroundStyle(.orange)
            }
            if mode != 2 {Text("按截止日调整，保留原有时刻、时长和提醒规则。独立时间块及稍后提醒保持原时间。").font(.callout).foregroundStyle(.secondary)}
            HStack{
                Button(selected.isEmpty ? "全选":"取消全选"){selected=selected.isEmpty ? request.ids:[]}
                Text("已选 \(selected.count) 项 · 将修改 \(changes.count) 项").monospacedDigit()
            }
            List(preview.rows){r in
                HStack{
                    Toggle(r.before.title,isOn:Binding(get:{selected.contains(r.id)},set:{on in
                        if on {selected.insert(r.id)}else{selected.remove(r.id)}
                    })).toggleStyle(.checkbox).lineLimit(2)
                    Spacer()
                    if let reason=r.reason {Text("跳过 · "+reason).foregroundStyle(.orange)}
                    else {Text(stamp(r.before)+" → "+stamp(r.after)).foregroundStyle(.secondary)}
                }.padding(.vertical,5)
            }
            if !error.isEmpty {Text(error).foregroundStyle(.orange)}
            HStack{
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("确认修改 \(changes.count) 项"){
                    var db=store.data
                    guard preview.apply(to:&db,selected:selected),store.commit(db) else{error="任务已变化或无法保存，请检查后重试。";return}
                    finished();dismiss();store.feedback("已修改 \(changes.count) 项 · ⌥⌘Z 撤销")
                }.buttonStyle(.borderedProminent).disabled(changes.isEmpty)
            }
        }.padding(22).frame(width:640,height:460)
    }
}
extension Home {
    func quickDate(_ item:Todo,_ date:Date){
        var db=store.data
        guard let i=db.items.firstIndex(where:{$0.id==item.id}) else{return}
        if let reason=db.items[i].replan(.date(date),now:Date()){store.feedback(reason);return}
        if store.commit(db){store.feedback("已调整日期 · ⌥⌘Z 撤销")}
    }
    @ViewBuilder func dateOptions(_ item:Todo)->some View {
        Button("今天"){quickDate(item,Date())}
        Button("明天"){quickDate(item,Civil.plus(Date(),1))}
        Button("下周一"){quickDate(item,Civil.plus(Civil.week(Date()),7))}
        Button("指定日期…"){replanning=ReplanRequest(ids:[item.id])}
        if item.due != nil {Button("取消日期…"){replanning=ReplanRequest(ids:[item.id],remove:true)}}
    }
}

func dayPlanningChecks(){
    let c=Civil.cal
    func point(_ d:Int,_ h:Int,_ m:Int=0)->Date {
        c.date(from:DateComponents(year:2027,month:1,day:d,hour:h,minute:m))!
    }
    let base=point(4,9)
    let meeting=Todo.capture("下周三下午两点开会，提前30分钟提醒",groups:[],now:base)
    precondition(meeting.title=="开会" && meeting.due==point(13,14) && meeting.alertDate==point(13,13,30))
    var range=Todo.capture("明天下午两点到四点备课，提前四十五分钟提醒",groups:[],now:base)
    precondition(range.title=="备课" && range.blockStart==point(5,14) && range.due==point(5,16))
    precondition(range.alertDate==point(5,13,15) && ScheduleDraft(range).result.alertDate==range.alertDate)
    let night=Todo.parse("明天23:30–01:00校稿",now:base)
    precondition(night.duration==90 && night.due==point(6,1))
    precondition(Todo.parse("上午九点一刻上课",now:base).due==point(4,9,15))
    range.projectStart=base
    var course=Todo(title:"课程");course.termID=UUID()
    var fixed=Todo(title:"重复",due:base);fixed.followingDays=[20270106]
    var done=Todo(title:"已完成");done.completed=base
    var db=Archive(items:[meeting,range,course,fixed,done])
    let preview=ReplanPreview(db.items,ids:Set(db.items.map(\.id)),action:.date(point(7,0)),now:base)
    precondition(preview.edits.count==2 && preview.rows.filter{$0.reason != nil}.count==3)
    precondition(preview.apply(to:&db,selected:[range.id]))
    precondition(db.items[0]==meeting && db.items[1].projectStart==point(6,9))
    precondition(db.items[1].alertDate==point(7,13,15) && db.items[1].duration==120)
    precondition(!preview.apply(to:&db) && db.items[0]==meeting)
    precondition(fixed.replan(.clear,now:base)==nil && fixed.due==nil && !fixed.repeatingSchedule)
    var pinned=Todo(title:"置顶",due:base);pinned.todayPin=Habit.key(base)
    let morning=Todo(title:"晨读",due:base,timed:true)
    let groups=DaySection.groups([pinned,fixed,morning,range,night],base,priority:false)
    precondition(groups.count==5 && groups[.pinned]?.first==pinned && groups[.evening]?.first==night)
    print("Day planning checks passed")
}
