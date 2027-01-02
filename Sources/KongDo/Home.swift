import SwiftUI

let navigation = [
    ("inbox","收集箱","tray",Color.blue),
    ("today","今天","sun.max",Color.orange),
    ("tomorrow","明天","sunrise",Color.pink),
    ("week","最近七天","calendar",Color.teal),
    ("late","已逾期","clock.badge.exclamationmark",Color.red),
    ("all","全部待办","square.stack",Color.indigo),
    ("done","已完成","checkmark.circle",Color.green),
    ("skipped","已跳过","forward.end.circle",Color.orange),
    ("trash","回收站","trash",Color.gray)
]
struct Home:View {
    @ObservedObject var store:Store
    @State private var counts=[String:Int]()
    @State private var tagNames=[String]()
    @State var checked=Set<UUID>()
    @State var batch=false
    @State var replanning:ReplanRequest?
    @AppStorage("daySections") private var daySections=true
    @State var ruleEdit:Smart?
    var smart:Smart? {store.data.smart?.first{$0.id.uuidString==filter}}
    @Binding var filter:String
    @Binding var search:String
    @Binding var draft:String
    @State var editing:Grouping?
    @Binding var selection:UUID?
    @State var now = Date()
    @State var pending:UUID?
    @State private var rename:TitleTarget?
    @State private var dropRow:UUID?
    @State private var draftSchedule:Todo?
    @State private var pickingDate=false
    @FocusState var adding:Bool
    @FocusState var searching:Bool
    @AppStorage("appearance") var appearance = 0
    var active:Grouping? {store.data.groups.first{$0.id.uuidString == filter}}
    var title:String {search.isEmpty ? (navigation.first{$0.0 == filter}?.1 ?? active?.name ?? smart?.name ?? filter) : "搜索结果"}
    @AppStorage("dense") private var dense=false
    @AppStorage("prioritySort") private var sort=false
    var todayView:Bool {filter=="today" && search.isEmpty}
    var filtered:[Todo] {
        let request=ListRequest(filter:filter,search:search,priority:sort,date:now,zone:.current)
        return store.projection.rows(request){computeRows()}
    }
    private func computeRows()->[Todo] {
        let selected=smart
        let dates=FilterDays(now)
        let query=search.split(whereSeparator:{$0.isWhitespace}).map(String.init)
        let rows=store.data.items.filter{task in
            if !query.isEmpty {
                guard task.trashed==(filter=="trash") else{return false}
                return task.containsAll(query)
            }
            if let selected,search.isEmpty {return selected.accepts(task,now:now)}
            return dates.includes(task,filter)
        }
        let ordered=sort ? rows.sorted{$0.priority<$1.priority}:rows
        return todayView ? ordered.pinsFirst(now):ordered
    }
    var body:some View {
        HSplitView {
            sidebar.frame(minWidth:195,idealWidth:215,maxWidth:340).background(.regularMaterial)
            center.frame(minWidth:310,idealWidth:460,maxWidth:.infinity)
            Group {
                if let id = selection,let item = store.data.items.first(where:{$0.id == id}) {
                    Inspector(item:binding(item),store:store,erase:{pending = id}).id(id)
                } else {
                    ContentUnavailableView("选择一项任务",systemImage:"checklist",description:Text("在这里安排时间、拆分步骤或记录想法。"))
                }
            }.frame(minWidth:290,idealWidth:340,maxWidth:540,maxHeight:.infinity)
        }
        .frame(minWidth:860,minHeight:540)
        .preferredColorScheme(appearance == 0 ? nil : appearance == 1 ? .light : .dark)
        .onChange(of:store.taskAction,initial:true){
            guard let action=store.taskAction else{return}
            store.taskAction=nil
            batch=false
            if action=="new" {
                if smart != nil || ["done","skipped","trash","late"].contains(filter){filter="inbox"}
                search=""
                DispatchQueue.main.async{adding=true}
            } else {DispatchQueue.main.async{searching=true}}
        }
        .onChange(of:store.data.items,initial:true){
            counts=store.data.badges(now)
            tagNames=Set(store.data.items.lazy.filter{!$0.trashed}.flatMap(\.tags)).sorted()
            if !checked.isEmpty {checked.formIntersection(filtered.map(\.id))}
        }
        .onChange(of:store.data.smart){counts=store.data.badges(now)}
        .onChange(of:Civil.cal.startOfDay(for:now)){counts=store.data.badges(now)}
        .onReceive(Timer.publish(every:30,on:.main,in:.common).autoconnect()){now=$0}
        .onChange(of:filter){draftSchedule=nil;selection=nil;search="";batch=false;checked=[]}
        .onChange(of:search){selection=nil;checked=[]}
        .onChange(of:batch){checked=[];selection=nil}
        .sheet(item:$replanning){request in ReplanSheet(store:store,request:request){checked=[];batch=false}}
        .sheet(item:$ruleEdit){rule in SmartEditor(rule:rule,store:store,filter:$filter)}
        .sheet(item:$editing){group in
            GroupEditor(group:group,store:store,filter:$filter)
        }
        .alert("永久删除这项任务？",isPresented:Binding(get:{pending != nil},set:{if !$0 {pending=nil}})){
            Button("取消",role:.cancel){}
            Button("永久删除",role:.destructive){if let id=pending{store.data.items.removeAll{$0.id==id};selection=nil}}
        }
        .disabled(store.database == nil)
    }
    func binding(_ task:Todo)->Binding<Todo> {
        Binding(get:{store.data.items.first{$0.id==task.id} ?? task},set:{value in
            if let i=store.data.items.firstIndex(where:{$0.id==task.id}) {store.data.items[i]=value}
        })
    }
    func link(_ key:String,_ name:String,_ symbol:String,_ color:Color)->some View {
        let count=counts[key] ?? 0
        return HStack(spacing:10){
            Image(systemName:symbol).foregroundStyle(color).frame(width:19)
            Text(name).lineLimit(1)
            Spacer()
            if count>0 {Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)}
        }.padding(.vertical,4).contentShape(Rectangle()).tag(key)
        .deskDrop(Color.accentColor){values,_ in
            guard values.count==1,let raw=values.first,let i=store.data.items.firstIndex(where:{$0.id.uuidString==raw}) else{return false}
            if store.data.smart?.contains(where:{$0.id.uuidString==key}) == true {return false}
            if key=="inbox" || store.data.groups.contains(where:{!$0.isFolder && $0.id.uuidString==key}) {store.data.items[i].list=UUID(uuidString:key)}
            else if key=="trash"{store.data.items[i].trashed=true}
            else if key=="done"{let id=store.data.items[i].id;store.data.setCompleted([id],true)}
            else if ["today","tomorrow"].contains(key){
                store.data.items[i].moveDay(key=="today" ? 0:1)
            } else {return false}
            return true
        }
    }
    func lists(_ folder:UUID?)->some View {
        ForEach(store.data.groups.filter{!$0.isFolder && $0.folder==folder}){g in
            link(g.id.uuidString,g.name,"circle.fill",tones[g.tone])
                .contextMenu{Button("编辑清单"){editing=g}}
        }
    }
    var sidebar:some View {
        VStack(spacing:6) {
            HStack {
                StudyHeading("任务清单","TASKS")
                Spacer()
                Menu {
                    Button("新建清单"){editing=Grouping(name:"")}
                    Button("新建智能清单"){ruleEdit=Smart()}
                    Button("新建文件夹"){editing=Grouping(name:"",isFolder:true)}
                } label:{Image(systemName:"plus.circle")}.menuStyle(.borderlessButton).fixedSize()
            }.studyHeader()
            TextField("搜索任务、标签和备注",text:$search).textFieldStyle(.roundedBorder).focused($searching)
                .overlay(alignment:.trailing){if !search.isEmpty {Button{search=""}label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).padding(.trailing,5)}}
                .padding(.horizontal,12)
            List(selection:Binding<String?>(get:{filter},set:{if let value=$0 {filter=value;search=""}})){
                ForEach(navigation,id:\.0){row in link(row.0,row.1,row.2,row.3)}
                if let rules=store.data.smart,!rules.isEmpty {
                    Section("智能清单"){
                        ForEach(rules){r in
                            link(r.id.uuidString,r.name,"line.3.horizontal.decrease.circle",.purple)
                                .contextMenu{Button("编辑智能清单"){ruleEdit=r}}
                        }
                    }
                }
                Section("我的清单"){
                    lists(nil)
                    ForEach(store.data.groups.filter(\.isFolder)){g in
                        DisclosureGroup {
                            lists(g.id)
                        } label:{
                            Label(g.name,systemImage:"folder").contextMenu{
                                Button("新建清单"){editing=Grouping(name:"",folder:g.id)}
                                Button("编辑文件夹"){editing=g}
                            }
                        }
                    }
                }
                Section("标签"){
                    ForEach(tagNames,id:\.self){tag in
                        link("#"+tag,tag,"number",.secondary)
                    }
                }
            }.listStyle(.sidebar)
        }
    }
    private var draftTask:Todo {
        var value=Todo.capture(draft,groups:store.data.groups,defaultList:active?.id)
        if value.due==nil && ["today","week","tomorrow"].contains(filter){
            value.due=Civil.plus(Date(),filter=="tomorrow" ? 1:0)
        }
        return value
    }
    private var scheduledDraft:Todo {
        var value=draftTask
        if let draftSchedule {value.applySchedule(draftSchedule)}
        return value
    }
    func add(){
        let name=draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty else{return}
        var item=scheduledDraft
        guard !item.title.isEmpty else{store.message="请填写任务名称。";return}
        if filter.hasPrefix("#"){item.labels=([String(filter.dropFirst())]+item.tags.filter{$0 != String(filter.dropFirst())}).joined(separator:" ")}
        store.data.items.insert(item,at:0)
        guard Storage.ready else{return}
        selection=item.id
        draftSchedule=nil
        draft=""
        adding=true
    }
    var center:some View {
        let visible=filtered
        return VStack(alignment:.leading,spacing:0){
            VStack(alignment:.leading,spacing:12){
                Text(now.formatted(.dateTime.year().month().day().weekday()))
                    .font(.callout).foregroundStyle(.secondary)
                HStack(alignment:.firstTextBaseline){
                    Text(title).font(.folio(27)).lineLimit(1).help(title)
                    Text("\(visible.count)").font(.title3).foregroundStyle(.secondary)
                    Spacer()
                    if todayView {
                        Button{daySections.toggle()}label:{Image(systemName:daySections ? "rectangle.3.group":"list.bullet")}
                            .help(daySections ? "切换为普通列表":"按时段分组")
                    }
                    if filter=="late" && search.isEmpty && !batch && !visible.isEmpty {
                        Button("整理逾期"){replanning=ReplanRequest(ids:Set(visible.map(\.id)),overdue:true)}.buttonStyle(.borderless)
                    }
                    Button{AlarmPanel.shared.show(store)}label:{Image(systemName:"bell")}.help("提醒中心 · 查看待确认提醒")
                    Button{sort.toggle()}label:{Image(systemName:sort ? "flag.fill":"arrow.up.arrow.down")}.help(sort ? "按优先级排序，点击恢复拖动排序":"点击按优先级排序")
                    Button(batch ? "结束":"多选"){batch.toggle()}.keyboardShortcut("m",modifiers:[.command,.shift]).buttonStyle(.borderless)
                }
                if todayView && !batch {TodayDesk(store:store,now:now,request:$replanning)}
                if batch {batchBar}
                else if smart==nil && search.isEmpty && !["done","skipped","trash","late"].contains(filter){
                    HStack{
                        Button(action:add){Image(systemName:"plus").foregroundStyle(.teal)}.buttonStyle(.plain)
                        TextField("输入任务  ·  @清单  #标签  !1",text:$draft).focused($adding).onSubmit(add).textFieldStyle(.plain)
                        Button{pickingDate=true}label:{
                            Image(systemName:draftSchedule?.due==nil ? "calendar":"calendar.badge.checkmark")
                        }.buttonStyle(.plain).help("日期与时间")
                        .popover(isPresented:$pickingDate){
                            SchedulePicker(task:draftSchedule ?? draftTask){result in
                                draftSchedule=result;pickingDate=false
                                DispatchQueue.main.async{adding=true}
                            }
                        }
                    }.padding(12).background(Color.accentColor.opacity(0.08),in:RoundedRectangle(cornerRadius:7))
                    if !draft.isEmpty || draftSchedule != nil {
                        let info=scheduledDraft.preview(store.data.groups)
                        if !info.isEmpty {Label(info,systemImage:"calendar").font(.caption).foregroundStyle(.teal)}
                    }
                }
            }.padding(20)
            if visible.isEmpty {
                ContentUnavailableView(search.isEmpty ? "暂无任务":"没有找到匹配项",systemImage:search.isEmpty ? "checkmark.circle":"magnifyingglass")
            } else {
                ScrollViewReader{proxy in
                List(selection:batch ? Binding<UUID?>.constant(nil):$selection){
                    if todayView && daySections {
                        let groups=DaySection.groups(visible,now,priority:sort)
                        ForEach(DaySection.allCases){section in
                            if let list=groups[section],!list.isEmpty {
                                Section(section.rawValue+" · "+String(list.count)){
                                    ForEach(list){item in movableRow(item)}
                                }
                            }
                        }
                    } else {ForEach(visible){item in movableRow(item)}}
                }.listStyle(.inset)
                .onAppear{if let id=selection {DispatchQueue.main.async{proxy.scrollTo(id,anchor:.center)}}}
                }
            }
        }
    }
    private func movableRow(_ item:Todo)->some View {
        row(item).id(item.id).tag(item.id).draggable(item.id.uuidString)
        .overlay(alignment:.bottom){if dropRow==item.id {Rectangle().fill(Color.accentColor).frame(height:2)}}
        .dropDestination(for:String.self){values,_ in
            guard let raw=values.first,let from=store.data.items.firstIndex(where:{$0.id.uuidString==raw}),let to=store.data.items.firstIndex(where:{$0.id==item.id}) else{return false}
            guard from != to else{return false}
            if todayView,store.data.items[from].isPinned(now) != item.isPinned(now) {store.feedback("置顶任务和普通任务请分别排序");return false}
            sort=false
            if todayView && daySections {daySections=false;store.feedback("已切换为手动排序")}
            store.data.items.move(fromOffsets:IndexSet(integer:from),toOffset:from<to ? to+1:to)
            return true
        } isTargeted:{active in if active {dropRow=item.id}else if dropRow==item.id {dropRow=nil}}
    }
    func row(_ item:Todo)->some View {
        HStack(alignment:.top,spacing:12) {
            if batch {
                Toggle("",isOn:Binding(get:{checked.contains(item.id)},set:{v in if v {checked.insert(item.id)} else {checked.remove(item.id)}})).labelsHidden().toggleStyle(.checkbox)
            } else {
            Button{store.data.setCompleted([item.id],item.completed == nil)} label:{
                Image(systemName:item.skipped != nil ? "forward.end.circle":item.completed == nil ? "circle":"checkmark.circle.fill")
                    .font(.title3).foregroundStyle([Color.red,.orange,.blue,.secondary][item.priority-1])
            }.buttonStyle(.plain).disabled(item.trashed).help("切换完成状态")
            }
            VStack(alignment:.leading,spacing:5){
                InlineTitle(store:store,target:.task(item.id),value:item.title,enabled:!item.trashed && !batch,editing:$rename){
                    Text(item.title).strikethrough(item.completed != nil).font(.body.weight(.medium)).lineLimit(2)
                }
                if let skip=item.skipped {
                    Text(skip.label).font(.callout).foregroundStyle(.orange).lineLimit(2)
                }
                HStack(spacing:9){
                    if let due=item.due {
                        Text(due.formatted(date:.abbreviated,time:item.timed ? .shortened:.omitted))
                            .foregroundStyle(due < (item.timed ? now:Calendar.current.startOfDay(for:now)) && item.isPending ? Color.red:.secondary)
                    }
                    if item.lead != nil {Image(systemName:"bell.fill").foregroundStyle(.teal)}
                    if item.repeatingSchedule {Image(systemName:"repeat")}
                    if !item.steps.isEmpty{Label("\(item.steps.filter(\.done).count)/\(item.steps.count)",systemImage:"checklist")}
                    if let tag=item.tags.first{Text("#"+tag).foregroundStyle(.teal)}
                    Spacer()
                    Text(store.data.groups.first{$0.id==item.list}?.name ?? "收集箱")
                }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if !batch && item.isPending && !item.trashed && item.termID==nil {
                Menu{dateOptions(item)}label:{Image(systemName:"calendar.badge.clock")}
                    .menuStyle(.borderlessButton).fixedSize().help("快速改期")
            }
            if todayView && !batch {
                let pinned=item.isPinned(now)
                Button{binding(item).wrappedValue.todayPin=pinned ? nil:Habit.key(now)}label:{
                    Image(systemName:pinned ? "pin.fill":"pin").foregroundStyle(pinned ? Color.orange:Color.secondary).frame(width:22,height:22).contentShape(Rectangle())
                }.buttonStyle(.plain).help(pinned ? "取消置顶":"置顶").accessibilityLabel(pinned ? "取消置顶":"置顶")
            }
        }.padding(.vertical,dense ? 2:8).contentShape(Rectangle())
        .contextMenu{
            if !item.trashed && !batch {Button("行内改名"){rename = .task(item.id)}}
            if todayView {
                let pinned=item.isPinned(now)
                Button(pinned ? "取消置顶":"置顶",systemImage:pinned ? "pin.slash":"pin"){binding(item).wrappedValue.todayPin=pinned ? nil:Habit.key(now)}
            }
            if !item.trashed {
                Button(item.completed==nil ? "标记完成":"重新打开"){store.data.setCompleted([item.id],item.completed==nil)}
                if !batch {TaskSkipActions(store:store,task:item)}
                Button("复制为新任务"){store.duplicate(item)}
                Menu("优先级"){
                    ForEach(1...4,id:\.self){p in Button("P\(p)"){binding(item).wrappedValue.priority=p}}
                }
                Menu("移动到"){
                    Button("收集箱"){binding(item).wrappedValue.list=nil}
                    ForEach(store.data.groups.filter{!$0.isFolder}){g in Button(g.name){binding(item).wrappedValue.list=g.id}}
                }
            }
            if !item.trashed && item.isPending {
                LaterActions(store:store,item:item)
                if item.termID==nil {Menu("快速改期"){dateOptions(item)}}
                Divider()
                Button(store.book.active==nil ? "为此任务专注":"查看当前专注"){
                    if store.book.active==nil {store.focusRequest=item.id}
                    store.module = .focus
                }
            }
            if !item.trashed,let project=store.data.owner(of:item){
                Button("打开项目 · "+project.name){store.showProject(project.id)}
                if item.isPending {Button("开始番茄计时"){store.projectTimer(item.id)}}
            }
            if item.calendarLink != nil {
                Button("在日历中查看"){store.showSchedule(item)}
            }
            Button(item.trashed ? "恢复任务":"移入回收站"){binding(item).wrappedValue.trashed.toggle();selection=nil}
        }
    }
}

extension Todo {
    func isPinned(_ date:Date)->Bool {todayPin==Habit.key(date)}
}
extension Array where Element==Todo {
    func pinsFirst(_ date:Date)->[Todo] {
        let key=Habit.key(date)
        return filter{$0.todayPin==key}+filter{$0.todayPin != key}
    }
}
func todayPinChecks()throws {
    let day=Civil.cal.startOfDay(for:Date())
    let first=Todo(title:"普通",due:day,priority:1)
    var second=Todo(title:"重要日程",due:day,priority:3,cycle:.daily)
    var third=Todo(title:"置顶二",due:day,priority:2)
    second.todayPin=Habit.key(day);third.todayPin=Habit.key(day)
    let items=[first,second,third]
    precondition(items.pinsFirst(day)==[second,third,first])
    precondition(items.sorted{$0.priority<$1.priority}.pinsFirst(day)==[third,second,first])
    precondition(items.pinsFirst(Civil.plus(day,1))==items)
    var a=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(Archive(items:items))).validated()
    precondition(a.items==items)
    a.setCompleted([second.id],true,now:day)
    precondition(a.items.count==4 && a.items[3].todayPin==nil)
    a.items[1].todayPin=nil
    precondition(a.items.pinsFirst(day).first?.id==third.id)
    print("Today pins passed: multiple tasks, priority order, rollover, archive, recurrence and unpin")
}
