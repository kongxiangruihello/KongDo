import SwiftUI

let navigation = [
    ("inbox","收集箱","tray",Color.blue),
    ("today","今天","sun.max",Color.orange),
    ("tomorrow","明天","sunrise",Color.pink),
    ("week","最近七天","calendar",Color.teal),
    ("late","已逾期","clock.badge.exclamationmark",Color.red),
    ("all","全部待办","square.stack",Color.indigo),
    ("done","已完成","checkmark.circle",Color.green),
    ("trash","回收站","trash",Color.gray)
]
struct Home:View {
    @Environment(\.openWindow) var openWindow
    @ObservedObject var store:Store
    @State var checked=Set<UUID>()
    @State var batch=false
    @State var ruleEdit:Smart?
    var smart:Smart? {store.data.smart?.first{$0.id.uuidString==filter}}
    @State var filter = "today"
    @State var search = ""
    @State var draft = ""
    @State var editing:Grouping?
    @State var selection:UUID?
    @State var now = Date()
    @State var pending:UUID?
    @FocusState var adding:Bool
    @FocusState var searching:Bool
    @AppStorage("appearance") var appearance = 0
    var active:Grouping? {store.data.groups.first{$0.id.uuidString == filter}}
    var title:String {search.isEmpty ? (navigation.first{$0.0 == filter}?.1 ?? active?.name ?? smart?.name ?? filter) : "搜索结果"}
    var filtered:[Todo] {store.data.items.filter{matches($0,filter,search)}}
    var body:some View {
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min:185,ideal:215,max:360)
        } content: {
            center.navigationSplitViewColumnWidth(min:310,ideal:450)
        } detail: {
            if let id = selection,let item = store.data.items.first(where:{$0.id == id}) {
                Inspector(item:binding(item),store:store,erase:{pending = id}).id(id)
            } else {
                ContentUnavailableView("选择一项任务",systemImage:"checklist",description:Text("在这里安排时间、拆分步骤或记录想法。"))
            }
        }
        .frame(minWidth:860,minHeight:540)
        .tint(.teal)
        .preferredColorScheme(appearance == 0 ? nil : appearance == 1 ? .light : .dark)
        .toolbar {
            ToolbarItemGroup {
                Button("日历",systemImage:"calendar"){openWindow(id:"calendar")}.keyboardShortcut("2")
                Button("新增任务",systemImage:"plus"){batch=false;if smart != nil || ["done","trash","late"].contains(filter){filter="inbox"};search="";adding=true}.keyboardShortcut("n")
                Button("搜索",systemImage:"magnifyingglass"){searching=true}.keyboardShortcut("f")
                Button("检查更新",systemImage:"arrow.down.circle"){AppUpdateWindow.shared.show()}
                SettingsLink { Image(systemName:"gearshape") }.help("设置")
            }
        }
        .onReceive(Timer.publish(every:30,on:.main,in:.common).autoconnect()){now=$0}
        .onChange(of:filter){selection=nil;search="";batch=false;checked=[]}
        .onChange(of:search){selection=nil;checked=[]}
        .onChange(of:batch){checked=[];selection=nil}
        .sheet(item:$ruleEdit){rule in SmartEditor(rule:rule,store:store,filter:$filter)}
        .sheet(item:$editing){group in
            GroupEditor(group:group,store:store,filter:$filter)
        }
        .alert("永久删除这项任务？",isPresented:Binding(get:{pending != nil},set:{if !$0 {pending=nil}})){
            Button("取消",role:.cancel){}
            Button("永久删除",role:.destructive){if let id=pending{store.data.items.removeAll{$0.id==id};selection=nil}}
        }
        .alert("KongDo",isPresented:Binding(get:{store.message != nil},set:{if !$0{store.message=nil}})){
            Button("好"){}
        } message:{Text(store.message ?? "")}
        .disabled(store.database == nil)
    }
    func binding(_ task:Todo)->Binding<Todo> {
        Binding(get:{store.data.items.first{$0.id==task.id} ?? task},set:{value in
            if let i=store.data.items.firstIndex(where:{$0.id==task.id}) {store.data.items[i]=value}
        })
    }
    func link(_ key:String,_ name:String,_ symbol:String,_ color:Color)->some View {
        let count=store.data.items.filter{matches($0,key,"")}.count
        return HStack(spacing:10){
            Image(systemName:symbol).foregroundStyle(color).frame(width:19)
            Text(name).lineLimit(1)
            Spacer()
            if count>0 {Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)}
        }.padding(.vertical,4).contentShape(Rectangle()).tag(key)
        .dropDestination(for:String.self){values,_ in
            guard let raw=values.first,let i=store.data.items.firstIndex(where:{$0.id.uuidString==raw}) else{return false}
            if store.data.smart?.contains(where:{$0.id.uuidString==key}) == true {return false}
            if key=="inbox" || UUID(uuidString:key) != nil {store.data.items[i].list=UUID(uuidString:key)}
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
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:38,height:38)
                Text("KongDo").font(.title2.bold())
                Spacer()
                Menu {
                    Button("新建清单"){editing=Grouping(name:"")}
                    Button("新建智能清单"){ruleEdit=Smart()}
                    Button("新建文件夹"){editing=Grouping(name:"",isFolder:true)}
                } label:{Image(systemName:"plus.circle")}.menuStyle(.borderlessButton).fixedSize()
            }.padding(.horizontal,14)
            TextField("搜索任务、标签和备注",text:$search).textFieldStyle(.roundedBorder).focused($searching)
                .overlay(alignment:.trailing){if !search.isEmpty {Button{search=""}label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).padding(.trailing,5)}}
                .padding(.horizontal,12)
            List(selection:Binding<String?>(get:{filter},set:{if let value=$0 {filter=value;search=""}})){
                Button{openWindow(id:"habits")}label:{Label("习惯",systemImage:"leaf").foregroundStyle(.green)}.buttonStyle(.plain).keyboardShortcut("6")
                Button{openWindow(id:"focus")}label:{Label("专注",systemImage:"timer").foregroundStyle(.teal)}.buttonStyle(.plain).keyboardShortcut("5")
                Button{openWindow(id:"matrix")}label:{Label("四象限",systemImage:"square.grid.2x2").foregroundStyle(.indigo)}.buttonStyle(.plain).keyboardShortcut("3")
                Button{openWindow(id:"board")}label:{Label("项目看板",systemImage:"rectangle.split.3x1").foregroundStyle(.orange)}.buttonStyle(.plain).keyboardShortcut("4")
                Button{openWindow(id:"calendar")}label:{Label("日历",systemImage:"calendar").foregroundStyle(.teal)}.buttonStyle(.plain)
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
                    ForEach(Set(store.data.items.filter{!$0.trashed}.flatMap(\.tags)).sorted(),id:\.self){tag in
                        link("#"+tag,tag,"number",.secondary)
                    }
                }
            }.listStyle(.sidebar)
        }
    }
    func add(){
        let name=draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty else{return}
        var item=Todo.parse(name)
        item.list=active?.id
        if item.due==nil && ["today","week","tomorrow"].contains(filter){
            item.due=Calendar.current.date(byAdding:.day,value:filter=="tomorrow" ? 1:0,to:Date())
        }
        if filter.hasPrefix("#"){item.labels=String(filter.dropFirst())}
        store.data.items.insert(item,at:0)
        selection=item.id
        draft=""
        adding=true
    }
    var center:some View {
        VStack(alignment:.leading,spacing:0){
            VStack(alignment:.leading,spacing:12){
                Text(now.formatted(.dateTime.year().month().day().weekday()))
                    .font(.callout).foregroundStyle(.secondary)
                HStack(alignment:.firstTextBaseline){
                    Text(title).font(.system(size:29,weight:.bold)).lineLimit(1)
                    Text("\(filtered.count)").font(.title3).foregroundStyle(.secondary)
                    Spacer()
                    Button(batch ? "结束":"多选"){batch.toggle()}.buttonStyle(.borderless)
                }
                if batch {batchBar}
                else if smart==nil && search.isEmpty && !["done","trash","late"].contains(filter){
                    HStack{
                        Button(action:add){Image(systemName:"plus").foregroundStyle(.teal)}.buttonStyle(.plain)
                        TextField("添加任务，回车保存",text:$draft).focused($adding).onSubmit(add).textFieldStyle(.plain)
                    }.padding(12).background(.teal.opacity(0.09),in:RoundedRectangle(cornerRadius:10))
                    if !draft.isEmpty {
                        let info=Todo.parse(draft).scheduleText
                        if !info.isEmpty {Label(info,systemImage:"calendar").font(.caption).foregroundStyle(.teal)}
                    }
                }
            }.padding(20)
            if filtered.isEmpty {
                ContentUnavailableView(search.isEmpty ? "暂无任务":"没有找到匹配项",systemImage:search.isEmpty ? "checkmark.circle":"magnifyingglass")
            } else {
                List(filtered,selection:batch ? Binding<UUID?>.constant(nil):$selection){item in
                    row(item).tag(item.id).draggable(item.id.uuidString)
                    .dropDestination(for:String.self){values,_ in
                        guard let raw=values.first,let from=store.data.items.firstIndex(where:{$0.id.uuidString==raw}),let to=store.data.items.firstIndex(where:{$0.id==item.id}) else{return false}
                        store.data.items.move(fromOffsets:IndexSet(integer:from),toOffset:from<to ? to+1:to)
                        return true
                    }
                }.listStyle(.inset)
            }
        }
    }
    func row(_ item:Todo)->some View {
        HStack(alignment:.top,spacing:12) {
            if batch {
                Toggle("",isOn:Binding(get:{checked.contains(item.id)},set:{v in if v {checked.insert(item.id)} else {checked.remove(item.id)}})).labelsHidden().toggleStyle(.checkbox)
            } else {
            Button{store.data.setCompleted([item.id],item.completed == nil)} label:{
                Image(systemName:item.completed == nil ? "circle":"checkmark.circle.fill")
                    .font(.title3).foregroundStyle([Color.red,.orange,.blue,.secondary][item.priority-1])
            }.buttonStyle(.plain).disabled(item.trashed).help("切换完成状态")
            }
            VStack(alignment:.leading,spacing:5){
                Text(item.title).strikethrough(item.completed != nil).font(.body.weight(.medium)).lineLimit(2)
                HStack(spacing:9){
                    if let due=item.due {
                        Text(due.formatted(date:.abbreviated,time:item.timed ? .shortened:.omitted))
                            .foregroundStyle(due < (item.timed ? now:Calendar.current.startOfDay(for:now)) && item.completed == nil ? Color.red:.secondary)
                    }
                    if item.lead != nil {Image(systemName:"bell.fill").foregroundStyle(.teal)}
                    if item.cycle != nil {Image(systemName:"repeat")}
                    if !item.steps.isEmpty{Label("\(item.steps.filter(\.done).count)/\(item.steps.count)",systemImage:"checklist")}
                    if let tag=item.tags.first{Text("#"+tag).foregroundStyle(.teal)}
                    Spacer()
                    Text(store.data.groups.first{$0.id==item.list}?.name ?? "收集箱")
                }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }.padding(.vertical,7).contentShape(Rectangle())
        .contextMenu{
            if !item.trashed && item.completed==nil {
                Button(store.book.active==nil ? "为此任务专注":"查看当前专注"){
                    if store.book.active==nil {store.focusRequest=item.id}
                    openWindow(id:"focus")
                }
            }
            if !item.trashed && item.completed==nil && item.due != nil {
                Button("在日历中查看"){store.calendarTarget=item.id;openWindow(id:"calendar")}
            }
            Button(item.trashed ? "恢复任务":"移入回收站"){binding(item).wrappedValue.trashed.toggle();selection=nil}
        }
    }
}
