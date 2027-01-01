import SwiftUI

extension Todo {
    static func monthEnd(_ date:Date,offset:Int)->Date? {
        let c=Civil.cal
        guard let first=c.dateInterval(of:.month,for:date)?.start,
              let next=c.date(byAdding:.month,value:offset+1,to:first) else{return nil}
        var last=Civil.plus(next,-1)
        while !(2...6).contains(c.component(.weekday,from:last)) {last=Civil.plus(last,-1)}
        return c.date(bySettingHour:c.component(.hour,from:date),minute:c.component(.minute,from:date),second:0,of:last)
    }
    static func capture(_ raw:String,groups:[Grouping],defaultList:UUID?=nil,now:Date=Date())->Todo {
        let line=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if line.hasPrefix("\\"){return parse(line,now:now)}
        var list:UUID?,priority=4,tags=[String](),words=[String]()
        for part in line.split(whereSeparator:{$0.isWhitespace}) {
            let token=String(part),value=String(part.dropFirst())
            if token.hasPrefix("#"),!value.isEmpty {tags.append(value)}
            else if token.hasPrefix("@"),list==nil, !value.isEmpty {
                let found=groups.filter{!$0.isFolder && $0.name==value}
                if found.count==1 {list=found[0].id} else {words.append(token)}
            } else if let level=["!1":1,"!2":2,"!3":3,"!4":4,"高优先级":1,"中优先级":2,"低优先级":3][token] {priority=level}
            else {words.append(token)}
        }
        var task=parse(words.joined(separator:" "),now:now)
        task.list=list ?? defaultList;task.labels=tags.joined(separator:" ");task.priority=priority
        return task
    }
    func preview(_ groups:[Grouping])->String {
        var parts=[groups.first(where:{$0.id==list})?.name ?? "收集箱"]
        if priority<4 {parts.append(["","高优先级","中优先级","低优先级"][priority])}
        parts+=tags.map{"#"+$0}
        if !scheduleText.isEmpty {parts.append(scheduleText)}
        return parts.joined(separator:"  ·  ")
    }
    var laterDate:Date? {completed==nil && !trashed ? later:nil}
}

@MainActor extension Store {
    func adjustTask(_ id:UUID,_ change:(inout Todo)->Void){
        var updated=data
        guard let i=updated.items.firstIndex(where:{$0.id==id && !$0.trashed && $0.completed==nil}) else{return}
        change(&updated.items[i])
        commit(updated)
    }
}

struct LaterActions:View {
    @ObservedObject var store:Store
    let item:Todo
    var body:some View {
        Menu("稍后提醒"){
            if let later=item.later,later>Date(){
                Text(later.formatted())
                Button("取消稍后提醒"){store.adjustTask(item.id){$0.later=nil}}
            }
            Button("指定时间…"){AlarmPanel.shared.show(store,item.id)}
            ForEach([10,30,60,120],id:\.self){n in
                Button("\(n) 分钟后"){store.adjustTask(item.id){$0.snooze(Date().addingTimeInterval(Double(n)*60))}}
            }
        }
        Menu("延期"){
            ForEach([1,3,7],id:\.self){n in
                Button("顺延 \(n) 天"){store.adjustTask(item.id){t in
                    if let reason=t.replan(.shift(n),now:Date()){store.feedback(reason)}
                }}
            }
        }
    }
}

func captureChecks()throws{
    let list=Grouping(name:"科研")
    let c=Civil.cal
    let day=c.date(from:DateComponents(year:2027,month:1,day:4,hour:9))!
    let task=Todo.capture("隔周星期三下午两点 核对引文 @科研 #书稿 !1",groups:[list],now:day)
    precondition(task.list==list.id && task.tags==["书稿"] && task.title=="核对引文" && task.priority==1)
    precondition(task.interval==2 && task.cycle == .weekly && c.component(.weekday,from:task.due!)==4)
    precondition(task.subsequent(task.due!)==Civil.plus(task.due!,14))
    var end=Todo.capture("每月最后一个工作日下午四点 交稿",groups:[],now:day)
    precondition(end.title=="交稿" && c.component(.day,from:end.due!)==29 && c.component(.hour,from:end.due!)==16)
    precondition(c.component(.day,from:end.subsequent(end.due!)!)==26)
    precondition(Todo.capture("校对 @待建",groups:[]).title=="校对 @待建")
    precondition(Todo.capture("\\明天 #材料",groups:[]).title=="明天 #材料")
    end.later=day
    var data=Archive(items:[end])
    data.setCompleted([end.id],true,now:day)
    precondition(data.items.count==2 && data.items.allSatisfy{$0.laterDate==nil})
    let restored=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(data)).validated()
    precondition(restored==data)
    print("Capture checks passed: tags, lists, priority, fortnightly, last weekday, snooze and storage")
}

struct QuickEntry:View {
    @ObservedObject var store:Store
    @State private var text=""
    @State private var status=""
    @AppStorage("continuousEntry") private var keep=false
    @FocusState private var focus:Bool
    private func close(){
        text="";status="";QuickPanel.shared.panel?.orderOut(nil)
    }
    private func submit(_ tasks:[Todo]){
        guard !tasks.isEmpty,!tasks.contains(where:{$0.title.isEmpty}) else{return}
        var next=store.data
        next.items.insert(contentsOf:tasks,at:0)
        guard store.commit(next) else{status=store.message ?? "保存失败，输入已保留";return}
        if keep {text="";status="已添加 \(tasks.count) 项";focus=true}
        else {close()}
    }
    var body:some View {
        let lines=text.split(whereSeparator:{$0.isNewline}).map{String($0).trimmingCharacters(in:.whitespaces)}.filter{!$0.isEmpty}
        let tasks=lines.prefix(101).map{Todo.capture($0,groups:store.data.groups)}
        let invalid=tasks.contains{$0.title.isEmpty}
        return VStack(alignment:.leading,spacing:12){
            HStack{
                Text("随手记").font(.folio(23))
                Spacer()
                Text("每行一项  ·  ⌘↩ 保存").font(.callout).foregroundStyle(.secondary)
            }
            TextEditor(text:$text).focused($focus).font(.body).scrollContentBackground(.hidden)
                .padding(8).frame(height:94).background(Color(nsColor:.textBackgroundColor),in:RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).stroke(Color.accentColor.opacity(0.35)))
            Text("示例　隔周星期三下午两点 核对引文 @科研 #书稿 !1").font(.caption).foregroundStyle(.secondary)
            ScrollView{
                LazyVStack(alignment:.leading,spacing:7){
                    ForEach(tasks.indices,id:\.self){i in
                        let t=tasks[i]
                        Text(t.title.isEmpty ? "请填写任务名称":t.title).fontWeight(.medium)
                        Text(t.preview(store.data.groups)).font(.caption).foregroundStyle(.secondary)
                        Divider()
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
            HStack{
                Toggle("连续添加",isOn:$keep)
                Text(lines.count>100 ? "每次最多 100 项":status).font(.caption).lineLimit(2)
                Spacer()
                Button("取消"){close()}.keyboardShortcut(.cancelAction)
                Button("添加 \(lines.count) 项"){submit(tasks)}.keyboardShortcut(.return,modifiers:.command)
                    .buttonStyle(.borderedProminent).disabled(invalid || tasks.isEmpty || lines.count>100)
            }
        }.padding(20).frame(width:580,height:398).background(StudyPaper())
        .onAppear{focus=true}
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("KongDoFocus"))){_ in focus=true}
    }
}
