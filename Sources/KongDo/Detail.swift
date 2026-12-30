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
            TaskMasthead(task:$item,toggle:{store.data.setCompleted([item.id],item.completed==nil)}).disabled(item.trashed)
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
        .sheet(isPresented:$manageBlocks){BlockManager(store:store,id:item.id)}
        .sheet(isPresented:$writeNote){NoteEditor(store:store,original:item)}
    }
    private var details:some View {
            Form {
                Section("备注"){
                    if !item.notes.isEmpty {
                        Text(item.formattedPreview).lineLimit(5).textSelection(.enabled)
                    }
                    Button(item.notes.isEmpty ? "写备注":"编辑富文本备注",systemImage:"textformat"){writeNote=true}
                }
                if item.completed==nil && item.termID==nil {
                    Section("时间规划"){
                        Button("管理时间块 · 已排 \(item.planned) 分钟"){manageBlocks=true}
                        Text("预计 \(item.estimateMinutes) 分钟 · 专注 "+clockText(store.data.actualSeconds(item.id))).font(.caption)
                    }
                }
                Section("归属与分类") {
                    Picker("专注分类",selection:$item.workArea){
                        Text("自动识别").tag(nil as String?)
                        ForEach(WorkArea.allCases){area in Text(area.rawValue).tag(Optional(area.rawValue))}
                    }
                    Picker("清单",selection:$item.list){
                        Text("收集箱").tag(nil as UUID?)
                        ForEach(store.data.groups.filter{!$0.isFolder}){group in Text(group.name).tag(Optional(group.id))}
                    }
                    if !store.data.objectives.isEmpty {
                        Picker("目标阶段",selection:$item.phase){
                            Text("未关联").tag(nil as UUID?)
                            ForEach(store.data.objectives){goal in
                                ForEach(goal.phases){phase in
                                    if !goal.archived || item.phase==phase.id {
                                        Text(goal.name+" · "+phase.title).tag(Optional(phase.id))
                                    }
                                }
                            }
                        }
                    }
                    Picker("优先级",selection:$item.priority){
                        Text("P1 · 高").tag(1)
                        Text("P2 · 中").tag(2)
                        Text("P3 · 低").tag(3)
                        Text("无").tag(4)
                    }
                    Picker("学术成果",selection:$item.outputKind){
                        Text("不计成果").tag(nil as String?)
                        ForEach(Todo.outputs,id:\.self){kind in Text(kind).tag(Optional(kind))}
                    }
                    TextField("标签",text:$item.labels,prompt:Text("空格或逗号分隔"))
                }
                Section("排期与提醒") {
                    Toggle("设置截止日期",isOn:Binding(get:{item.due != nil},set:{value in var updated=item;updated.due=value ? Date():nil;updated.timed=false;updated.lastWeekday=nil;updated.cycle=nil;updated.until=nil;updated.interval=nil;updated.lead=nil;updated.anchor=nil;item=updated}))
                    if let date=Binding($item.due) {
                        DatePicker("日期",selection:date,displayedComponents:.date).onChange(of:item.due){if item.anchor != nil {item.anchor=nil}}
                        Toggle("指定时间",isOn:$item.timed)
                        if item.timed {
                            DatePicker("截止时间",selection:date,displayedComponents:.hourAndMinute)
                            DatePicker("开始",selection:Binding(get:{item.blockStart ?? date.wrappedValue},set:{v in if v<date.wrappedValue {item.duration=max(1,Int((date.wrappedValue.timeIntervalSince(v)/60).rounded()))}}),in:...date.wrappedValue.addingTimeInterval(-60))
                            Text("时长 · \(item.minutes) 分钟").font(.caption).foregroundStyle(.secondary)
                        }
                        if item.completed==nil && item.termID==nil {ScheduleOptions(item:$item)}
                        if item.termID != nil {Text("课程按教学周独立排期，请在学术页调课。").font(.caption)}
                    }
                }
                if let later=item.laterDate,later>Date(){HStack{Label("稍后提醒 · "+later.formatted(),systemImage:"bell");Button("取消提醒"){item.later=nil}}}
                Section("子任务"){StepOutline(task:$item)}
            }.formStyle(.grouped).scrollContentBackground(.hidden).background(StudyPaper()).disabled(item.trashed)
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
        }.frame(width:460,height:620).onChange(of:current?.trashed){dismiss()}
    }
}
