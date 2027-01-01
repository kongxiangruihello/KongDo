import SwiftUI

struct Planner:View {
    @Environment(\.narrowDesk) private var narrow
    @ObservedObject var store:Store
    @State private var focus=Date()
    @AppStorage("plannerMode") private var mode=1
    @State private var editing:Todo?
    @State private var quickEdit:Todo?
    @State private var proposed:Todo?
    @AppStorage("appearance") private var appearance=0
    @State private var lessonsOnly=false
    @AppStorage("calendarTray") private var tray=true
    @AppStorage("calendarNavigator") private var navigator=true
    @State private var selectedList:UUID?
    @State private var manager:TrayEntry?
    @State private var autoPlan=false
    @AppStorage("planSnap") private var snap=15
    private var c:Calendar {Civil.cal}
    private var day:Date {c.startOfDay(for:focus)}
    private var month:Date {c.dateInterval(of:.month,for:day)!.start}
    private var first:Date {mode==0 ? day:Civil.week(mode==1 ? day:month)}
    private var days:[Date] {
        let start=first
        return (0..<(mode==0 ? 1:mode==1 ? 7:42)).map{Civil.plus(start,$0)}
    }
    private var tasks:[Todo]{store.data.calendarRows}
    private func step(_ n:Int){
        if mode==2 {focus=c.date(byAdding:.month,value:n,to:month) ?? day}
        else {focus=Civil.plus(day,mode==0 ? n:7*n)}
    }
    private func create(_ date:Date,_ offset:Int?=nil,_ length:Int=60){
        var t=Todo(title:"",list:selectedList,due:date)
        if let offset {t.schedule(date.addingTimeInterval(Double(offset)*60),minutes:length)}
        proposed=t
    }
    private func index(_ t:Todo)->Int? {store.data.items.firstIndex{$0.id==t.id}}
    private func color(_ t:Todo)->Color{
        if t.termID != nil {return WorkArea.teaching.tone}
        if let name=t.workArea,let area=WorkArea(rawValue:name){return area.tone}
        if t.pages != nil {return WorkArea.reading.tone}
        for tag in t.tags {if let area=WorkArea(rawValue:tag){return area.tone}}
        if let p=t.phase,store.data.objectives.contains(where:{$0.research==true && $0.phases.contains{$0.id==p}}){return WorkArea.research.tone}
        if let g=store.data.groups.first(where:{$0.id==t.list}),let area=WorkArea(rawValue:g.name){return area.tone}
        return .secondary
    }
    private func quick(_ t:Todo){
        if t.termID != nil || store.data.blockIndex(t.id) != nil {open(t)}
        else {quickEdit=t}
    }
    private func open(_ t:Todo){
        if let (i,_)=store.data.blockIndex(t.id){manager=TrayEntry(id:store.data.items[i].id)}
        else {editing=t}
    }
    private func drop(_ values:[String],_ date:Date,_ offset:Int?=nil)->Bool {
        guard let raw=values.first,let id=UUID(uuidString:String(raw.hasPrefix("add:") ? raw.dropFirst(4):raw[...])) else{return false}
        var archive=store.data
        let add=raw.hasPrefix("add:")
        let duplicate=NSEvent.modifierFlags.contains(.option)
        if let (i,j)=archive.blockIndex(id){
            let b=archive.items[i].work[j]
            let d=Civil.cal.dateComponents([.day],from:c.startOfDay(for:b.start),to:date).day ?? 0
            let target=offset.map{date.addingTimeInterval(Double($0)*60)} ?? Civil.plus(b.start,d)
            guard archive.moveBlock(id,to:target,copy:duplicate) else{store.feedback("请先解锁或重开时间块");return false}
            let changed=duplicate ? archive.items[i].work.last!:archive.items[i].work[j]
            return saveBlock(archive,changed.display(archive.items[i]))
        }
        guard let i=archive.items.firstIndex(where:{$0.id==id}) else{return false}
        let t=archive.items[i]
        guard !t.trashed,t.completed==nil else{return false}
        if (add || duplicate) && t.termID==nil {
            let start=date.addingTimeInterval(Double(offset ?? 540)*60)
            let b=WorkBlock(start:start,minutes:t.timed ? min(1440,t.minutes):min(60,max(1,t.openMinutes==0 ? t.estimateMinutes:t.openMinutes)))
            archive.items[i].blocks=t.work+[b]
            return saveBlock(archive,b.display(t))
        }
        archive.items[i]=t.movedTo(date,offset:offset)
        archive.items[i].alignPlan(from:t)
        let moved=archive.items[i]
        let conflict=archive.calendarRows.contains{!$0.trashed && $0.completed==nil && moved.overlaps($0)}
        guard store.commit(archive) else{return false}
        store.feedback((conflict ? "已改期，有时间冲突":"已改期")+"  ·  ⌥⌘Z 撤销")
        return true
    }
    private func saveBlock(_ next:Archive,_ row:Todo)->Bool {
        let clash=next.calendarRows.contains{row.overlaps($0)}
        guard store.commit(next) else{return false}
        store.feedback(clash ? "时间块与已有安排重叠":"已更新时间块 · ⌥⌘Z 撤销")
        return true
    }
    var body:some View {
        let visible=days
        let entries=VisibleSchedule(store.data,days:visible,lessonsOnly:lessonsOnly,list:selectedList)
        return VStack(spacing:0){
            HStack(spacing:10){
                Button{navigator.toggle()}label:{Image(systemName:"sidebar.left")}.help("显示或隐藏导航")
                StudyHeading(focus.formatted(.dateTime.year().month(.wide)),"CALENDAR")
                Button("今天"){focus=Date()}
                Button{step(-1)}label:{Image(systemName:"chevron.left")}
                Button{step(1)}label:{Image(systemName:"chevron.right")}
                DatePicker("跳转",selection:$focus,displayedComponents:.date).labelsHidden()
                Spacer()
                Button("智能排程",systemImage:"wand.and.stars"){autoPlan=true}.labelStyle(DeskActionLabel(short:narrow)).help("智能排程")
                Button{tray.toggle()}label:{Image(systemName:"sidebar.right")}.help("显示或隐藏排程助手")
                Picker("视图",selection:$mode){
                    Text("日").tag(0)
                    Text("周").tag(1)
                    Text("月").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width:narrow ? 134:180)
                Button("新建任务",systemImage:"plus"){create(day)}.labelStyle(DeskActionLabel(short:narrow)).buttonStyle(.borderedProminent).help("新建任务")
            }.studyHeader()
            Divider()
            if mode != 2 {
                PlanSummary(days:visible,tasks:entries.rows,terms:store.data.school.terms,lessonsOnly:$lessonsOnly,snap:$snap)
            }
            HSplitView {
                if navigator {CalendarNavigator(store:store,focus:$focus,list:$selectedList,onlyLessons:$lessonsOnly).frame(minWidth:200,idealWidth:222,maxWidth:290)}
                Group {
                    if mode==2 {monthGrid(visible,entries)} else {timeline(visible,entries)}
                }.frame(minWidth:545,maxWidth:.infinity,maxHeight:.infinity)
                if tray {
                    CalendarInbox(store:store,date:day,list:selectedList,open:open,manage:{manager=TrayEntry(id:$0)},plan:{autoPlan=true})
                        .frame(minWidth:196,idealWidth:220,maxWidth:320)
                }
            }
            Divider()
            HStack {
                Label(narrow ? "框选新建 · 拖动改期 · ⌥ 拖动复制":"框选新建 · 拖动改期 · 拖底边调时长 · ⌥ 拖动复制时间块",systemImage:"cursorarrow")
                Spacer()
                Label("时间冲突",systemImage:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text("仅显示未完成任务")
            }.font(.caption).foregroundStyle(.secondary).padding(10)
        }.frame(minWidth:900,minHeight:610)
        .preferredColorScheme(appearance==0 ? nil:appearance==1 ? .light:.dark)
        .onChange(of:mode){if mode==2 {lessonsOnly=false}}
        .onChange(of:store.breakTarget,initial:true){
            guard let start=store.breakTarget else{return}
            store.breakTarget=nil;selectedList=nil;focus=start;mode=2;lessonsOnly=false
        }
        .onChange(of:store.teachingTarget,initial:true){
            guard let id=store.teachingTarget else{return}
            store.teachingTarget=nil;selectedList=nil
            if let date=tasks.first(where:{$0.id==id})?.blockStart {
                focus=date;mode=1;lessonsOnly=false
            }
        }
        .onChange(of:store.calendarTarget,initial:true){
            guard let id=store.calendarTarget else{return}
            store.calendarTarget=nil;selectedList=nil
            if let target=tasks.first(where:{$0.id==id}),let date=target.blockStart {
                focus=date
                mode=0
                lessonsOnly=false;open(target)
            }
        }
        .onChange(of:store.data.groups){if !store.data.groups.contains(where:{$0.id==selectedList}){selectedList=nil}}
        .sheet(isPresented:$autoPlan){AutoPlan(store:store,first:day){date in focus=date;mode=1;lessonsOnly=false;selectedList=nil}}
        .sheet(item:$manager){m in BlockManager(store:store,id:m.id)}
        .sheet(item:$quickEdit){item in PlanForm(item:item,store:store,original:item)}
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
            .gesture(TapGesture(count:2).onEnded{_ in quick(t)}.exclusively(before:TapGesture().onEnded{_ in open(t)})).draggable(t.id.uuidString).help(t.title+" · 双击编辑")
    }
    private func monthGrid(_ visible:[Date],_ entries:VisibleSchedule)->some View {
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
                            monthCell(date,entries.byDay[date] ?? []).frame(height:max(107,(geo.size.height-6)/6))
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
    private func timeline(_ visible:[Date],_ entries:VisibleSchedule)->some View {
        VStack(spacing:0) {
            HStack(spacing:0){
                Text("全天").font(.caption).foregroundStyle(.secondary).frame(width:54)
                ForEach(visible,id:\.self){date in
                    VStack(spacing:0){
                        header(date)
                        ScrollView{
                            VStack(spacing:2){
                                ForEach((entries.byDay[date] ?? []).filter{!$0.timed}){t in chip(t)}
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
                            column(date,(entries.byDay[date] ?? []).filter{$0.timed})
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
                RangeCanvas(date:date,snap:snap,height:height){offset,n in create(date,offset,n)}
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
        return TimeTile(item:t,date:date,snap:max(1,snap),tint:color(t),conflict:slot.conflict,canResize:finish<=end,length:length,width:w,open:{open(t)},quick:{quick(t)},resize:{n in
            if let (i,j)=store.data.blockIndex(t.id){
                var data=store.data
                if data.moveBlock(t.id,to:start,minutes:n){_=saveBlock(data,data.items[i].work[j].display(data.items[i]))}
                else {store.feedback("请先解锁或重开时间块")}
                return
            }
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
    let quick:()->Void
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
        .contentShape(Rectangle()).gesture(TapGesture(count:2).onEnded{_ in quick()}.exclusively(before:TapGesture().onEnded{_ in open()})).draggable(item.id.uuidString)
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
    var original:Todo?=nil
    @State private var error=""
    private func save(){
        var next=store.data
        if let old=original {
            guard let i=next.items.firstIndex(where:{$0.id==old.id}),next.items[i]==old else{
                error="日程已变化，请关闭后重新打开。";return
            }
            next.items[i]=item
        } else {next.items.insert(item,at:0)}
        if store.commit(next){dismiss()} else {error="保存失败，请重试。"}
    }
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:15){
            Text(original==nil ? "新建日程":"快速编辑日程").font(.title2.bold())
            TextField("任务名称",text:$item.title)
            ScheduleButton(item:$item)
            if item.timed && store.data.items.contains(where:{$0.id != item.id && !$0.trashed && $0.completed==nil && item.overlaps($0)}){
                Label("与已有任务时间重叠",systemImage:"exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            Picker("清单",selection:$item.list){
                Text("收集箱").tag(nil as UUID?)
                ForEach(store.data.groups.filter{!$0.isFolder}){g in Text(g.name).tag(Optional(g.id))}
            }
            if !error.isEmpty {Text(error).foregroundStyle(.orange)}
            HStack{
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button(original==nil ? "添加":"保存"){save()}.keyboardShortcut(.defaultAction)
                    .disabled(item.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width:400)
    }
}
