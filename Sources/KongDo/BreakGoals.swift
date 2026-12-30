import SwiftUI

struct BreakGoal:Identifiable,Codable,Equatable {
    var id=UUID()
    var title=""
    var unit="字"
    var target=10000
    var progress=0
    var bookID:UUID?
    var valid:Bool {
        !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && !unit.isEmpty &&
        (1...100000000).contains(target) && (0...100000000).contains(progress)
    }
    func amount(_ books:[Manuscript],_ period:Recess,at date:Date)->Int {
        guard let bookID,let book=books.first(where:{$0.id==bookID}) else{return progress}
        let through=min(period.last,Habit.key(date))
        return book.log.filter{$0.key>=period.first && $0.key<=through}.values.reduce(0,+)
    }
}
extension Recess {
    var objectives:[BreakGoal]{targets ?? []}
    var validGoals:Bool {Set(objectives.map(\.id)).count==objectives.count && objectives.allSatisfy{$0.valid}}
}
struct BreakPace {
    let total:Int
    let left:Int
    let remaining:Int
    let elapsed:Int
    let next:Date
    let weekends:Bool
    static func count(_ a:Date,_ b:Date,_ weekends:Bool)->Int{
        let days=max(0,(Civil.cal.dateComponents([.day],from:a,to:b).day ?? -1)+1)
        if weekends {return days}
        let whole=days/7*5
        let tail=(0..<(days%7)).filter{Habit.weekday(Civil.plus(a,$0))<=5}.count
        return whole+tail
    }
    init(_ period:Recess,now:Date){
        let today=Civil.cal.startOfDay(for:now)
        let all=period.countWeekends ?? false
        weekends=all
        let begin=max(today,period.start)
        next=begin
        remaining=Self.count(begin,period.end,true)
        total=Self.count(period.start,period.end,all)
        left=Self.count(begin,period.end,all)
        elapsed=Self.count(period.start,min(today,period.end),all)
    }
    func advice(_ value:Int,_ goal:BreakGoal)->String {
        let delta=goal.target-value
        if delta<=0 {return "已达标"}
        if left==0 {return "无剩余计划日 · 尚差 \(delta) \(goal.unit)"}
        let need=Int(ceil(Double(delta)/Double(left)))
        let behind=value*total<goal.target*max(0,total-left)
        var text="每天需 \(need) \(goal.unit)"+(behind ? " · 进度落后":"")
        if value>0 && elapsed>0 {
            let days=Int(ceil(Double(delta)*Double(elapsed)/Double(value)))
            if days>max(0,total-elapsed) {text+=" · 按当前进度将超期"}
            else if days<=3660 {
                var d=next,n=days
                while n>0 {
                    d=Civil.plus(d,1)
                    if weekends || Habit.weekday(d)<=5 {n-=1}
                }
                text+=" · 预计 "+d.formatted(date:.abbreviated,time:.omitted)
            }
        }
        return text
    }
}

struct BreakGoals:View {
    @ObservedObject var store:Store
    let id:UUID
    @State private var editing:BreakGoal?
    @Environment(\.dismiss) var dismiss
    var period:Recess? {store.data.school.breaks.first{$0.id==id}}
    func update(_ edit:(inout Recess)->Void){
        var data=store.data
        guard let i=data.school.breaks.firstIndex(where:{$0.id==id}) else{return}
        var p=data.school.breaks[i]
        edit(&p)
        data.school.recesses?[i]=p
        if p.validGoals && store.commit(data){editing=nil}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:15){
            if let p=period {
                let pace=BreakPace(p,now:Date())
                HStack{
                    StudyHeading(p.season.rawValue+"专项计划","SEASON PLAN")
                    Spacer()
                    Text(p.caption)
                }
                HStack{
                    Text("剩余 \(pace.remaining) 天 · 可用 \(pace.left) / \(pace.total) 天").font(.headline)
                    Spacer()
                    Toggle("计入周末",isOn:Binding(get:{p.countWeekends ?? false},set:{value in update{$0.countWeekends=value}}))
                }
                Text("剩余天数含今天，默认仅周一至周五为计划日。预计日期按已过计划日的平均进度推算，未扣除法定假日。").font(.caption).foregroundStyle(.secondary)
                List(p.objectives){goal in
                    let n=goal.amount(store.data.school.books,p,at:Date())
                    VStack(alignment:.leading,spacing:7){
                        HStack{
                            Text(goal.title).font(.folio(17))
                            Spacer()
                            Text("\(n) / \(goal.target) \(goal.unit)").monospacedDigit()
                            Button("更新"){editing=goal}
                        }
                        ProgressView(value:Double(min(n,goal.target)),total:Double(goal.target))
                        Text(pace.advice(n,goal)).foregroundStyle(.secondary)
                    }.padding(.vertical,6)
                }.overlay{if p.objectives.isEmpty {Text("添加写作、论文、阅读或备课目标").foregroundStyle(.secondary)}}
                HStack{
                    Button("添加目标",systemImage:"plus"){editing=BreakGoal()}.buttonStyle(.borderedProminent)
                    Spacer()
                    Button("完成"){dismiss()}.keyboardShortcut(.cancelAction)
                }
            }
        }.padding(22).frame(width:650,height:490).background(StudyPaper())
        .sheet(item:$editing){g in
            BreakGoalEditor(goal:g,books:store.data.school.books,existing:period?.objectives.contains{$0.id==g.id} ?? false){value in
                update{p in
                    var rows=p.objectives
                    if let i=rows.firstIndex(where:{$0.id==g.id}) {
                        if let value {rows[i]=value} else {rows.remove(at:i)}
                    } else if let value {rows.append(value)}
                    p.targets=rows
                }
            }
        }
    }
}
struct BreakGoalEditor:View {
    @State var goal:BreakGoal
    let books:[Manuscript]
    let existing:Bool
    let save:(BreakGoal?)->Void
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack(spacing:16){
            Form{
                Picker("进度来源",selection:$goal.bookID){
                    Text("手动登记").tag(nil as UUID?)
                    ForEach(books){book in Text(book.name).tag(Optional(book.id))}
                }.onChange(of:goal.bookID){
                    if let b=books.first(where:{$0.id==goal.bookID}) {goal.unit="字";if goal.title.isEmpty {goal.title=b.name}}
                }
                TextField("目标名称",text:$goal.title)
                Picker("单位",selection:$goal.unit){
                    ForEach(["字","篇","本","页","讲","项","小时"],id:\.self){Text($0).tag($0)}
                }.disabled(goal.bookID != nil)
                TextField("假期目标",value:$goal.target,format:.number)
                if goal.bookID==nil {TextField("累计完成",value:$goal.progress,format:.number)}
                else {Text("只累计假期内截至今天的每日字数，不含初始字数。").font(.caption)}
            }
            HStack{
                if existing {Button("删除目标",role:.destructive){save(nil)}}
                Spacer()
                Button("取消"){dismiss()}
                Button("保存"){save(goal)}.disabled(!goal.valid).keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width:430)
    }
}
