import SwiftUI

private let hues:[(String,Color)]=[("松绿",.teal),("靛青",.indigo),("琥珀",.orange),("朱红",.red),("紫藤",.purple),("湖蓝",.blue)]
private let emblems=["folder.fill","books.vertical.fill","graduationcap.fill","pencil.and.outline","desktopcomputer","airplane","heart.fill","star.fill","house.fill","briefcase.fill"]
extension LongGoal {
    var projectColor:Color {hues.first{$0.0==hue}?.1 ?? .teal}
    var projectSymbol:String {emblem ?? (research==true ? "books.vertical.fill":"folder.fill")}
}
struct ProjectMark:View {
    let goal:LongGoal
    var body:some View {
        Image(systemName:goal.projectSymbol).font(.system(size:18)).foregroundStyle(goal.projectColor)
            .frame(width:38,height:38).background(goal.projectColor.opacity(0.12),in:RoundedRectangle(cornerRadius:10))
    }
}
struct ProjectOptions:View {
    @Binding var goal:LongGoal
    let folders:[ProjectFolder]
    var body:some View {
        Picker("文件夹",selection:$goal.folderID){
            Text("未分类").tag(nil as UUID?)
            ForEach(folders){Text($0.name).tag(Optional($0.id))}
        }
        Picker("项目状态",selection:$goal.stateName){
            Text("自动 · 按任务完成情况").tag(nil as String?)
            ForEach(["计划中","进行中","已暂停","已完成"],id:\.self){Text($0).tag(Optional($0))}
        }
        HStack{
            ProjectMark(goal:goal)
            Picker("图标",selection:$goal.emblem){
                Text("默认").tag(nil as String?)
                ForEach(emblems,id:\.self){Image(systemName:$0).tag(Optional($0))}
            }
            Picker("颜色",selection:$goal.hue){
                ForEach(hues.map{$0.0},id:\.self){Text($0).tag(Optional($0))}
                Text("默认").tag(nil as String?)
            }
        }
        Toggle("置顶",isOn:Binding(get:{goal.featured==true},set:{goal.featured=$0}))
    }
}

enum ProjectTool:String,CaseIterable {
    case desk="项目总览",writing="写作进度",reading="文献阅读",templates="任务模板",review="工作回顾"
}
struct GoalCenter:View {
    @Environment(\.narrowDesk) private var narrow
    @ObservedObject var store:Store
    @AppStorage("projectListMode") private var compact=false
    @State private var pattern:ProjectPattern?
    @State private var savingPattern=false
    @State private var deletePattern:ProjectPattern?
    @State private var search=""
    @State private var research=false
    @State private var editing:LongGoal?
    @State private var selected:UUID?
    @State private var page=0
    @State private var folder="all"
    @State private var filter="全部项目"
    @State private var sort="手动排序"
    @State private var folderDraft:ProjectFolder?
    @State private var removal:ProjectFolder?
    private var folders:[ProjectFolder]{store.data.folders}
    private var active:LongGoal? {store.data.objectives.first{$0.id==selected}}
    var body:some View {
        VStack(spacing:0){
            if !store.projectRoom {
            HStack(spacing:18){
                StudyHeading("项目","PROJECTS")
                Spacer()
                if store.projectTool != .desk {Button("项目总览",systemImage:"chevron.left"){store.projectTool = .desk;selected=nil}}
                Picker("项目工具",selection:$store.projectTool){
                    ForEach(ProjectTool.allCases,id:\.self){tool in
                        Text(tool == .desk ? "项目工具":tool.rawValue).tag(tool)
                    }
                }.labelsHidden().frame(width:145)
                Spacer()
                Menu {
                    Button("空白项目"){create(false)}
                    Button("科研项目"){create(true)}
                    Divider()
                    Menu("内置项目模板"){
                        ForEach(ProjectPattern.library){entry in
                            Button(entry.name){savingPattern=false;pattern=entry}
                        }
                    }
                    if !store.data.patterns.isEmpty {
                        Menu("我的模板"){
                            ForEach(store.data.patterns){entry in
                                Button(entry.name){savingPattern=false;pattern=entry}
                            }
                        }
                        Menu("删除模板"){
                            ForEach(store.data.patterns){entry in Button(entry.name){deletePattern=entry}}
                        }
                    }
                }label:{Label("新建项目",systemImage:"plus")}.fixedSize()
            }.studyHeader()
            Divider()
            }
            if store.projectTool == .review {ReportPage(store:store)}
            else if store.projectTool == .writing {WritingPage(store:store)}
            else if store.projectTool == .reading {ReadingDesk(store:store)}
            else if store.projectTool == .templates {TemplatesPage(store:store)}
            else if let g=active {
                HStack{
                    if store.projectRoom {
                        Button("退出沉浸",systemImage:"arrow.down.right.and.arrow.up.left"){store.projectRoom=false}
                            .keyboardShortcut("i",modifiers:[.command,.shift])
                        Spacer()
                    } else {
                    Button("返回总览",systemImage:"chevron.left"){selected=nil}.keyboardShortcut("[",modifiers:.command)
                    Text(folderName(g)).lineLimit(1).foregroundStyle(.secondary).help(folderName(g))
                    Spacer()
                    Button("沉浸",systemImage:"arrow.up.left.and.arrow.down.right"){store.projectRoom=true}
                        .keyboardShortcut("i",modifiers:[.command,.shift])
                    Menu("更多",systemImage:"ellipsis.circle"){
                    Button("复制项目",systemImage:"doc.on.doc"){
                        var value=ProjectPattern(g,store.data.items)
                        value.name+=" · 副本";savingPattern=false;pattern=value
                    }
                    Button("保存为模板",systemImage:"square.on.square"){
                        savingPattern=true;pattern=ProjectPattern(g,store.data.items)
                    }
                    }.fixedSize().help("复制项目或保存为模板")
                    if g.archived {Text("已归档")}
                    if g.featured==true {Image(systemName:"pin.fill").foregroundStyle(.orange)}
                    }
                }.padding(.horizontal,24).padding(.top,14)
                GoalDetail(store:store,goal:g,viewMode:$page,edit:{editing=g}).id(g.id)
            } else {
                TimelineView(.periodic(from:.now,by:60)){context in
                    desk(store.data.projectIndex(now:context.date),now:context.date)
                }
            }
        }
        .onChange(of:store.projectTool){if store.projectTool != .desk {store.projectRoom=false;selected=nil}}
        .onChange(of:active?.id){if active==nil {store.projectRoom=false}}
        .onChange(of:store.searchTarget,initial:true){
            if let id=store.searchTarget,store.data.objectives.contains(where:{$0.id==id}){
                store.projectTool = .desk;page=0;selected=id;store.searchTarget=nil
            }
        }
        .onChange(of:folders){
            if let id=UUID(uuidString:folder),!folders.contains(where:{$0.id==id}) {folder="all"}
        }
        .sheet(item:$pattern){value in
            PatternForm(store:store,pattern:value,saving:savingPattern,folder:active?.folderID ?? UUID(uuidString:folder)){id in
                store.projectTool = .desk;page=0;selected=id;filter="全部项目";folder="all";search="";research=false
            }
        }
        .alert("删除此模板？",isPresented:Binding(get:{deletePattern != nil},set:{if !$0 {deletePattern=nil}}),presenting:deletePattern){entry in
            Button("删除模板",role:.destructive){store.data.projectTemplates=store.data.patterns.filter{$0.id != entry.id}}
            Button("取消",role:.cancel){}
        } message:{entry in Text("删除「\(entry.name)」不会影响已创建的项目。")}
        .sheet(item:$editing){g in
            GoalEditor(goal:g,existing:store.data.objectives.contains{$0.id==g.id},folders:folders){v in
                store.data.saveProject(v)
                if selected != v.id {page=0}
                selected=v.id;store.projectTool = .desk
                search="";research=false;folder="all";filter=v.archived ? "已归档":"全部项目"
            }
        }
        .sheet(item:$folderDraft){f in
            FolderForm(draft:f,folders:folders){value in
                var all=folders
                if let i=all.firstIndex(where:{$0.id==value.id}) {all[i]=value}
                else {all.append(value)}
                store.data.projectFolders=all
                folder=value.id.uuidString;filter="全部项目";search="";research=false
            }
        }
        .alert("移除文件夹？",isPresented:Binding(get:{removal != nil},set:{if !$0 {removal=nil}}),presenting:removal){f in
            Button("移除",role:.destructive){store.data.removeFolder(f.id);folder="all"}
            Button("取消",role:.cancel){}
        } message:{f in Text("「\(f.name)」中的项目将移至未分类，所有任务和进度都会保留。")}
    }
    private func create(_ academic:Bool){
        var g=LongGoal()
        if academic {
            g.research=true
            g.phases=["选题与立项","资料整理","研究与撰写","审校与结项"].map{GoalPhase(title:$0)}
        }
        g.folderID=UUID(uuidString:folder);editing=g
    }
    private func folderName(_ g:LongGoal)->String {folders.first{$0.id==g.folderID}?.name ?? "未分类"}
    private func matches(_ row:ProjectSummary,_ key:String)->Bool {
        if key=="已归档" {return row.goal.archived}
        if row.goal.archived {return false}
        switch key {
        case "全部项目":return true
        case "需关注":return row.signal.rank>=2
        case "七日内到期":return row.soon
        case "已延期":return row.late
        default:return row.status==key
        }
    }
    private func desk(_ all:[ProjectSummary],now:Date)->some View {
        let scope=all.filter{row in
            let g=row.goal
            return (folder=="all" || folder==(g.folderID?.uuidString ?? "none")) &&
                (!research || g.research==true) && g.matchesProject(search)
        }
        let shown=scope.filter{matches($0,filter)}.sorted{a,b in
            if (a.goal.featured==true) != (b.goal.featured==true){return a.goal.featured==true}
            switch sort {
            case "截止日期":return (a.goal.deadline ?? .distantFuture)<(b.goal.deadline ?? .distantFuture)
            case "完成进度":return a.ratio>b.ratio
            case "项目名称":return a.goal.name.localizedStandardCompare(b.goal.name) == .orderedAscending
            default:return false
            }
        }
        let ids=shown.map(\.id)
        return HStack(spacing:0){
            sidebar(all)
            Divider()
            VStack(spacing:16){
                stats(scope)
                HStack{
                    ProjectFindField(text:$search,prompt:"搜索项目、目标或阶段").frame(maxWidth:325)
                    if !search.isEmpty || filter != "全部项目" || folder != "all" || research {
                        Text("\(shown.count) 项").font(.caption).foregroundStyle(.secondary)
                        Button("重置"){search="";filter="全部项目";folder="all";research=false}.buttonStyle(.link)
                    }
                    Spacer()
                    Picker("排序",selection:$sort){
                        ForEach(["手动排序","截止日期","完成进度","项目名称"],id:\.self){Text($0).tag($0)}
                    }.labelsHidden().frame(width:114)
                    Picker("布局",selection:$compact){
                        Image(systemName:"square.grid.2x2").tag(false).help("卡片")
                        Image(systemName:"list.bullet").tag(true).help("列表")
                    }.labelsHidden().pickerStyle(.segmented).frame(width:86)
                }
                if shown.isEmpty {
                    ContentUnavailableView{
                        Label("没有匹配的项目",systemImage:"folder")
                    } description:{Text("可清除筛选条件，或新建一个项目。")} actions:{
                        Button("清除筛选"){folder="all";research=false;search="";filter="全部项目"}
                        Button("新建项目"){create(false)}
                    }
                } else {
                    ScrollView{
                        if !["已完成","已归档","已暂停"].contains(filter) {
                            ProjectAgendaStrip(store:store,summaries:shown,now:now){id in page=0;selected=id}.padding(.bottom,10)
                        }
                        LazyVGrid(columns:compact ? [GridItem(.flexible())]:[GridItem(.adaptive(minimum:330),spacing:14)],spacing:compact ? 6:14){
                            ForEach(shown){row in
                                entry(row,ids)
                            }
                        }.padding(2)
                    }
                }
            }.padding(18).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
        }
    }
    private func stats(_ scope:[ProjectSummary])->some View {
        let rows=scope.filter{!$0.goal.archived}
        let total=rows.reduce(0){$0+$1.total}
        let done=rows.reduce(0){$0+$1.done}
        return HStack(spacing:6){
            ForEach(["全部项目","进行中","七日内到期","已延期","已完成"],id:\.self){key in
                Button{filter=key}label:{
                    VStack(spacing:5){
                        Text(key).font(.caption).lineLimit(1)
                        Text("\(rows.filter{matches($0,key)}.count)").font(.title2.bold()).monospacedDigit()
                    }.frame(maxWidth:.infinity).padding(.vertical,10)
                    .background(filter==key ? Color.accentColor.opacity(0.15):Color.clear,in:RoundedRectangle(cornerRadius:10))
                }.buttonStyle(.plain)
            }
            Divider().frame(height:43)
            VStack(spacing:5){
                Text("任务进度").font(.caption)
                Text(total==0 ? "—":"\(100*done/total)%").font(.title2.bold()).foregroundStyle(Color.accentColor)
            }.frame(maxWidth:.infinity).help("当前范围内未归档项目共完成 \(done) / \(total) 项任务")
        }.padding(8).studySurface()
        .overlay(alignment:.bottom){
            if total>0 {
                ProgressView(value:Double(done),total:Double(total)).tint(Color.accentColor).padding(.horizontal,12)
            }
        }
    }
    private func sidebar(_ all:[ProjectSummary])->some View {
        ScrollView{
            VStack(alignment:.leading,spacing:10){
                Text("项目范围").font(.folio(16))
                ForEach(["全部项目","需关注","计划中","已暂停","已归档"],id:\.self){key in
                    Button{filter=key}label:{
                        HStack{Text(key);Spacer();Text("\(all.filter{matches($0,key)}.count)")}
                            .padding(7).background(filter==key ? Color.accentColor.opacity(0.15):.clear,in:RoundedRectangle(cornerRadius:7))
                    }.buttonStyle(.plain)
                }
                Toggle("仅科研项目",isOn:$research).toggleStyle(.switch)
                Divider()
                HStack{
                    Text("文件夹").font(.folio(16))
                    Spacer()
                    Button{folderDraft=ProjectFolder(name:"")}label:{Image(systemName:"folder.badge.plus")}.help("新建文件夹")
                }
                folderButton("所有文件夹","all")
                folderButton("未分类","none")
                ForEach(folders){f in
                    HStack{
                        folderButton(f.name,f.id.uuidString)
                        Menu{
                            Button("重命名"){folderDraft=f}
                            Button("移除文件夹",role:.destructive){removal=f}
                        }label:{Image(systemName:"ellipsis")}.menuStyle(.borderlessButton).fixedSize()
                    }
                }
            }.padding(16)
        }.frame(width:narrow ? 166:190).background(.regularMaterial)
    }
    private func folderButton(_ name:String,_ key:String)->some View {
        Button{folder=key}label:{
            Label(name,systemImage:folder==key ? "folder.fill":"folder")
                .lineLimit(1).frame(maxWidth:.infinity,alignment:.leading).padding(6)
                .foregroundStyle(folder==key ? Color.accentColor:Color.primary).contentShape(Rectangle())
        }.buttonStyle(.plain).help(name)
    }
    @ViewBuilder private func entry(_ row:ProjectSummary,_ ids:[UUID])->some View {
        let g=row.goal
        let tile=ProjectTile(row:row,folder:folderName(g),compact:compact,open:{page=$0;selected=g.id},pin:{
            var v=g;v.featured=g.featured != true;store.data.updateGoal(v)
        }).contextMenu{
            Button("编辑项目"){editing=g}
            Menu("移至文件夹"){
                Button("未分类"){var v=g;v.folderID=nil;store.data.updateGoal(v)}
                ForEach(folders){f in Button(f.name){var v=g;v.folderID=f.id;store.data.updateGoal(v)}}
            }
            Button(g.archived ? "恢复项目":"归档项目"){
                var v=g;v.archived.toggle();store.data.saveProject(v)
            }
        }
        if sort=="手动排序" {
            tile
                .draggable("kongdo-project-"+g.id.uuidString){Label(g.name,systemImage:g.projectSymbol).padding(10)}
                .deskDrop(.accentColor){values,_ in
                    let prefix="kongdo-project-"
                    guard let key=values.first,key.hasPrefix(prefix),let id=UUID(uuidString:String(key.dropFirst(prefix.count))) else{return false}
                    return store.data.reorderProject(id,g.id,visible:ids)
                }
        } else {tile}
    }
}

struct ProjectTile:View {
    let row:ProjectSummary
    let folder:String
    let compact:Bool
    let open:(Int)->Void
    let pin:()->Void
    @State private var hovering=false
    var g:LongGoal {row.goal}
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack(spacing:9){
                Button{open(0)}label:{
                    HStack(spacing:10){
                        ProjectMark(goal:g)
                        VStack(alignment:.leading,spacing:4){
                            Text(g.name).font(.folio(compact ? 16:18)).lineLimit(compact ? 1:2)
                            Text((g.research==true ? "科研 · ":"")+folder).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                        if compact {progress.frame(width:126);deadline.frame(width:108)}
                        Text(row.signal.rank>=2 ? row.signal.label:row.status)
                            .font(.caption).foregroundStyle(row.signal.rank>=2 ? row.signal.color:Color.primary)
                            .lineLimit(1).padding(.horizontal,7).padding(.vertical,4)
                            .background(g.projectColor.opacity(0.12),in:Capsule())
                    }.contentShape(Rectangle())
                }.help(g.name)
                Button(action:pin){Image(systemName:g.featured==true ? "pin.fill":"pin")
                        .foregroundStyle(g.featured==true ? Color.orange:Color.secondary).frame(width:22,height:24)}
                    .help(g.featured==true ? "取消置顶":"置顶项目")
                if compact {
                    ViewThatFits(in:.horizontal){
                        shortcuts.fixedSize()
                        Menu{
                            Button("导航树"){open(5)}
                            Button("任务列表"){open(1)}
                            Button("项目日历"){open(6)}
                            Button("时间线"){open(2)}
                            Button("资料库"){open(3)}
                            Button("统计与复盘"){open(4)}
                        }label:{Image(systemName:"ellipsis.circle")}.menuStyle(.borderlessButton).fixedSize()
                    }
                }
            }
            if !compact {
                Button{open(0)}label:{
                    VStack(alignment:.leading,spacing:10){
                        progress
                        Text(row.next.map{"下一步 · "+$0} ?? (row.total==0 ? "尚未添加任务":"任务已全部完成"))
                            .lineLimit(1).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }
                Divider()
                HStack{deadline;Spacer();shortcuts}
            }
        }.buttonStyle(.plain).padding(compact ? 10:15)
        .studySurface()
        .overlay(RoundedRectangle(cornerRadius:13).stroke(hovering ? g.projectColor.opacity(0.65):Color.secondary.opacity(0.12)))
        .onHover{hovering=$0}
    }
    private var shortcuts:some View {
        HStack(spacing:5){
            jump("list.bullet.indent","导航树",5)
            jump("checklist","任务列表",1)
            jump("chart.bar.xaxis","时间线",2)
            jump("books.vertical","资料库",3)
            jump("chart.line.uptrend.xyaxis","统计与复盘",4)
        }.foregroundStyle(g.projectColor)
    }
    private func jump(_ symbol:String,_ name:String,_ tab:Int)->some View {
        Button{open(tab)}label:{
            Image(systemName:symbol).frame(width:26,height:25)
                .background(g.projectColor.opacity(hovering ? 0.12:0.05),in:RoundedRectangle(cornerRadius:6))
        }.accessibilityLabel(name).help(name)
    }
    var progress:some View {
        HStack{
            ProgressView(value:row.ratio).tint(g.projectColor)
            Text("\(row.done)/\(row.total)").font(.caption.monospacedDigit())
        }
    }
    var deadline:some View {
        Label(g.deadline?.formatted(date:.abbreviated,time:.omitted) ?? "未设截止日",systemImage:row.late ? "exclamationmark.circle":"calendar")
            .font(.caption).foregroundStyle(row.late ? Color.red:row.soon ? Color.orange:Color.secondary)
    }
}
private struct FolderForm:View {
    @State var draft:ProjectFolder
    let folders:[ProjectFolder]
    let save:(ProjectFolder)->Void
    @Environment(\.dismiss) var dismiss
    var name:String {draft.name.trimmingCharacters(in:.whitespacesAndNewlines)}
    var duplicate:Bool {folders.contains{$0.id != draft.id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame}}
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            Text("项目文件夹").font(.folio(21))
            TextField("文件夹名称",text:$draft.name)
            if duplicate {Text("已有同名文件夹").foregroundStyle(.orange)}
            HStack{
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){var v=draft;v.name=name;save(v);dismiss()}
                    .keyboardShortcut(.defaultAction).disabled(name.isEmpty || duplicate)
            }
        }.padding(24).frame(width:360)
    }
}
