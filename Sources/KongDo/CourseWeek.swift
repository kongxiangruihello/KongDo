import SwiftUI

extension WeekSchedule {
    var lessons:[Todo] {columns.flatMap{$0}}
    var starts:[Int] {Set(lessons.compactMap{$0.blockStart.map(BellPeriod.minute)}).sorted()}
    var weekendBusy:Bool {columns.suffix(2).contains{!$0.isEmpty}}
    var span:String {
        let fmt=Date.FormatStyle().month(.twoDigits).day(.twoDigits)
        return days[0].formatted(fmt)+" – "+days[6].formatted(fmt)
    }
    func rows(at minute:Int,day:Int,compact:Bool)->[Todo] {
        if !compact {return cell(minute,day)}
        return columns[day].filter{$0.blockStart.map(BellPeriod.minute)==minute}
    }
    func proposal(_ token:String,day:Int,minute:Int)->(Todo,Date)? {
        guard days.indices.contains(day),(0..<1440).contains(minute),
              let source=lessons.first(where:{$0.lessonToken==token}),
              source.completed==nil,source.timed,
              let start=Civil.cal.date(bySettingHour:minute/60,minute:minute%60,second:0,of:days[day],matchingPolicy:.strict),
              Civil.cal.isDate(start,inSameDayAs:days[day]),source.blockStart != start else{return nil}
        return (source,start)
    }
}
extension Todo {
    var lessonToken:String {"kongdo.lesson."+id.uuidString+"."+String(blockStart?.timeIntervalSince1970 ?? 0)}
    func matchesLesson(_ query:String)->Bool {
        guard !query.isEmpty else{return true}
        let terms=query.split(whereSeparator:{$0.isWhitespace})
        return terms.allSatisfy{term in
            [title,subject,classPlace].contains{$0.localizedStandardContains(String(term))}
        }
    }
}
extension Archive {
    func lessonConflicts(_ row:Todo)->[Todo]{
        guard let start=row.blockStart,let end=row.due else{return []}
        var hits=[Todo]()
        for other in items where !other.trashed && other.completed==nil && other.id != row.id {
            if row.overlaps(other){hits.append(other)}
            for block in other.work where !block.done && block.start<end && block.end>start {
                hits.append(block.display(other))
            }
        }
        return hits.sorted{($0.blockStart ?? .distantFuture)<($1.blockStart ?? .distantFuture)}
    }
}

struct WeekStrip:View {
    let grid:WeekSchedule
    @Binding var compact:Bool
    @Binding var foldWeekend:Bool
    @AppStorage("teachingUnit") private var unit=45
    @Environment(\.deskTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    var body:some View {
        let rows=grid.lessons
        let load=CourseHours("",rows)
        let hours=(Double(load.minutes)/Double(max(1,unit))).formatted(.number.precision(.fractionLength(0...2)))
        return HStack(spacing:14){
            Text(grid.span).font(.folio(17)).foregroundStyle(theme.title(scheme))
            Divider().frame(height:16)
            Text("已授 \(load.taught) / \(load.sessions) 次")
            Text("共 \(hours) 学时").help("每学时 \(unit) 分钟，按节次排课扣除课间休息")
            Text("待备课 \(rows.filter{$0.completed==nil && !$0.prepared}.count) 次")
                .help("未授课且未建立备课清单，或清单尚未全部完成")
            Spacer(minLength:4)
            Toggle("仅看有课时段",isOn:$compact)
            Toggle("折叠空闲周末",isOn:$foldWeekend)
        }.toggleStyle(.checkbox).font(.callout).monospacedDigit()
            .padding(.horizontal,14).padding(.vertical,10)
            .background(theme.rail(scheme),in:RoundedRectangle(cornerRadius:theme.radius))
    }
}

struct LessonDayPanel:View {
    let day:Date
    let rows:[Todo]
    let conflicts:Set<UUID>
    let edit:(Todo)->Void
    let change:(Todo)->Void
    let complete:(Todo)->Void
    let add:()->Void
    @Environment(\.dismiss) private var dismiss
    private func perform(_ action:@escaping ()->Void){
        dismiss()
        DispatchQueue.main.async{action()}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack{
                Text(day.formatted(.dateTime.month().day().weekday(.wide))).font(.folio(20))
                Spacer()
                Button("排课",systemImage:"plus"){perform(add)}
            }
            if rows.isEmpty {Text("当天暂无课程").foregroundStyle(.secondary)}
            else {
                ScrollView {
                    VStack(alignment:.leading,spacing:14){
                        ForEach(rows){t in
                            VStack(alignment:.leading,spacing:6){
                                Divider()
                                HStack{
                                    Text(t.courseTime).bold().monospacedDigit()
                                    if conflicts.contains(t.id){Label("时间冲突",systemImage:"exclamationmark.triangle").foregroundStyle(.orange)}
                                    Spacer()
                                    Text(t.completed != nil ? "已授课":t.prepared ? "已备课":"待备课").font(.caption)
                                }
                                Text(t.title).font(.folio(17))
                                if !t.subject.isEmpty {Text(t.subject)}
                                if !t.classPlace.isEmpty {Label(t.classPlace,systemImage:"mappin.and.ellipse").foregroundStyle(.secondary)}
                                HStack{
                                    Button("课程档案"){perform{edit(t)}}
                                    if t.completed==nil {Button("调课"){perform{change(t)}}}
                                    Spacer()
                                    Button(t.completed==nil ? "标记已授课":"撤销已授课"){perform{complete(t)}}
                                }.controlSize(.small)
                            }.fixedSize(horizontal:false,vertical:true)
                        }
                    }
                }.frame(height:rows.count==1 ? 205:365)
            }
        }.padding(18).frame(width:405)
    }
}
