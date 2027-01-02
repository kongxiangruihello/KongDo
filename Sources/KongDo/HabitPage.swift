import SwiftUI

struct HabitPage:View {
    @ObservedObject var store:Store
    let stats:HabitStats
    let edit:()->Void
    @State private var chosen:Date?
    @State private var annual=false
    @State private var amount=0
    @State private var entering=false
    var h:Habit {stats.habit}
    var color:Color {tones[h.color]}
    var c:Calendar {Civil.cal}
    var date:Date {chosen ?? stats.today}
    var unit:String {h.rhythm == .weekly ? "周":"天"}
    var manual:Int {h.manual[Habit.key(date)] ?? 0}
    var skip:SkipRecord? {h.skips?[Habit.key(date)]}
    var canLog:Bool {skip==nil && !h.archived && h.scheduled(date) && date<=stats.today}
    func log(_ n:Int){
        guard let i=store.data.habits?.firstIndex(where:{$0.id==h.id}) else{return}
        store.data.habits?[i].log(n,on:date)
    }
    var body:some View {
        ScrollView{
            VStack(alignment:.leading,spacing:16){
                HStack {
                    VStack(alignment:.leading,spacing:5){
                        Text(h.name).font(.title.bold()).lineLimit(2)
                        Text("\(h.rhythm.rawValue) · 目标 \(h.target) \(h.unit)").foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !h.archived {
                        Button(store.book.active==nil ? "番茄钟":"查看计时",systemImage:"timer"){
                            if store.book.active==nil {store.focusRequest=h.id}
                            store.module = .focus
                        }.disabled(store.book.active==nil && !h.availableForFocus(stats.today))
                    }
                    Button("编辑",action:edit)
                }
                if !h.archived {
                    Label(h.skips?[Habit.key(stats.today)] != nil ? "今天已跳过":h.scheduled(stats.today) ? "今日番茄钟 · "+h.focusHint(.tomato):"今天不是计划日",systemImage:"timer")
                        .font(.callout).foregroundStyle(.secondary)
                }
                HStack {
                    metric("连续达标","\(stats.streak) "+unit)
                    metric("累计达标","\(stats.hits) / \(stats.periods.count) "+unit)
                    metric("达标率","\(stats.rate)%")
                }
                HStack {
                    Text(date.formatted(.dateTime.year().month().day().weekday())).font(.headline)
                    Spacer()
                    Text(h.rhythm == .weekly ? "该周累计 \(stats.total(date)) \(h.unit)":"当日累计 \(stats.count(date)) \(h.unit)").foregroundStyle(color)
                    if stats.done(date) && h.scheduled(date) {Image(systemName:"checkmark.seal.fill").foregroundStyle(color)}
                }
                if !stats.detail(Habit.key(date)).isEmpty {
                    Text(stats.detail(Habit.key(date))).font(.callout).foregroundStyle(.secondary)
                }
                ProgressView(value:min(Double(h.target),Double(stats.total(date))),total:Double(h.target))
                HStack{
                    Text("手动 \(manual) "+h.unit).font(.callout)
                    Spacer()
                    if let skip {
                        Text(skip.label).foregroundStyle(.orange).textSelection(.enabled)
                        if !h.archived {Menu("操作"){HabitSkipActions(store:store,habit:h,day:date)}.fixedSize()}
                    } else if canLog {
                        if stats.count(date)==0 && !stats.done(date) {
                            Menu("更多"){HabitSkipActions(store:store,habit:h,day:date)}.fixedSize()
                        }
                        Button("＋1"){log(manual+1)}
                        Button("设置数值"){amount=manual;entering=true}
                        if manual>0 {Button("清除手动记录"){log(0)}}
                        if !stats.done(date){
                            Button(date==stats.today ? "打卡达标":"补签达标"){log(manual+h.target-stats.total(date))}.buttonStyle(.borderedProminent)
                        }
                    } else {Text(h.archived ? "已归档":"非计划日").foregroundStyle(.secondary)}
                }
                Divider()
                HStack {
                    Text(annual ? String(c.component(.year,from:date))+" 年":date.formatted(.dateTime.year().month(.wide))).font(.headline)
                    Button{shift(-1)}label:{Image(systemName:"chevron.left")}.disabled(c.component(.year,from:date)<=1970)
                    Button{shift(1)}label:{Image(systemName:"chevron.right")}.disabled(c.isDate(date,equalTo:stats.today,toGranularity:annual ? .year:.month))
                    Button("今天"){chosen=nil}
                    Spacer()
                    Picker("范围",selection:$annual){Text("月历").tag(false);Text("全年").tag(true)}.pickerStyle(.segmented).labelsHidden().frame(width:140)
                }
                if annual {yearMap} else {monthMap}
                Text("右键日期可跳过或撤销 · 橙色表示跳过 · 跳过当天不影响周目标").font(.caption).foregroundStyle(.secondary)
                trend
                history
            }.padding(23)
        }.tint(color)
        .sheet(isPresented:$entering){
            VStack(alignment:.leading,spacing:16){
                Text(date.formatted(date:.abbreviated,time:.omitted)).font(.headline)
                TextField("手动记录（"+h.unit+"）",value:$amount,format:.number)
                HStack {
                    Spacer()
                    Button("取消"){entering=false}.keyboardShortcut(.cancelAction)
                    Button("保存"){log(amount);entering=false}.disabled(!(0...10000000).contains(amount)).keyboardShortcut(.defaultAction)
                }
            }.padding(24).frame(width:310)
        }
    }
    private func shift(_ n:Int){
        if let d=c.date(byAdding:annual ? .year:.month,value:n,to:date){chosen=min(d,stats.today)}
    }
    private func metric(_ title:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:6){
            Text(title).font(.callout).foregroundStyle(.secondary)
            Text(value).font(.system(size:22,weight:.semibold,design:.rounded))
        }.frame(maxWidth:.infinity,alignment:.leading).padding(12).background(color.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
    }
    private func cell(_ d:Date,_ visible:Bool,_ small:Bool)->some View {
        let count=stats.count(d)
        let valid=h.scheduled(d) && d<=stats.today
        let record=h.skips?[Habit.key(d)]
        let detail:String=record?.label ?? (String(count)+" "+h.unit)
        let hint:String=d.formatted(date:.abbreviated,time:.omitted)+" · "+detail
        let tile=dayTile(d,small,valid,count,record != nil)
        return tile.opacity(visible ? 1:0)
            .onTapGesture{if visible && d<=stats.today {chosen=d}}
            .contextMenu{
                if visible && valid {HabitSkipActions(store:store,habit:h,day:d)}
            }
            .help(hint)
    }
    private func dayTile(_ d:Date,_ small:Bool,_ valid:Bool,_ count:Int,_ skipped:Bool)->some View {
        let fill:Color
        if skipped {fill=Color.orange.opacity(0.3)}
        else if count>0 {
            let progress=min(1.0,Double(count)/Double(h.target))
            fill=color.opacity(0.22+0.78*progress)
        } else {fill=Color.secondary.opacity(valid ? 0.12:0.04)}
        let shape=RoundedRectangle(cornerRadius:small ? 2:6)
        let ink:Color=valid ? Color.primary:Color.secondary
        let number=String(c.component(.day,from:d))
        return ZStack {
            shape.fill(fill)
            if !small {Text(number).font(.callout).foregroundStyle(ink)}
            if date==d {shape.stroke(color,lineWidth:2)}
        }.frame(height:small ? 13:29)
    }
    private var monthMap:some View {
        let first=c.dateInterval(of:.month,for:date)!.start
        let monday=Civil.week(first)
        return LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:7),spacing:4){
            ForEach(Habit.labels,id:\.self){label in Text(label).font(.caption).foregroundStyle(.secondary)}
            ForEach(0..<42,id:\.self){i in
                let d=Civil.plus(monday,i)
                cell(d,c.isDate(d,equalTo:first,toGranularity:.month),false)
            }
        }
    }
    private var yearMap:some View {
        let first=c.dateInterval(of:.year,for:date)!.start
        let monday=Civil.week(first)
        return HStack(spacing:2){
            ForEach(0..<54,id:\.self){week in
                VStack(spacing:2){
                    ForEach(0..<7,id:\.self){i in
                        let d=Civil.plus(monday,week*7+i)
                        cell(d,c.isDate(d,equalTo:first,toGranularity:.year),true)
                    }
                }
            }
        }
    }
    private var trend:some View {
        let recent=Array(stats.periods.suffix(8))
        let peak=max(h.target,recent.map{stats.total($0)}.max() ?? 0)
        return VStack(alignment:.leading){
            Text("近期趋势 · "+h.unit).font(.headline)
            HStack(alignment:.bottom){
                ForEach(recent,id:\.self){p in
                    let n=stats.total(p)
                    VStack(spacing:4){
                        Text("\(n)").font(.caption)
                        RoundedRectangle(cornerRadius:4).fill(color.opacity(stats.done(p) ? 0.9:0.35)).frame(height:max(3,54*CGFloat(n)/CGFloat(peak)))
                        Text(p.formatted(.dateTime.month(.twoDigits).day())).font(.caption2)
                    }.frame(maxWidth:.infinity)
                }
            }
        }
    }
    private var history:some View {
        let keys=Set((h.skips ?? [:]).keys).union(h.manual.keys).union(stats.auto.keys).union(stats.focusMinutes.keys).sorted(by:>)
        return VStack(alignment:.leading,spacing:9){
            Text("历史记录 · 最近 30 个记录日").font(.headline)
            if keys.isEmpty {Text("暂无记录").foregroundStyle(.secondary)}
            ForEach(Array(keys.prefix(30)),id:\.self){k in
                HStack{
                    Text(String(format:"%04d-%02d-%02d",k/10000,k/100%100,k%100))
                    Spacer()
                    if let record=h.skips?[k] {Text(record.label).foregroundStyle(.orange)}
                    else {Text("手动 \(h.manual[k] ?? 0) "+h.unit)}
                    Text(stats.detail(k)).foregroundStyle(.secondary)
                }.font(.callout.monospacedDigit())
            }
        }
    }
}
