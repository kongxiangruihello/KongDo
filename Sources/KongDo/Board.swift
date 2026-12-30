import SwiftUI

struct Board:View {
    @ObservedObject var store:Store
    let matrix:Bool
    @AppStorage("appearance") private var appearance=0
    @State private var project:UUID?
    @State private var editing:Todo?
    @State private var column:Stage?
    @State private var now=Date()
    @State private var adding:String?
    @State private var draft=""
    @State private var hover:String?
    @FocusState private var typing:Bool
    private var tasks:[Todo] {store.data.items.filter{!$0.trashed && (project==nil || $0.list==project)}}
    private var groups:[Grouping]{store.data.groups.filter{!$0.isFolder}}
    private var keys:[String]{matrix ? ["0","1","2","3"]:store.data.lanes}
    private func tint(_ key:String)->Color {
        if let q=Int(key) {return [Color.red,.blue,.orange,.secondary][q]}
        switch key {
        case "todo":return .indigo
        case "doing":return .orange
        case "done":return .teal
        default:return .purple
        }
    }
    private func name(_ key:String)->String {
        if let q=Int(key){return quadrantNames[q]}
        return store.data.laneTitle(key)
    }
    var body:some View {
        let all=tasks
        let completed=all.filter{$0.completed != nil}.count
        return VStack(spacing:0){
            HStack(spacing:15){
                VStack(alignment:.leading,spacing:4){
                    StudyHeading(matrix ? "四象限":"项目看板",matrix ? "PRIORITIES":"PROJECTS")
                    Text(matrix ? "P1、P2 为重要 · 今天到期或已逾期为紧急":"拖动卡片切换阶段 · 拖到另一张卡片前排序").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("项目",selection:$project){
                    Text("全部清单").tag(nil as UUID?)
                    ForEach(groups){g in Text(g.name).tag(Optional(g.id))}
                }.frame(width:195)
                if !matrix {Button("添加列",systemImage:"plus"){column=Stage(title:"")}}
                Button(matrix ? "项目看板":"四象限"){store.module = matrix ? .board:.matrix}
                Button("日历",systemImage:"calendar"){store.module = .calendar}
            }.padding(18).background(Color(nsColor:.controlBackgroundColor).opacity(0.55))
            HStack(spacing:12) {
                Text("项目进度").font(.headline)
                ProgressView(value:Double(completed),total:Double(max(1,all.count)))
                Text("\(completed) / \(all.count) 已完成").monospacedDigit()
                Text("\(100*completed/max(1,all.count))%").font(.headline).foregroundStyle(Color.accentColor)
            }.padding(.horizontal,20).padding(.vertical,12)
            Divider()
            if matrix {
                VStack(spacing:12){
                    HStack(spacing:12){lane("0",all);lane("1",all)}
                    HStack(spacing:12){lane("2",all);lane("3",all)}
                }.padding(14)
            } else {
                GeometryReader{geo in
                    ScrollView(.horizontal){
                        HStack(spacing:12){
                            ForEach(keys,id:\.self){key in
                                lane(key,all).frame(width:max(265,(geo.size.width-16)/CGFloat(keys.count)-12))
                            }
                        }.padding(14).frame(height:geo.size.height)
                    }
                }
            }
        }.frame(minWidth:860,minHeight:560)
        .preferredColorScheme(appearance==0 ? nil:appearance==1 ? .light:.dark)
        .onReceive(Timer.publish(every:30,on:.main,in:.common).autoconnect()){now=$0}
        .onChange(of:groups){if !groups.contains(where:{$0.id==project}) {project=nil}}
        .sheet(item:$column){s in StageEditor(store:store,stage:s)}
        .sheet(item:$editing){t in TaskSheet(store:store,original:t)}
    }
    private func accept(_ raw:[String],_ key:String,_ target:UUID?=nil)->Bool {
        guard let text=raw.first,let id=UUID(uuidString:text),tasks.contains(where:{$0.id==id && (!matrix || $0.completed==nil)}) else{return false}
        store.data.place(id,in:key,before:target)
        return true
    }
    private func add(_ key:String){
        let title=draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !title.isEmpty else{return}
        var item=Todo.parse(title)
        item.list=project
        var data=store.data
        data.items.insert(item,at:0)
        data.place(item.id,in:key)
        store.data=data
        draft=""
        typing=true
    }
    private func lane(_ key:String,_ all:[Todo])->some View {
        let list=all.filter{matrix ? ($0.completed==nil && String($0.quadrant(at:now))==key):$0.lane==key}
        let tone=tint(key)
        return VStack(spacing:9){
            HStack{
                Capsule().fill(tone).frame(width:3,height:18)
                Text(name(key)).font(.folio(17)).lineLimit(1)
                Text("\(list.count)").font(.caption.bold()).foregroundStyle(tone)
                Spacer()
                if let stage=store.data.stages?.first(where:{$0.id.uuidString==key}){
                    Button{column=stage}label:{Image(systemName:"ellipsis")}.help("编辑列")
                }
                if key != "done"{
                    Button{adding=key;draft="";DispatchQueue.main.async{typing=true}}label:{Image(systemName:"plus.circle")}.help("新增任务")
                }
            }.buttonStyle(.plain).padding(5)
            if adding==key {
                HStack {
                    TextField("输入任务后按回车",text:$draft).focused($typing).onSubmit{add(key)}
                    Button("关闭"){adding=nil}.buttonStyle(.plain)
                }
            }
            ScrollView {
                LazyVStack(spacing:8){
                    ForEach(list){t in
                        card(t,tone).draggable(t.id.uuidString)
                            .dropDestination(for:String.self){values,_ in accept(values,key,t.id)}
                    }
                    if list.isEmpty {Label("拖放任务到这里",systemImage:"arrow.down.to.line").foregroundStyle(.secondary).padding(18).frame(maxWidth:.infinity).overlay(RoundedRectangle(cornerRadius:10).stroke(tone.opacity(0.35),style:StrokeStyle(lineWidth:1,dash:[5,4])))}
                }.padding(2)
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }.padding(10).frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(tone.opacity(hover==key ? 0.18:0.065),in:RoundedRectangle(cornerRadius:14))
        .overlay{RoundedRectangle(cornerRadius:14).stroke(tone.opacity(hover==key ? 0.75:0.18))}
        .contentShape(Rectangle())
        .dropDestination(for:String.self){values,_ in accept(values,key)} isTargeted:{v in if v {hover=key} else if hover==key {hover=nil}}
    }
    private func card(_ t:Todo,_ tone:Color)->some View {
        let group=groups.first{$0.id==t.list}
        return VStack(alignment:.leading,spacing:8){
            HStack(alignment:.top,spacing:8){
                Button{store.data.setCompleted([t.id],t.completed==nil)}label:{
                    Image(systemName:t.completed==nil ? "circle":"checkmark.circle.fill").font(.title3).foregroundStyle(tone)
                }.buttonStyle(.plain).help("切换完成状态")
                Text(t.title).font(.body.weight(.medium)).lineLimit(3).strikethrough(t.completed != nil)
                    .frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle()).onTapGesture{editing=t}
                if t.priority<4 {Text("P\(t.priority)").font(.caption.bold()).foregroundStyle(t.priority==1 ? Color.red:.secondary)}
            }
            if let due=t.due {
                Label(due.formatted(date:.abbreviated,time:t.timed ? .shortened:.omitted),systemImage:"calendar")
                    .foregroundStyle(t.completed==nil && due < (t.timed ? now:Civil.cal.startOfDay(for:now)) ? Color.red:.secondary)
                    .font(.caption)
            }
            HStack{
                Text(group?.name ?? "收集箱").foregroundStyle(tones[group?.tone ?? 0]).lineLimit(1)
                if matrix && t.manualQuadrant != nil {Text("手动").foregroundStyle(.secondary)}
                Spacer()
                if !t.steps.isEmpty {Label("\(t.steps.filter(\.done).count)/\(t.steps.count)",systemImage:"checklist")}
                Button("详情"){editing=t}.buttonStyle(.plain)
            }.font(.caption)
        }.padding(12).background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:10))
        .shadow(color:.black.opacity(0.055),radius:2,y:1)
        .contextMenu{
            Button("编辑任务"){editing=t}
            if t.completed==nil {
                if t.due != nil {Button("在日历中查看"){store.calendarTarget=t.id;store.module = .calendar}}
                Button("恢复自动象限"){if let i=store.data.items.firstIndex(where:{$0.id==t.id}) {store.data.items[i].manualQuadrant=nil}}
            }
            Menu("移动到"){
                ForEach(keys,id:\.self){key in Button(name(key)){store.data.place(t.id,in:key)}}
            }
        }
    }
}

struct StageEditor:View {
    @ObservedObject var store:Store
    @State var stage:Stage
    @Environment(\.dismiss) var dismiss
    var body:some View {
        let key=stage.id.uuidString
        let name=stage.title.trimmingCharacters(in:.whitespacesAndNewlines)
        return VStack(alignment:.leading,spacing:16){
            Text("看板列").font(.title2.bold())
            TextField("阶段名称",text:$stage.title)
            Text("所有清单共用看板列。删除列后，该列的待办移回“待处理”。").foregroundStyle(.secondary)
            HStack{
                if store.data.lanes.contains(key){
                    Button("删除列",role:.destructive){store.data.removeStage(key);dismiss()}
                }
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){
                    var values=store.data.stages ?? []
                    stage.title=name
                    if let i=values.firstIndex(where:{$0.id==stage.id}){values[i]=stage}
                    else {values.append(stage)}
                    store.data.stages=values
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(name.isEmpty || store.data.lanes.contains{$0 != key && store.data.laneTitle($0)==name})
            }
        }.padding(22).frame(width:380)
    }
}
struct TaskSheet:View {
    @ObservedObject var store:Store
    let original:Todo
    @Environment(\.dismiss) var dismiss
    var current:Todo? {store.data.items.first{$0.id==original.id}}
    var body:some View {
        VStack {
            HStack {
                StudyHeading("任务详情","TASK")
                Spacer()
                Button("完成编辑"){dismiss()}.keyboardShortcut(.cancelAction)
            }.padding()
            Inspector(item:Binding(get:{current ?? original},set:{v in
                if let i=store.data.items.firstIndex(where:{$0.id==v.id}) {store.data.items[i]=v}
            }),store:store,erase:{dismiss()})
        }.frame(width:460,height:620).onChange(of:current?.trashed){dismiss()}
    }
}
