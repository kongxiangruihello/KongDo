import SwiftUI

struct CalendarNavigator:View {
    @ObservedObject var store:Store
    @Binding var focus:Date
    @Binding var list:UUID?
    @Binding var onlyLessons:Bool
    @AppStorage("calendarKinds") private var kinds=true
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16){
                DatePicker("选择日期",selection:$focus,displayedComponents:.date).datePickerStyle(.graphical).labelsHidden().frame(maxWidth:.infinity)
                Divider()
                if let holiday=store.data.school.vacation(focus){
                    Label(holiday.season.rawValue+" · "+holiday.status(focus),systemImage:holiday.season.symbol).foregroundStyle(holiday.season.color)
                }
                ForEach(store.data.school.terms.filter{(1...$0.weeks).contains($0.number(focus))}){t in
                    Label(t.name+" · 第 \(t.number(focus)) 周",systemImage:"graduationcap")
                }
                Text("日历筛选").font(.folio(17))
                Toggle("仅显示课程",isOn:$onlyLessons)
                Picker("清单",selection:$list){
                    Text("全部清单").tag(nil as UUID?)
                    ForEach(store.data.groups.filter{!$0.isFolder}){g in Text(g.name).tag(Optional(g.id))}
                }.labelsHidden()
                Divider()
                if kinds {
                    ForEach(CalendarKind.allCases,id:\.rawValue){kind in
                        Label(kind.rawValue,systemImage:kind.icon).foregroundStyle(kind == .meeting ? Color.indigo:kind == .block ? Color.orange:Color.accentColor)
                    }
                } else {ForEach(WorkArea.allCases){area in
                    HStack{Circle().fill(area.tone).frame(width:9,height:9);Text(area.rawValue)}
                }}
            }.padding(12)
        }.background(.regularMaterial)
    }
}
struct TrayEntry:Identifiable {
    let id:UUID
}
struct CalendarInbox:View {
    @ObservedObject var store:Store
    let date:Date
    let list:UUID?
    let open:(Todo)->Void
    let manage:(UUID)->Void
    let plan:()->Void
    @State private var tab=0
    var body:some View {
        let day=Civil.cal.startOfDay(for:Date())
        let jobs=store.data.items.filter{t in
            guard !t.trashed,t.completed==nil,list==nil || list==t.list else{return false}
            if tab==1 {return (t.due ?? .distantFuture)<(t.timed ? Date():day)}
            if tab==2 {return t.occurs(Civil.cal.startOfDay(for:date)) || t.work.contains{Civil.cal.isDate($0.start,inSameDayAs:date)}}
            return t.schedulable && (t.openMinutes>0 || t.work.contains{!$0.done && !$0.locked && $0.end<Date()})
        }.sorted(by:Allocation.ordered)
        return VStack(alignment:.leading,spacing:12){
            Text("排程助手").font(.folio(19))
            Picker("任务",selection:$tab){
                Text("待排").tag(0);Text("逾期").tag(1);Text("当日").tag(2)
            }.labelsHidden().pickerStyle(.segmented)
            Text(tab==2 ? date.formatted(date:.abbreviated,time:.omitted):"拖至时间轴添加工作时段").font(.caption).foregroundStyle(.secondary)
            ScrollView{
                LazyVStack(alignment:.leading,spacing:8){
                    if jobs.isEmpty {Text("暂无任务").foregroundStyle(.secondary).padding()}
                    ForEach(jobs){t in
                        VStack(alignment:.leading,spacing:7){
                            Button{open(t)}label:{Text(t.title).lineLimit(2).multilineTextAlignment(.leading)}.buttonStyle(.plain)
                            if let due=t.due {Text(due.formatted(date:.abbreviated,time:t.timed ? .shortened:.omitted)).font(.caption).foregroundStyle(.secondary)}
                            if t.schedulable {
                                Button("时间块 · \(t.planned)/\(t.estimateMinutes) 分"){manage(t.id)}.buttonStyle(.borderless)
                                if t.work.contains(where:{!$0.done && !$0.locked && $0.end<Date()}){Text("建议重新规划").font(.caption).foregroundStyle(.orange)}
                            }
                        }.padding(10).frame(maxWidth:.infinity,alignment:.leading)
                        .background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:9))
                        .draggable(t.schedulable ? "add:"+t.id.uuidString:t.id.uuidString)
                    }
                }
            }
            Button("智能排程",systemImage:"wand.and.stars",action:plan).buttonStyle(.borderedProminent)
        }.padding(12).background(.regularMaterial)
    }
}
struct RangeCanvas:View {
    let date:Date
    let scale:CalendarScale
    let limit:Int
    let create:(Int,Int)->Void
    @GestureState private var range:ClosedRange<Int>?
    func bounds(_ v:DragGesture.Value)->ClosedRange<Int>{
        scale.selection(v.startLocation.y,v.location.y,limit:limit)
    }
    var body:some View {
        Rectangle().fill(Civil.cal.isDateInToday(date) ? Color.accentColor.opacity(0.05):Color.primary.opacity(0.001))
            .overlay(alignment:.top){
                if let r=range {
                    RoundedRectangle(cornerRadius:6).fill(Color.accentColor.opacity(0.25)).frame(height:CGFloat(r.upperBound-r.lowerBound)*scale.unit)
                        .overlay(Text("\(r.upperBound-r.lowerBound) 分").font(.caption)).offset(y:CGFloat(r.lowerBound)*scale.unit).allowsHitTesting(false)
                }
            }.contentShape(Rectangle())
            .onTapGesture(count:2,coordinateSpace:.local){p in create(scale.minute(p.y,limit:limit),60)}
            .gesture(DragGesture(minimumDistance:6).updating($range){v,r,_ in r=bounds(v)}.onEnded{v in
                let r=bounds(v);create(r.lowerBound,r.upperBound-r.lowerBound)
            })
    }
}
