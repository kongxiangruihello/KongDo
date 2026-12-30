import SwiftUI

struct Planner:View {
    @ObservedObject var store:Store
    @State private var focus=Date()
    @AppStorage("plannerMode") private var mode=1
    @State private var editing:Todo?
    @State private var proposed:Todo?
    @AppStorage("appearance") private var appearance=0
    @State private var lessonsOnly=false
    @State private var tray=false
    @AppStorage("planSnap") private var snap=15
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
        if t.termID != nil {return .indigo}
        if let g=store.data.groups.first(where:{$0.id==t.list}) {return tones[g.tone]}
        return .accentColor
    }
    private func drop(_ values:[String],_ date:Date,_ offset:Int?=nil)->Bool {
        guard let raw=values.first,let i=store.data.items.firstIndex(where:{$0.id.uuidString==raw}) else{return false}
        var archive=store.data
        let t=archive.items[i]
        guard !t.trashed,t.completed==nil else{return false}
        archive.items[i]=t.movedTo(date,offset:offset)
        archive.items[i].alignPlan(from:t)
        let moved=archive.items[i]
        let conflict=archive.items.contains{!$0.trashed && $0.completed==nil && moved.overlaps($0)}
        guard store.commit(archive) else{return false}
        store.feedback((conflict ? "已改期，有时间冲突":"已改期")+"  ·  ⌥⌘Z 撤销")
        return true
    }
    private var pending:[Todo]{store.data.items.filter{!$0.trashed && $0.completed==nil && $0.due==nil}}
    private var shelf:some View {
        ScrollView(.horizontal){
            HStack(spacing:8){
                Text("拖入日历安排时间").font(.caption).foregroundStyle(.secondary)
                ForEach(pending){t in chip(t).frame(width:152)}
            }.padding(.horizontal,14).padding(.vertical,8)
        }.frame(height:46)
    }
    var body:some View {
        let visible=days
        let entries=tasks.filter{mode==2 || !lessonsOnly || $0.termID != nil}
        return VStack(spacing:0){
            HStack(spacing:13){
                StudyHeading(focus.formatted(.dateTime.year().month(.wide)),"CALENDAR")
                Button("今天"){focus=Date()}
                Button{step(-1)}label:{Image(systemName:"chevron.left")}
                Button{step(1)}label:{Image(systemName:"chevron.right")}
                DatePicker("跳转",selection:$focus,displayedComponents:.date).labelsHidden()
                Spacer()
                Button("待排 \(pending.count)",systemImage:"tray"){tray.toggle();lessonsOnly=false}
                Picker("视图",selection:$mode){
                    Text("日").tag(0)
                    Text("周").tag(1)
                    Text("月").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width:180)
                Button("新建任务",systemImage:"plus"){create(day)}.buttonStyle(.borderedProminent)
            }.padding(16).background(Color(nsColor:.controlBackgroundColor).opacity(0.55))
            Divider()
            if mode != 2 {
                PlanSummary(days:visible,tasks:entries,terms:store.data.school.terms,lessonsOnly:$lessonsOnly,snap:$snap)
            }
            if tray && !lessonsOnly {shelf}
            if mode==2 {monthGrid(visible,entries)} else {timeline(visible,entries)}
            Divider()
            HStack {
                Label("双击空白处新建 · 拖动改期 · 拖动底边调整时长",systemImage:"cursorarrow")
                Spacer()
                Label("时间冲突",systemImage:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text("仅显示已排期待办")
            }.font(.caption).foregroundStyle(.secondary).padding(10)
        }.frame(minWidth:900,minHeight:610)
        .preferredColorScheme(appearance==0 ? nil:appearance==1 ? .light:.dark)
        .onChange(of:mode){if mode==2 {lessonsOnly=false}}
        .onChange(of:store.breakTarget,initial:true){
            guard let start=store.breakTarget else{return}
            store.breakTarget=nil;focus=start;mode=2;lessonsOnly=false
        }
        .onChange(of:store.teachingTarget,initial:true){
            guard let id=store.teachingTarget else{return}
            store.teachingTarget=nil
            if let date=tasks.first(where:{$0.id==id})?.blockStart {
                focus=date;mode=1;lessonsOnly=false
            }
        }
        .onChange(of:store.calendarTarget,initial:true){
            guard let id=store.calendarTarget else{return}
            store.calendarTarget=nil
            if let target=tasks.first(where:{$0.id==id}),let date=target.blockStart {
                focus=date
                mode=0
                lessonsOnly=false;editing=target
            }
        }
        .sheet(item:$proposed){item in PlanForm(item:item,store:store)}
        .sheet(item:$editing){item in TaskSheet(store:store,original:item)}
    }
    private func header(_ date:Date)->some View {
        let today=c.isDateInToday(date)
        let recess=store.data.school.vacation(date)
        return VStack(spacing:3){
            Text(date.formatted(.dateTime.weekday().day().month(.twoDigits))).font(.folio(15))
                .foregroundStyle(today ? Color.accentColor:Color.primary)
            Text((recess.map{$0.season.rawValue+" · "} ?? "")+Civil.label(date)).font(.caption).foregroundStyle(recess?.season.color ?? .secondary).lineLimit(1).minimumScaleFactor(0.7)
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
        let recess=store.data.school.vacation(date)
        return VStack(alignment:.leading,spacing:2){
            HStack {
                Text("\(c.component(.day,from:date))").font(.headline)
                    .foregroundStyle(c.isDateInToday(date) ? Color.white:Color.primary)
                    .frame(width:23,height:23).background(c.isDateInToday(date) ? Color.accentColor:.clear,in:Circle())
                if let recess {Text(recess.season.rawValue).font(.caption.bold()).foregroundStyle(recess.season.color)}
                Text(Civil.label(date)).lineLimit(1).minimumScaleFactor(0.65).font(.caption2).foregroundStyle(.secondary)
            }.onTapGesture{focus=date;mode=0}
            ForEach(Array(list.prefix(2))){t in chip(t)}
            if list.count>2 {Button("另有 \(list.count-2) 项"){focus=date;mode=0}.buttonStyle(.plain).font(.caption).foregroundStyle(Color.accentColor)}
            Spacer(minLength:0)
        }.padding(5).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .background(Color(nsColor:.controlBackgroundColor).overlay((recess?.season.color ?? .clear).opacity(0.10)).onTapGesture(count:2){create(date)})
        .overlay(RoundedRectangle(cornerRadius:5).stroke(c.isDateInToday(date) ? Color.accentColor:Color.clear,lineWidth:1.5).allowsHitTesting(false))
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
                        .background(Color.accentColor.opacity(0.035).onTapGesture(count:2){create(date)})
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
        let slots=DaySlot.layout(list,day:date)
        return GeometryReader{geo in
            ZStack(alignment:.topLeading){
                Rectangle().fill(c.isDateInToday(date) ? Color.accentColor.opacity(0.05):Color.primary.opacity(0.001))
                    .contentShape(Rectangle())
                    .onTapGesture(count:2,coordinateSpace:.local){p in create(date,Int(p.y/CGFloat(max(1,snap)))*max(1,snap))}
                ForEach(0..<Int(height/60),id:\.self){h in
                    Divider().offset(y:CGFloat(h*60)).allowsHitTesting(false)
                }
                ForEach(slots){slot in
                    block(slot,date,end,geo.size.width)
                }
                if c.isDateInToday(date){NowRule(date:date)}
            }.contentShape(Rectangle())
            .dropDestination(for:String.self){values,p in drop(values,date,Int(p.y/CGFloat(max(1,snap)))*max(1,snap))}
        }.frame(height:height).overlay(alignment:.leading){Divider()}
    }
    private func block(_ slot:DaySlot,_ date:Date,_ end:Date,_ width:CGFloat)->some View {
        let t=slot.task
        let start=t.blockStart ?? date
        let finish=t.due ?? end
        let top=CGFloat(max(start,date).timeIntervalSince(date)/60)
        let length=CGFloat(min(finish,end).timeIntervalSince(max(start,date))/60)
        let w=width/CGFloat(slot.count)
        let lane=slot.lane
        return TimeTile(item:t,date:date,snap:max(1,snap),tint:color(t),conflict:slot.conflict,canResize:finish<=end,length:length,width:w,open:{editing=t},resize:{n in
            if let i=index(t){store.data.items[i].schedule(start,minutes:n)}
        }).offset(x:w*CGFloat(lane),y:top)
    }
}

struct TimeTile:View {
    let item:Todo
    let date:Date
    let snap:Int
    let tint:Color
    let conflict:Bool
    let canResize:Bool
    let length:CGFloat
    let width:CGFloat
    let open:()->Void
    let resize:(Int)->Void
    @GestureState var delta:CGFloat=0
    var body:some View {
        let h=max(5,length+delta)
        let range=item.calendarRange(on:date)
        let prefix=(item.blockStart ?? date)<date ? "↳ " : ""
        let suffix=(item.due ?? date)>Civil.plus(date,1) ? " →" : ""
        return VStack(alignment:.leading,spacing:0){
            HStack(spacing:2){
                if conflict {Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)}
                if item.termID != nil {Image(systemName:"graduationcap.fill")}
                Text(prefix+item.title+suffix).fontWeight(.semibold).lineLimit(1)
            }
            if h>56,item.termID != nil,!item.notes.isEmpty {Text(item.notes).lineLimit(1)}
            if h>38 {Text(range).lineLimit(1).font(.caption2)}
        }.font(.caption).padding(.horizontal,4).frame(width:max(8,width-3),height:h,alignment:.topLeading)
        .clipped().background(tint.opacity(0.23),in:RoundedRectangle(cornerRadius:5))
        .overlay(alignment:.leading){Rectangle().fill(tint).frame(width:3)}
        .contentShape(Rectangle()).onTapGesture(perform:open).draggable(item.id.uuidString)
        .overlay(alignment:.bottom){
            if canResize && length>=14 {
                Capsule().fill(tint).frame(width:min(28,width/2),height:3).frame(height:8)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance:2,coordinateSpace:.global)
                        .updating($delta){v,d,_ in d=(v.translation.height/CGFloat(snap)).rounded()*CGFloat(snap)}
                        .onEnded{v in resize(max(1,item.minutes+Int((v.translation.height/CGFloat(snap)).rounded())*snap))})
            }
        }.help(item.title+" · "+item.notes+" · "+range+(conflict ? " · 时间冲突":""))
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
                Button("添加"){var next=store.data;next.items.insert(item,at:0);if store.commit(next){dismiss()}}.keyboardShortcut(.defaultAction)
                    .disabled(item.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width:400)
    }
}
