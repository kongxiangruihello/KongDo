import SwiftUI

struct PatternForm:View {
    @ObservedObject var store:Store
    let pattern:ProjectPattern
    let saving:Bool
    let folder:UUID?
    let opened:(UUID)->Void
    @Environment(\.dismiss) var dismiss
    @State private var name=""
    @State private var target=Date()
    @State private var alerts=false
    @State private var failure=""
    private var offset:Int {
        guard let start=pattern.firstDate else{return 0}
        return Civil.cal.dateComponents([.day],from:Civil.cal.startOfDay(for:start),to:Civil.cal.startOfDay(for:target)).day ?? 0
    }
    private var clean:String{name.trimmingCharacters(in:.whitespacesAndNewlines)}
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            Text(saving ? "保存为项目模板":"创建项目").font(.folio(24))
            TextField(saving ? "模板名称":"项目名称",text:$name).textFieldStyle(.roundedBorder)
            Text("\(pattern.goal.phases.count) 个阶段 · \(pattern.tasks.count) 项任务 · \(pattern.tasks.filter{$0.milestone==true}.count) 个里程碑")
            Text(pattern.goal.phases.map(\.title).joined(separator:"  →  ")).lineLimit(4).foregroundStyle(.secondary)
            if !saving,let first=pattern.firstDate {
                DatePicker("将最早日期移至",selection:$target,displayedComponents:.date)
                HStack{
                    Text("原日期 \(first.formatted(date:.abbreviated,time:.omitted)) · 平移 \(offset) 天")
                    Spacer()
                    Button("保留原日期"){target=first}
                }
                if let end=pattern.goal.deadline {
                    Text("新截止日期  "+Civil.plus(end,offset).formatted(date:.abbreviated,time:.omitted))
                }
                Toggle("保留原提醒设置",isOn:$alerts)
            }
            Text("保留项目说明、阶段、任务、子任务、里程碑、备注和内部依赖。重置完成进度，不复制附件、课表关联、历史和时间块。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if !failure.isEmpty {Text(failure).foregroundStyle(.red)}
            HStack{
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button(saving ? "保存模板":"创建项目"){apply()}.keyboardShortcut(.defaultAction).disabled(clean.isEmpty)
            }
        }.padding(24).frame(width:510)
        .onAppear{
            name=pattern.name
            if let first=pattern.firstDate {target=first}
        }
    }
    private func apply(){
        var data=store.data
        if saving {
            guard !data.patterns.contains(where:{$0.name.localizedCaseInsensitiveCompare(clean) == .orderedSame}) else{failure="已有同名模板，请更换名称。";return}
            var value=pattern;value.name=clean
            data.projectTemplates=data.patterns+[value]
            if store.commit(data){store.feedback("项目模板已保存");dismiss()}
        } else {
            let id=pattern.instantiate(in:&data,title:clean,offset:offset,folder:folder,alerts:alerts)
            guard (try? data.validated()) != nil else{failure="日期或任务数据无效，未创建项目。";return}
            if store.commit(data){opened(id);dismiss()}
        }
    }
}

struct ProjectTaskForm:View {
    @ObservedObject var store:Store
    @State var task:Todo
    @Environment(\.dismiss) var dismiss
    @State private var scheduled=true
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            Text(task.milestone==true ? "新建里程碑":"添加独立子任务").font(.folio(22))
            if let parent=store.data.items.first(where:{$0.id==task.projectParent}){
                Text("所属任务 · "+parent.title).lineLimit(2)
            }
            TextField("名称",text:$task.title).textFieldStyle(.roundedBorder)
            if task.milestone != true {Toggle("设置日期",isOn:$scheduled)}
            if scheduled {
                DatePicker("截止日期",selection:Binding(get:{task.due ?? Date()},set:{task.due=$0}),displayedComponents:.date)
                Picker("提醒",selection:$task.lead){
                    Text("不提醒").tag(nil as Int?)
                    Text("当天").tag(Optional(0))
                    Text("提前一天").tag(Optional(1440))
                    Text("提前一周").tag(Optional(10080))
                }
            }
            Picker("优先级",selection:$task.priority){
                Text("高").tag(1);Text("中").tag(2);Text("低").tag(3);Text("无").tag(4)
            }.pickerStyle(.segmented)
            Text("创建后点击任务名称，可继续设置具体时刻、重复规则和备注。").font(.caption).foregroundStyle(.secondary)
            HStack{
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("创建"){
                    var value=task
                    if !scheduled {value.due=nil;value.disableAlarms()}
                    var data=store.data
                    guard data.objectives.contains(where:{$0.phases.contains(where:{$0.id==value.phase})}) else{return}
                    data.items.insert(value,at:0)
                    if store.commit(data){dismiss()}
                }.keyboardShortcut(.defaultAction).disabled(task.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(22).frame(width:440)
    }
}
