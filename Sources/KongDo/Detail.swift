import SwiftUI

struct GroupEditor:View {
    @State var group:Grouping
    @ObservedObject var store:Store
    @Binding var filter:String
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            Text(group.isFolder ? "文件夹":"清单").font(.title2.bold())
            TextField("名称",text:$group.name)
            if !group.isFolder {
                HStack {
                    ForEach(tones.indices,id:\.self){i in
                        Button{group.tone=i}label:{
                            Circle().fill(tones[i]).frame(width:24,height:24)
                                .overlay{if group.tone==i {Image(systemName:"checkmark").foregroundStyle(.white)}}
                        }.buttonStyle(.plain)
                    }
                }
                Picker("文件夹",selection:$group.folder){
                    Text("无").tag(nil as UUID?)
                    ForEach(store.data.groups.filter(\.isFolder)){g in Text(g.name).tag(Optional(g.id))}
                }
            }
            HStack {
                if store.data.groups.contains(where:{$0.id==group.id}){
                    Button(group.isFolder ? "解散文件夹":"删除并将任务移入收集箱",role:.destructive){
                        store.data.remove(group);filter="inbox";dismiss()
                    }
                }
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){
                    if let i=store.data.groups.firstIndex(where:{$0.id==group.id}) {store.data.groups[i]=group}
                    else {store.data.groups.append(group)}
                    if !group.isFolder {filter=group.id.uuidString}
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(group.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width:390)
    }
}

struct Inspector:View {
    @Binding var item:Todo
    @ObservedObject var store:Store
    let erase:()->Void
    @State private var page=0
    @State private var writeNote=false
    @State var savedTemplate=false
    @State private var manageBlocks=false
    var body:some View {
        VStack(spacing:0){
            if let skip=item.skipped {
                Text(skip.label).foregroundStyle(.orange).textSelection(.enabled)
            }
            TaskMasthead(task:$item,toggle:{store.data.setCompleted([item.id],item.completed==nil)}).disabled(item.trashed)
            if !item.trashed,let g=store.data.owner(of:item){
                TaskProjectStrip(store:store,row:item,project:g)
            }
            ScheduleButton(item:$item).padding(.horizontal,14).padding(.top,10).disabled(item.trashed)
            Picker("详情页",selection:$page){
                Text("详情").tag(0)
                Text("资料").tag(1)
                Text("关联").tag(2)
                Text("历史").tag(3)
            }.labelsHidden().pickerStyle(.segmented).padding(10)
            Divider()
            Group{
                switch page {
                case 1:TaskMaterials(task:$item,store:store)
                case 2:TaskRelations(task:item,store:store)
                case 3:DossierLog(task:item)
                default:details
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
            Divider()
            footer
        }.frame(minWidth:290)
        .onAppear{projectExpanded=item.phase != nil || item.outputKind != nil}
        .sheet(isPresented:$manageBlocks){BlockManager(store:store,id:item.id)}
        .sheet(isPresented:$writeNote){NoteEditor(store:store,original:item)}
    }
    private var details:some View {
            Form {
                Section("任务设置"){
                    Picker("清单",selection:$item.list){
                        Text("收集箱").tag(nil as UUID?)
                        ForEach(store.data.groups.filter{!$0.isFolder}){group in Text(group.name).tag(Optional(group.id))}
                    }
                    Picker("优先级",selection:$item.priority){
                        Text("P1 · 高").tag(1)
                        Text("P2 · 中").tag(2)
                        Text("P3 · 低").tag(3)
                        Text("无").tag(4)
                    }
                    TextField("标签",text:$item.labels,prompt:Text("空格或逗号分隔"))
                }
                if let later=item.laterDate,later>Date(){HStack{Label("稍后提醒 · "+later.formatted(),systemImage:"bell");Button("取消提醒"){item.later=nil}}}
                Section("子任务"){StepOutline(task:$item)}
                Section("备注"){
                    if !item.notes.isEmpty {
                        Text(item.formattedPreview).lineLimit(5).textSelection(.enabled)
                    }
                    TaskNotebook(store:store,task:item)
                    Button(item.notes.isEmpty ? "写备注":"编辑富文本备注",systemImage:"textformat"){writeNote=true}
                }
                if item.isPending && item.termID==nil {
                    Section("时间规划"){
                        Button("管理时间块 · 已排 \(item.planned) 分钟"){manageBlocks=true}
                        Text("预计 \(item.estimateMinutes) 分钟 · 专注 "+clockText(store.data.actualSeconds(item.id))).font(.caption)
                    }
                }
                Section{
                    DisclosureGroup("项目与成果",isExpanded:$projectExpanded){
                        projectFields
                    }
                    DisclosureGroup("专注分类"){
                    Picker("专注分类",selection:$item.workArea){
                        Text("自动识别").tag(nil as String?)
                        ForEach(WorkArea.allCases){area in Text(area.rawValue).tag(Optional(area.rawValue))}
                    }
                    }
                }
            }.formStyle(.grouped).scrollContentBackground(.hidden).background(StudyPaper()).disabled(item.trashed)
    }
    @State private var projectExpanded=false
    @ViewBuilder private var projectFields:some View {
                    if !store.data.objectives.isEmpty {
                        Picker("项目阶段",selection:$item.phase){
                            Text("未关联").tag(nil as UUID?)
                            ForEach(store.data.objectives){goal in
                                ForEach(goal.phases){phase in
                                    if !goal.archived || item.phase==phase.id {
                                        Text(goal.name+" · "+goal.phaseName(phase)).tag(Optional(phase.id))
                                    }
                                }
                            }
                        }
                    }
                    if item.phase != nil {
                        Toggle("项目里程碑",isOn:Binding(get:{item.milestone==true},set:{item.milestone=$0}))
                        if let parent=store.data.items.first(where:{$0.id==item.projectParent && $0.phase==item.phase && !$0.trashed}){
                            HStack{
                                Text("上级任务 · "+parent.title).lineLimit(1)
                                Button("独立为主任务"){item.projectParent=nil}
                            }
                        }
                    }
                    Picker("成果类型",selection:$item.outputKind){
                        Text("不计成果").tag(nil as String?)
                        ForEach(Todo.outputs,id:\.self){kind in Text(kind).tag(Optional(kind))}
                    }
    }
    private var footer:some View {
            HStack {
                if !item.trashed {Button(savedTemplate ? "已保存":"存为模板"){let copy=item.asTemplate();store.data.school.templates.append(copy);savedTemplate=true}.disabled(savedTemplate)}
                if item.trashed {Button("永久删除",role:.destructive,action:erase)}
                Spacer()
                Button(item.trashed ? "恢复任务":"移入回收站"){item.trashed.toggle()}
            }.padding()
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
        }.frame(width:460,height:620).onChange(of:store.module){dismiss()}.onChange(of:store.searchTarget){if store.searchTarget != nil {dismiss()}}.onChange(of:current?.trashed){dismiss()}
    }
}
