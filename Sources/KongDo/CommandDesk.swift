import SwiftUI

enum DeskRoute:Hashable {
    case module(Module),list(String),academic(Int),tool(ProjectTool),project(UUID),task(UUID)
    case add,search,capture,toggleRail,update
}
struct DeskCommand:Identifiable {
    let id:DeskRoute
    let title:String
    let symbol:String
    let detail:String
    let terms:String
    init(_ route:DeskRoute,_ name:String,_ icon:String,_ hint:String,_ keywords:String=""){
        id=route;title=name;symbol=icon;detail=hint;terms=keywords
    }
    static func choices(_ data:Archive,_ query:String)->[Self]{
        let words=query.split(whereSeparator:{$0.isWhitespace}).map(String.init)
        var commands=[Self(.add,"新增任务","plus.circle","⌘N","新建 添加"),
                      Self(.search,"全局搜索","text.magnifyingglass","⇧⌘F","查找 文件 资料"),
                      Self(.capture,"随手记","square.and.pencil","⌥⌘K","速记 记录")]
        commands+=Module.allCases.map{Self(.module($0),$0.rawValue,$0.symbol,"⌘"+String($0.shortcut).uppercased(),$0 == .academic ? "学术 导航":$0 == .goals ? "项目管理 导航":"导航")}
        for row in navigation {commands.append(Self(.list(row.0),row.1,row.2,"清单","任务"))}
        for (index,title,alias) in [(0,"课程表","学期课表"),(6,"寒暑假","假期"),(7,"登记成果","成果档案 聘期考核 年度汇编 年度总结")] {
            commands.append(Self(.academic(index),title,"graduationcap","教学与成果",alias))
        }
        for tool in ProjectTool.allCases where tool != .desk {
            commands.append(Self(.tool(tool),tool.rawValue,"folder","项目"))
        }
        commands.append(Self(.toggleRail,"切换精简导航","sidebar.left","外观","展开 收起 侧栏"))
        commands.append(Self(.update,"检查更新","arrow.down.circle","KongDo"))
        guard !words.isEmpty else{return commands}
        var exact=[Self](),other=[Self]()
        func include(_ c:Self){
            let haystack=c.title+" "+c.detail+" "+c.terms
            guard words.allSatisfy({haystack.localizedStandardContains($0)}) else{return}
            if c.title.localizedCaseInsensitiveCompare(query) == .orderedSame {exact.append(c)}
            else if other.count<80 {other.append(c)}
        }
        for c in commands {include(c)}
        for g in data.orderedProjects {
            include(Self(.project(g.id),g.name,g.projectSymbol,g.archived ? "归档项目":"项目",g.phases.map(\.title).joined(separator:" ")))
        }
        let names=Dictionary(uniqueKeysWithValues:data.groups.map{($0.id,$0.name)})
        for t in data.items where !t.trashed {
            let list=t.list.flatMap{names[$0]} ?? "收集箱"
            include(Self(.task(t.id),t.title,t.completed==nil ? "circle":"checkmark.circle",t.completed==nil ? list:"已完成 · "+list,"任务 "+t.labels))
        }
        return Array((exact+other).prefix(80))
    }
}

struct CommandDesk:View {
    @ObservedObject var store:Store
    let choose:(DeskRoute)->Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused:Bool
    @State private var query=""
    @State private var index=0
    @State private var hover:DeskRoute?
    @State private var rows=DeskCommand.choices(Archive(),"")
    @State private var ready=""
    private func run(_ row:DeskCommand){
        guard ready==query else{return}
        choose(row.id);dismiss()
    }
    var body:some View {
        VStack(spacing:0){
            HStack(spacing:12){
                Image(systemName:"command").font(.title2).foregroundStyle(Color.accentColor)
                TextField("输入命令、项目名或任务名",text:$query).textFieldStyle(.plain)
                    .font(.system(size:18)).focused($focused)
                    .onSubmit{
                        if ready==query {if rows.indices.contains(index){run(rows[index])}}
                        else if let match=DeskCommand.choices(store.data,query).first {choose(match.id);dismiss()}
                    }
                    .onKeyPress(.upArrow){move(-1);return .handled}
                    .onKeyPress(.downArrow){move(1);return .handled}
                Button("关闭"){dismiss()}.keyboardShortcut(.cancelAction)
            }.padding(18)
            Divider()
            if ready != query {ProgressView().frame(maxWidth:.infinity,maxHeight:.infinity)}
            else if rows.isEmpty {ContentUnavailableView("没有匹配的命令、项目或任务",systemImage:"magnifyingglass")}
            else {
                ScrollViewReader{proxy in
                    ScrollView{
                        LazyVStack(spacing:3){
                            ForEach(rows.indices,id:\.self){i in
                                let row=rows[i]
                                Button{run(row)}label:{
                                    HStack(spacing:12){
                                        Image(systemName:row.symbol).frame(width:23).foregroundStyle(Color.accentColor)
                                        Text(row.title).lineLimit(1)
                                        Spacer()
                                        Text(row.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        if index==i {Image(systemName:"return").font(.caption)}
                                    }.padding(.horizontal,12).frame(height:37)
                                        .background(Color.accentColor.opacity(index==i ? 0.15:hover==row.id ? 0.07:0),in:RoundedRectangle(cornerRadius:8))
                                        .contentShape(Rectangle())
                                }.buttonStyle(.plain).id(i)
                                    .onHover{hover=$0 ? row.id:nil}
                            }
                        }.padding(9)
                    }.onChange(of:index){proxy.scrollTo(index)}
                    .onChange(of:ready){proxy.scrollTo(0,anchor:.top)}
                }
            }
            Divider()
            HStack{
                Text("↑ ↓ 选择    回车执行    Esc 关闭")
                Spacer()
                Text("⇧⌘F  搜索正文与资料")
            }.font(.caption).foregroundStyle(.secondary).padding(13)
        }.frame(width:560,height:470).background(StudyPaper())
        .onAppear{focused=true}
        .task(id:query){
            let text=query,db=store.data
            if !text.isEmpty {try? await Task.sleep(for:.milliseconds(65))}
            guard !Task.isCancelled else{return}
            let found=await Task.detached(priority:.userInitiated){DeskCommand.choices(db,text)}.value
            if !Task.isCancelled {rows=found;index=0;ready=text}
        }
    }
    private func move(_ step:Int){
        guard !rows.isEmpty else{return}
        index=(index+step+rows.count)%rows.count
    }
}

extension Workspace {
    func performDeskRoute(_ command:DeskRoute){
        switch command {
        case .module(let m):store.module=m
        case .task(let id):taskJump+=1;store.showListTask(id)
        case .project(let id):store.showProject(id)
        case .list(let filter):
            store.listSelection=nil;store.listSearch="";store.listFilter=filter;store.module = .tasks
        case .tool(let tool):store.projectTool=tool;store.module = .goals
        case .academic(let tab):
            UserDefaults.standard.set(tab,forKey:"academicTab");store.module = .academic
        case .add:store.taskAction="new";store.module = .tasks
        case .search:globalSearch=true
        case .capture:QuickPanel.shared.show()
        case .toggleRail:compact.toggle()
        case .update:AppUpdateWindow.shared.show()
        }
    }
}

func commandChecks() throws {
    let now=Date()
    var goal=LongGoal(name:"论文撰写")
    let parent=goal.phases[0].id
    let child=goal.addChild(parent,title:"古籍校勘")!
    let first=Todo(title:"整理",due:now,priority:1)
    var pinned=Todo(title:"核对引文",due:now,phase:child)
    pinned.todayPin=Habit.key(now)
    let discarded=Todo(title:"核对引文",trashed:true)
    var db=Archive(items:[first,pinned,discarded],goals:[goal])
    precondition(TodayPlan(db,now:now).due.first?.id==pinned.id)
    precondition(DeskCommand.choices(db,"核对 引文").map(\.id)==[.task(pinned.id)])
    precondition(DeskCommand.choices(db,"古籍").first?.id == .project(goal.id))
    precondition(DeskCommand.choices(db,"今天").first?.id == .list("today"))
    precondition(DeskCommand.choices(db,"文献阅读").first?.id == .tool(.reading))
    let a=db.renameTitle(.phase(goal.id,child),from:"古籍校勘",to:" 校订 ")
    let b=db.renameTitle(.project(goal.id),from:goal.name,to:"书稿")
    let c=db.renameTitle(.task(pinned.id),from:pinned.title,to:"校对")
    let stale=db.renameTitle(.task(pinned.id),from:pinned.title,to:"覆盖")
    let blank=db.renameTitle(.task(first.id),from:first.title,to:"  ")
    precondition(a && b && c && !stale && !blank)
    let saved=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(db)).validated()
    let phase=saved.objectives[0].phases.first{$0.id==child}
    precondition(phase?.parentID==parent && phase?.title=="校订")
    precondition(saved.items[1].title=="校对" && saved.owner(of:saved.items[1])?.name=="书稿")
    var order=DeskBlock.order("")
    order.swapAt(0,2)
    precondition(DeskBlock.order(DeskBlock.swapping(.today,.writing,in:""))==order)
    print("Command checks passed: routes, pins, title editing, subphase links, card order")
}
