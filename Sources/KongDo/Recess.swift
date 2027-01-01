import SwiftUI

enum SeasonBreak:String,Codable,CaseIterable {
    case winter="寒假",summer="暑假"
    var symbol:String {self == .winter ? "snowflake":"sun.max.fill"}
    var color:Color {self == .winter ? .blue:.orange}
}

struct Recess:Codable,Identifiable,Equatable {
    var id=UUID()
    var season:SeasonBreak
    var first:Int
    var last:Int
    var note=""
    var targets:[BreakGoal]?
    var countWeekends:Bool?
    var opening:Int?
    init(_ season:SeasonBreak,from start:Date,to end:Date){
        self.season=season;first=Habit.key(start);last=Habit.key(end)
    }
    static func date(_ key:Int)->Date? {
        guard (10000101...99991231).contains(key),
              let d=Civil.cal.date(from:DateComponents(year:key/10000,month:key/100%100,day:key%100)),
              Habit.key(d)==key else{return nil}
        return d
    }
    var start:Date {Self.date(first) ?? .distantPast}
    var end:Date {Self.date(last) ?? .distantPast}
    var days:Int {(Civil.cal.dateComponents([.day],from:start,to:end).day ?? 0)+1}
    var valid:Bool {validGoals && (opening.map{$0>last && Self.date($0) != nil} ?? true) && first<=last && Self.date(first) != nil && Self.date(last) != nil}
    func includes(_ date:Date)->Bool {let key=Habit.key(date);return key>=first && key<=last}
    func containsClass(_ task:Todo)->Bool{
        guard !task.trashed,task.termID != nil,let begin=task.blockStart,let finish=task.due else{return false}
        return includes(begin) || (begin<start && finish>start)
    }
    var caption:String {
        start.formatted(date:.abbreviated,time:.omitted)+" — "+end.formatted(date:.abbreviated,time:.omitted)
    }
    func status(_ now:Date)->String{
        let today=Civil.cal.startOfDay(for:now)
        if Habit.key(now)>last {return "已结束"}
        if Habit.key(now)<first {return "还有 \(Civil.cal.dateComponents([.day],from:today,to:start).day ?? 0) 天"}
        return "第 \((Civil.cal.dateComponents([.day],from:start,to:today).day ?? 0)+1) 天"
    }
}
extension Academy {
    var breaks:[Recess]{recesses ?? []}
    func vacation(_ date:Date)->Recess? {breaks.first{$0.includes(date)}}
    func collides(_ value:Recess)->Bool {
        breaks.contains{$0.id != value.id && $0.first<=value.last && value.first<=$0.last}
    }
    var validBreaks:Bool {
        let rows=breaks.sorted{$0.first<$1.first}
        return Set(rows.map(\.id)).count==rows.count && rows.allSatisfy{$0.valid} &&
            zip(rows,rows.dropFirst()).allSatisfy{$0.0.last<$0.1.first}
    }
    func teachingDates(_ lessons:[Todo],skip:Bool)->[Todo] {
        guard skip,!breaks.isEmpty else{return lessons}
        return lessons.filter{lesson in !breaks.contains{$0.containsClass(lesson)}}
    }
}
struct RecessPage:View {
    @ObservedObject var store:Store
    @State private var editing:Recess?
    @State private var planning:Recess?
    @State private var removing:Recess?
    @State private var now=Date()
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            HStack(spacing:12){
                StudyHeading("寒暑假","ACADEMIC CALENDAR")
                Spacer()
                ForEach(SeasonBreak.allCases,id:\.self){kind in
                    Button("添加"+kind.rawValue,systemImage:kind.symbol){
                        editing=Recess(kind,from:Date(),to:Date())
                    }
                }
            }
            Text("按学校校历填写起止日期，首尾两天均计入假期。新排课默认跳过假期，已有课程与教学周编号保持不变。").foregroundStyle(.secondary)
            if store.data.school.breaks.isEmpty {
                ContentUnavailableView("尚未设置寒暑假",systemImage:"calendar.badge.plus",description:Text("添加后可在学期课表和日历中查看，支持跨年寒假。"))
            } else {
                ScrollView{
                    LazyVStack(spacing:12){
                        ForEach(store.data.school.breaks.sorted{$0.first>$1.first}){v in row(v)}
                    }.padding(3)
                }
            }
        }.padding(22)
        .onReceive(Timer.publish(every:60,on:.main,in:.common).autoconnect()){now=$0}
        .sheet(item:$planning){v in BreakGoals(store:store,id:v.id)}
        .sheet(item:$editing){v in RecessEditor(store:store,value:v)}
        .alert("删除这段假期？",isPresented:Binding(get:{removing != nil},set:{if !$0 {removing=nil}}),presenting:removing){v in
            Button("取消",role:.cancel){}
            Button("删除",role:.destructive){store.data.school.recesses=store.data.school.breaks.filter{$0.id != v.id}}
        }message:{_ in Text("删除假期及其专项计划，保留书稿原始记录。原有课程保留，之前跳过的课程不会自动补排。")}
    }
    func row(_ v:Recess)->some View {
        let lessons=store.data.items.filter{v.containsClass($0)}
        return VStack(alignment:.leading,spacing:10){
            HStack{
                Image(systemName:v.season.symbol).foregroundStyle(v.season.color).font(.title2)
                Text(v.season.rawValue).font(.folio(22))
                Text(v.caption).monospacedDigit()
                Text("共 \(v.days) 天 · "+v.status(now)).foregroundStyle(.secondary)
                Spacer()
                Button("专项计划"){planning=v}.buttonStyle(.borderedProminent)
                Button("查看日历"){store.breakTarget=v.start;store.module = .calendar}
                Button("编辑"){editing=v}
                Button("删除",role:.destructive){removing=v}
            }
            HStack(spacing:16){
                ProgressView(value:Double(v.dayIndex(now)),total:Double(max(1,v.days))).tint(v.season.color).frame(maxWidth:240)
                Text("假期进度 "+String(v.dayIndex(now))+" / "+String(v.days)+" 天").monospacedDigit()
                Spacer()
                Label(v.openingLabel(now),systemImage:"graduationcap").foregroundStyle(.secondary)
            }.font(.callout)
            if !v.note.isEmpty {Text(v.note).textSelection(.enabled)}
            if !lessons.isEmpty {
                DisclosureGroup("假期内已有 \(lessons.count) 节课"){
                    ForEach(lessons.sorted{($0.blockStart ?? v.start)<($1.blockStart ?? v.start)}){t in
                        HStack{Text(t.title);Spacer();Text((t.blockStart ?? v.start).formatted())}
                    }
                }
            }
        }.deskCard()
    }
}

struct RecessEditor:View {
    @ObservedObject var store:Store
    @State var value:Recess
    @Environment(\.dismiss) var dismiss
    var body:some View {
        let clash=store.data.school.collides(value)
        let existing=store.data.items.filter{value.containsClass($0)}.count
        return VStack(alignment:.leading,spacing:18){
            StudyHeading("设置寒暑假","ACADEMIC CALENDAR")
            Picker("类型",selection:$value.season){
                ForEach(SeasonBreak.allCases,id:\.self){s in Text(s.rawValue).tag(s)}
            }.pickerStyle(.segmented)
            DatePicker("假期首日",selection:Binding(get:{value.start},set:{new in
                value.first=Habit.key(new);value.last=max(value.first,value.last)
            }),displayedComponents:.date)
            DatePicker("假期末日",selection:Binding(get:{value.end},set:{value.last=Habit.key($0)}),in:value.start...,displayedComponents:.date)
            Toggle("按校历设置开学日",isOn:Binding(get:{value.opening != nil},set:{on in
                value.opening=on ? Habit.key(Civil.plus(value.end,1)):nil
            }))
            if value.opening != nil {
                DatePicker("开学日",selection:Binding(get:{value.opening.flatMap(Recess.date) ?? Civil.plus(value.end,1)},set:{value.opening=Habit.key($0)}),in:Civil.plus(value.end,1)...,displayedComponents:.date)
            }
            TextField("备注，例如学年、返校安排",text:$value.note)
            if clash {Text("与其他假期重叠，请核对起止日期。").foregroundStyle(.orange)}
            else {Text("共 \(value.days) 天 · 保留已有 \(existing) 节课").foregroundStyle(.secondary)}
            HStack{
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){
                    var data=store.data
                    var rows=data.school.breaks.filter{$0.id != value.id}
                    rows.append(value)
                    data.school.recesses=rows
                    if data.school.validBreaks && store.commit(data){dismiss()}
                }.disabled(clash || !value.valid).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width:450)
        .onChange(of:value.last){
            if let opening=value.opening,opening<=value.last {value.opening=Habit.key(Civil.plus(value.end,1))}
        }
    }
}

func recessChecks()throws{
    let first=Recess.date(20261228)!
    let end=Civil.plus(first,7)
    let v=Recess(.winter,from:first,to:end)
    let term=Term(name:"测试",first:first)
    let rows=term.lessons("教学",room:"",weekday:1,hour:first,length:90,range:1...4,strideBy:1)
    var data=Archive(items:rows,academy:Academy(terms:[term]))
    data.school.recesses=[v]
    precondition(v.days==8 && v.includes(first) && v.includes(end) && !v.includes(Civil.plus(end,1)))
    precondition(data.school.teachingDates(rows,skip:true)==Array(rows.dropFirst(2)) && data.school.teachingDates(rows,skip:false)==rows)
    precondition(data.school.collides(Recess(.summer,from:end,to:Civil.plus(end,1))) && data.items==rows)
    let summer=Recess(.summer,from:Recess.date(20270701)!,to:Recess.date(20270831)!)
    data.school.recesses?.append(summer)
    precondition(summer.days==62 && !data.school.collides(summer))
    let copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(data)).validated()
    precondition(copy==data && copy.school.vacation(first)==v)
    print("Recess checks passed: inclusive boundaries, cross-year dates, summer, overlap, optional skipping, existing lessons and backup")
}
