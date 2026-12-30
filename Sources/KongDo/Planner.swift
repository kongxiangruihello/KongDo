import SwiftUI

struct Planner:View {
    @ObservedObject var store:Store
    @State private var focus=Date()
    @AppStorage("plannerMode") private var mode=1
    @State private var editing:Todo?
    @State private var proposed:Todo?
    @AppStorage("appearance") private var appearance=0
    private var c:Calendar {Civil.cal}
    private var day:Date {c.startOfDay(for:focus)}
    private var month:Date {c.dateInterval(of:.month,for:day)!.start}
    private var first:Date {mode==0 ? day:Civil.week(mode==1 ? day:month)}
    private var days:[Date] {
        let start=first
        return (0..<(mode==0 ? 1:mode==1 ? 7:42)).map{Civil.plus(start,$0)}
    }
    private var tasks:[Todo]{store.data.items.filter{!$0.trashed && $0.completed==nil && $0.due != nil}.sorted{($0.blockStart ?? day)<($1.blockStart ?? day)}}
    private func step(_ n:Int){
        if mode==2 {focus=c.date(byAdding:.month,value:n,to:month) ?? day}
        else {focus=Civil.plus(day,mode==0 ? n:7*n)}
    }
    private func create(_ date:Date,_ offset:Int?=nil){
        var t=Todo(title:"",due:date)
        if let offset {t.schedule(date.addingTimeInterval(Double(offset)*60),minutes:60)}
        proposed=t
    }
    private func index(_ t:Todo)->Int? {store.data.items.firstIndex{$0.id==t.id}}
    private func color(_ t:Todo)->Color{
        if let g=store.data.groups.first(where:{$0.id==t.list}) {return tones[g.tone]}
        return .teal
    }
    private func drop(_ values:[String],_ date:Date,_ offset:Int?=nil)->Bool {
        guard let raw=values.first,let i=store.data.items.firstIndex(where:{$0.id.uuidString==raw}) else{return false}
        var t=store.data.items[i]
        if let offset {
            t.schedule(date.addingTimeInterval(Double(offset)*60),minutes:t.minutes)
        } else if t.timed,let old=t.blockStart {
            let delta=c.dateComponents([.day],from:c.startOfDay(for:old),to:date).day ?? 0
            t.schedule(Civil.plus(old,delta),minutes:t.minutes)
        } else {t.due=date;t.anchor=nil}
        store.data.items[i]=t
        return true
    }
    var body:some View {
        let visible=days
        let entries=tasks
        return VStack(spacing:0){
            HStack(spacing:13){
                Text(focus.formatted(.dateTime.year().month(.wide))).font(.title.bold())
                Button("今天"){focus=Date()}
                Button{step(-1)}label:{Image(systemName:"chevron.left")}
                Button{step(1)}label:{Image(systemName:"chevron.right")}
                DatePicker("跳转",selection:$focus,displayedComponents:.date).labelsHidden()
                Spacer()
                Picker("视图",selection:$mode){
                    Text("日").tag(0)
                    Text("周").tag(1)
                    Text("月").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width:180)
                Button("新建任务",systemImage:"plus"){create(day)}.buttonStyle(.borderedProminent)
            }.padding(16)
            Divider()
            if mode==2 {monthGrid(visible,entries)} else {timeline(visible,entries)}
            Divider()
            HStack {
                Label("双击空白处新建 · 拖动改期 · 拖动底边调整时长",systemImage:"cursorarrow")
                Spacer()
                Label("时间冲突",systemImage:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text("仅显示已排期待办")
            }.font(.caption).foregroundStyle(.secondary).padding(10)
        }.frame(minWidth:900,minHeight:610).tint(.teal)
        .preferredColorScheme(appearance==0 ? nil:appearance==1 ? .light:.dark)
        .sheet(item:$proposed){item in PlanForm(item:item,store:store)}
        .sheet(item:$editing){item in
            VStack {
                HStack {
                    Text("任务详情").font(.headline)
                    Spacer()
                    Button("完成编辑"){editing=nil}.keyboardShortcut(.cancelAction)
                }.padding()
                Inspector(item:Binding(get:{index(item).map{store.data.items[$0]} ?? item},set:{v in if let i=index(item){store.data.items[i]=v}}),store:store,erase:{editing=nil})
            }.frame(width:425,height:575)
            .onChange(of:store.data.items.first{$0.id==item.id}?.trashed){editing=nil}
        }
    }
    private func header(_ date:Date)->some View {
        let today=c.isDateInToday(date)
        return VStack(spacing:3){
            Text(date.formatted(.dateTime.weekday().day().month(.twoDigits))).font(.headline)
                .foregroundStyle(today ? Color.teal:Color.primary)
            Text(Civil.label(date)).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth:.infinity).padding(.vertical,6).contentShape(Rectangle())
            .onTapGesture{focus=date;mode=0}
    }
    private func chip(_ t:Todo)->some View {
        HStack(spacing:4){
            Circle().fill(color(t)).frame(width:6,height:6)
            Text(t.title).font(.caption).lineLimit(1)
            Spacer(minLength:0)
        }.padding(4).background(color(t).opacity(0.13),in:RoundedRectangle(cornerRadius:5))
            .onTapGesture{editing=t}.draggable(t.id.uuidString).help(t.title)
    }
    private func monthGrid(_ visible:[Date],_ entries:[Todo])->some View {
        VStack(spacing:1){
            HStack(spacing:1){
                ForEach(["一","二","三","四","五","六","日"],id:\.self){n in
                    Text("周"+n).font(.callout.bold()).frame(maxWidth:.infinity).padding(7)
                }
            }
            GeometryReader{geo in
                ScrollView {
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:1),count:7),spacing:1){
                        ForEach(visible,id:\.self){date in
                            monthCell(date,entries.filter{$0.occurs(date)}).frame(height:max(107,(geo.size.height-6)/6))
                        }
                    }.background(Color.secondary.opacity(0.14))
                }
            }
        }
    }
    private func monthCell(_ date:Date,_ list:[Todo])->some View {
        VStack(alignment:.leading,spacing:2){
            HStack {
                Text("\(c.component(.day,from:date))").font(.headline)
                    .foregroundStyle(c.isDateInToday(date) ? Color.white:Color.primary)
                    .frame(width:23,height:23).background(c.isDateInToday(date) ? Color.teal:.clear,in:Circle())
                Text(Civil.label(date)).lineLimit(1).minimumScaleFactor(0.65).font(.caption2).foregroundStyle(.secondary)
            }.onTapGesture{focus=date;mode=0}
            ForEach(Array(list.prefix(2))){t in chip(t)}
            if list.count>2 {Button("另有 \(list.count-2) 项"){focus=date;mode=0}.buttonStyle(.plain).font(.caption).foregroundStyle(.teal)}
            Spacer(minLength:0)
        }.padding(5).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .background(Color(nsColor:.controlBackgroundColor).onTapGesture(count:2){create(date)})
        .opacity(c.isDate(date,equalTo:month,toGranularity:.month) ? 1:0.62)
        .dropDestination(for:String.self){values,_ in drop(values,date)}
    }
    private func timeline(_ visible:[Date],_ entries:[Todo])->some View {
        VStack(spacing:0) {
            HStack(spacing:0){
                Text("全天").font(.caption).foregroundStyle(.secondary).frame(width:54)
                ForEach(visible,id:\.self){date in
                    VStack(spacing:0){
                        header(date)
                        ScrollView{
                            VStack(spacing:2){
                                ForEach(entries.filter{!$0.timed && $0.occurs(date)}){t in chip(t)}
                            }
                        }.frame(height:46)
                        .background(Color.teal.opacity(0.035).onTapGesture(count:2){create(date)})
                    }.padding(.horizontal,2).frame(maxWidth:.infinity)
                    .dropDestination(for:String.self){values,_ in drop(values,date)}
                }
            }
            Divider()
            ScrollViewReader {proxy in
                ScrollView([.vertical]){
                    HStack(alignment:.top,spacing:0){
                        VStack(spacing:0){
                            ForEach(0..<24,id:\.self){h in
                                Text(String(format:"%02d:00",h)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                    .frame(width:54,height:60,alignment:.top).id(h)
                            }
                        }
                        ForEach(visible,id:\.self){date in
                            column(date,entries.filter{$0.timed && $0.occurs(date)})
                        }
                    }
                }.onAppear{proxy.scrollTo(7,anchor:.top)}
            }
        }
    }
    private func column(_ date:Date,_ list:[Todo])->some View {
        let end=Civil.plus(date,1)
        let height=CGFloat(end.timeIntervalSince(date)/60)
        return GeometryReader{geo in
            ZStack(alignment:.topLeading){
                Rectangle().fill(c.isDateInToday(date) ? Color.teal.opacity(0.05):Color.primary.opacity(0.001))
                    .contentShape(Rectangle())
                    .onTapGesture(count:2,coordinateSpace:.local){p in create(date,Int(p.y/15)*15)}
                    .dropDestination(for:String.self){values,p in drop(values,date,Int(p.y/15)*15)}
                ForEach(0..<Int(height/60),id:\.self){h in
                    Divider().offset(y:CGFloat(h*60)).allowsHitTesting(false)
                }
                ForEach(list){t in
                    block(t,date,end,list,geo.size.width)
                }
            }
        }.frame(height:height).overlay(alignment:.leading){Divider()}
    }
    private func cluster(_ task:Todo,_ list:[Todo])->[Todo] {
        var group=[Todo]()
        var latest=Date.distantPast
        for next in list {
            if let start=next.blockStart,start>=latest {
                if group.contains(where:{$0.id==task.id}) {return group}
                group.removeAll()
            }
            group.append(next)
            latest=max(latest,next.due ?? latest)
        }
        return group
    }
    private func block(_ t:Todo,_ date:Date,_ end:Date,_ list:[Todo],_ width:CGFloat)->some View {
        let start=t.blockStart ?? date
        let finish=t.due ?? end
        let top=CGFloat(max(start,date).timeIntervalSince(date)/60)
        let length=CGFloat(min(finish,end).timeIntervalSince(max(start,date))/60)
        let collisions=list.filter{t.overlaps($0)}
        let lanes=cluster(t,list)
        let lane=lanes.firstIndex(where:{$0.id==t.id}) ?? 0
        let w=width/CGFloat(max(1,lanes.count))
        return TimeTile(item:t,tint:color(t),conflict:!collisions.isEmpty,canResize:finish<=end,length:length,width:w,open:{editing=t},resize:{n in
            if let i=index(t){store.data.items[i].schedule(start,minutes:n)}
        }).offset(x:w*CGFloat(lane),y:top)
    }
}

struct TimeTile:View {
    let item:Todo
    let tint:Color
    let conflict:Bool
    let canResize:Bool
    let length:CGFloat
    let width:CGFloat
    let open:()->Void
    let resize:(Int)->Void
    @GestureState var delta:CGFloat=0
    var body:some View {
        let h=max(15,length+delta)
        let range=(item.blockStart?.formatted(date:.omitted,time:.shortened) ?? "")+" – "+(item.due?.formatted(date:.omitted,time:.shortened) ?? "")
        return VStack(alignment:.leading,spacing:0){
            HStack(spacing:2){
                if conflict {Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)}
                Text(item.title).fontWeight(.semibold).lineLimit(1)
            }
            if h>38 {Text(range).lineLimit(1).font(.caption2)}
        }.font(.caption).padding(.horizontal,4).frame(width:max(8,width-3),height:h,alignment:.topLeading)
        .background(tint.opacity(0.23),in:RoundedRectangle(cornerRadius:5))
        .overlay(alignment:.leading){Rectangle().fill(tint).frame(width:3)}
        .contentShape(Rectangle()).onTapGesture(perform:open).draggable(item.id.uuidString)
        .overlay(alignment:.bottom){
            if canResize {
                Capsule().fill(tint).frame(width:min(28,width/2),height:3).frame(height:8)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance:2,coordinateSpace:.global)
                        .updating($delta){v,d,_ in d=(v.translation.height/15).rounded()*15}
                        .onEnded{v in resize(max(15,item.minutes+Int((v.translation.height/15).rounded())*15))})
            }
        }.help(item.title+" · "+range+(conflict ? " · 时间冲突":""))
    }
}

struct PlanForm:View {
    @State var item:Todo
    @ObservedObject var store:Store
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:15){
            Text("新建日程").font(.title2.bold())
            TextField("任务名称",text:$item.title)
            Toggle("指定时间",isOn:$item.timed)
            if let date=Binding($item.due){
                if item.timed {
                    DatePicker("开始",selection:Binding(get:{item.blockStart ?? date.wrappedValue},set:{v in item.schedule(v,minutes:item.minutes)}))
                    DatePicker("截止",selection:Binding(get:{date.wrappedValue},set:{v in
                        if let s=item.blockStart,v>s {item.schedule(s,minutes:Int((v.timeIntervalSince(s)/60).rounded()))}
                    }))
                    if store.data.items.contains(where:{!$0.trashed && $0.completed==nil && item.overlaps($0)}){
                        Label("与已有任务时间重叠",systemImage:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                } else {DatePicker("日期",selection:date,displayedComponents:.date)}
            }
            Picker("清单",selection:$item.list){
                Text("收集箱").tag(nil as UUID?)
                ForEach(store.data.groups.filter{!$0.isFolder}){g in Text(g.name).tag(Optional(g.id))}
            }
            HStack{
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("添加"){store.data.items.insert(item,at:0);dismiss()}.keyboardShortcut(.defaultAction)
                    .disabled(item.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width:400)
    }
}
