import SwiftUI

struct StepOutline:View {
    @Binding var task:Todo
    @State private var text=""
    @State private var parent:UUID?
    @FocusState private var input:Bool
    var body:some View {
        ForEach(task.steps){part in
            HStack(spacing:6){
                Toggle("",isOn:Binding(get:{part.done},set:{task.checkStep(part.id,$0)})).labelsHidden().toggleStyle(.checkbox)
                TextField("步骤",text:Binding(get:{task.steps.first{$0.id==part.id}?.title ?? part.title},set:{title in
                    if let i=task.steps.firstIndex(where:{$0.id==part.id}) {task.steps[i].title=title}
                }),axis:.vertical).lineLimit(1...4).strikethrough(part.done)
                if part.level<4 {
                    Button{parent=part.id;input=true}label:{Image(systemName:"plus")}.help("添加下级步骤")
                }
                Button{if parent==part.id{parent=nil};task.removeStep(part.id)}label:{Image(systemName:"minus.circle")}.help("删除本项，下级步骤保留并上移")
            }.buttonStyle(.borderless).padding(.leading,CGFloat(part.level)*11)
        }
        if let p=task.steps.first(where:{$0.id==parent}) {
            HStack{
                Text("添加到「"+p.title+"」").font(.caption).lineLimit(1)
                Spacer()
                Button("返回顶层"){parent=nil}
            }
        }
        HStack{
            TextField("添加步骤后按回车",text:$text).focused($input).onSubmit(add)
            Button("添加"){add()}.disabled(text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        }
    }
    func add(){
        let value=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !value.isEmpty else{return}
        if let parent,task.steps.contains(where:{$0.id==parent}) {task.insertChild(parent,title:value)}
        else {task.steps.append(StepItem(title:value))}
        text="";input=true
    }
}

struct DossierLog:View {
    let task:Todo
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            Text("最近 50 条变更 · 连续输入合并记录").font(.caption).foregroundStyle(.secondary)
            if task.edits.isEmpty {
                ContentUnavailableView("暂无记录",systemImage:"clock.arrow.circlepath",description:Text("从本版开始记录任务变更。"))
            } else {
                ScrollView{
                    LazyVStack(alignment:.leading,spacing:14){
                        ForEach(task.edits){entry in
                            HStack(alignment:.top,spacing:9){
                                Circle().fill(Color.accentColor).frame(width:7,height:7).padding(.top,5)
                                VStack(alignment:.leading,spacing:4){
                                    Text(entry.date.formatted(date:.abbreviated,time:.standard)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                    Text(entry.summary).font(.headline)
                                    if !entry.detail.isEmpty {Text(entry.detail).textSelection(.enabled).foregroundStyle(.secondary)}
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }
                            Divider()
                        }
                    }
                }
            }
        }.padding(15)
    }
}
