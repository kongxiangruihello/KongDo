import SwiftUI

struct CourseHours:Identifiable {
    let id:String
    let sessions:Int
    let taught:Int
    let minutes:Int
    let delivered:Int
    init(_ title:String,_ lessons:[Todo]){
        id=title
        sessions=lessons.count
        let done=lessons.filter{$0.completed != nil}
        taught=done.count
        minutes=lessons.reduce(0){$0+$1.teachingMinutes}
        delivered=done.reduce(0){$0+$1.teachingMinutes}
    }
    func line(_ unit:Int)->String {
        func hours(_ m:Int)->String {
            (Double(m)/Double(max(1,unit))).formatted(.number.precision(.fractionLength(0...2)))
        }
        return "已授课 \(taught) 次 · \(hours(delivered)) 学时　已排课 \(sessions) 次 · \(hours(minutes)) 学时　"+remaining(unit)
    }
}

struct TeachingLoad {
    let total:CourseHours
    let courses:[CourseHours]
    let unit:Int
    static func schoolYear(_ date:Date)->Int {
        let key=Habit.key(date)
        return key/10000-(key%10000<901 ? 1:0)
    }
    static func range(_ year:Int)->ClosedRange<Int> {
        (year*10000+901)...((year+1)*10000+831)
    }
    init(_ db:Archive,term:UUID?=nil,days:ClosedRange<Int>?=nil,minutes:Int){
        unit=min(120,max(1,minutes))
        let known=Set(db.school.terms.map(\.id))
        let lessons=db.items.filter{t in
            guard let id=t.termID,known.contains(id),!t.trashed,t.timed,let date=t.blockStart else{return false}
            return (term==nil || term==id) && (days?.contains(Habit.key(date)) ?? true)
        }
        total=CourseHours("合计",lessons)
        courses=Dictionary(grouping:lessons,by:{$0.title.trimmingCharacters(in:.whitespacesAndNewlines)})
            .map{CourseHours($0.key,$0.value)}.sorted{$0.id.localizedStandardCompare($1.id) == .orderedAscending}
    }
    var basis:String {"每学时 \(unit) 分钟，按开课日折算，按节次排课扣除节间休息。仅完成的课程计入已授课，停课和回收站记录不计。"}
    var document:String {
        (["## 教学工作量",total.line(unit),basis]+courses.map{$0.id+"　"+$0.line(unit)}).joined(separator:"\n\n")
    }
}

struct TeachingSheet:View {
    @ObservedObject var store:Store
    let term:Term
    @State private var byYear=false
    @State private var year:Int
    @AppStorage("teachingUnit") private var unit=45
    @Environment(\.dismiss) private var dismiss
    init(store:Store,term:Term){
        self.store=store;self.term=term
        _year=State(initialValue:TeachingLoad.schoolYear(term.first))
    }
    var body:some View {
        let load=TeachingLoad(store.data,term:byYear ? nil:term.id,days:byYear ? TeachingLoad.range(year):nil,minutes:unit)
        VStack(alignment:.leading,spacing:16){
            HStack{
                StudyHeading("教学工作量","TEACHING")
                Spacer()
                Button("完成"){dismiss()}.keyboardShortcut(.cancelAction)
            }
            HStack{
                Picker("范围",selection:$byYear){Text("本学期").tag(false);Text("学年").tag(true)}
                    .labelsHidden().pickerStyle(.segmented).frame(width:160)
                if byYear {
                    Stepper(String(year)+" 年 9 月至 "+String(year+1)+" 年 8 月",value:$year,in:1000...9998)
                } else {Text(term.name).lineLimit(1)}
                Spacer()
                Stepper("每学时 \(unit) 分钟",value:$unit,in:1...120)
            }
            Text(load.total.line(unit)).font(.folio(18)).lineLimit(2).padding(18).frame(maxWidth:.infinity,alignment:.leading)
                .background(Color.accentColor.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
            Text(load.basis).font(.callout).foregroundStyle(.secondary)
            if load.courses.isEmpty {ContentUnavailableView("暂无排课",systemImage:"calendar")}
            else {
                List(load.courses){row in
                    VStack(alignment:.leading,spacing:7){
                        HStack{
                            Text(row.id).font(.headline).lineLimit(2)
                            Spacer()
                            Text(String(row.taught*100/max(row.sessions,1))+"%").monospacedDigit()
                        }
                        ProgressView(value:Double(row.taught),total:Double(max(1,row.sessions)))
                        Text(row.line(unit)).monospacedDigit().foregroundStyle(.secondary)
                    }.padding(.vertical,8)
                }
            }
        }.padding(22).frame(width:760,height:490)
    }
}
