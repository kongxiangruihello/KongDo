import SwiftUI

struct SmartEditor:View {
    @State var rule:Smart
    @ObservedObject var store:Store
    @Binding var filter:String
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            Label("智能清单",systemImage:"line.3.horizontal.decrease.circle").font(.title2.bold())
            Text("只显示同时满足下列条件的待办任务。").foregroundStyle(.secondary)
            Form {
                TextField("名称",text:$rule.name)
                Picker("日期",selection:$rule.period){
                    Text("不限").tag("all")
                    ForEach(navigation.filter{["today","week","tomorrow","late"].contains($0.0)},id:\.0){row in Text(row.1).tag(row.0)}
                }
                Picker("所属清单",selection:$rule.list){
                    Text("不限").tag(nil as UUID?)
                    ForEach(store.data.groups.filter{!$0.isFolder}){g in Text(g.name).tag(Optional(g.id))}
                }
                Picker("优先级",selection:$rule.priority){
                    Text("不限").tag(0)
                    ForEach(1...4,id:\.self){p in Text("P\(p)").tag(p)}
                }
                TextField("标签",text:$rule.tag,prompt:Text("一个标签，可留空"))
            }
            HStack {
                if store.data.smart?.contains(where:{$0.id==rule.id}) == true {
                    Button("删除智能清单",role:.destructive){store.data.smart?.removeAll{$0.id==rule.id};filter="today";dismiss()}
                }
                Spacer()
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Button("保存"){
                    rule.tag=rule.tag.trimmingCharacters(in:CharacterSet(charactersIn:" #"))
                    var rules=store.data.smart ?? []
                    if let i=rules.firstIndex(where:{$0.id==rule.id}) {rules[i]=rule} else {rules.append(rule)}
                    store.data.smart=rules
                    filter=rule.id.uuidString
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(rule.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width:400)
    }
}

struct ScheduleOptions:View {
    @Binding var item:Todo
    @ObservedObject var alerts=Alerts.shared
    var body:some View {
        Picker("重复",selection:$item.cycle){
            Text("不重复").tag(nil as Cycle?)
            ForEach(Cycle.allCases,id:\.self){type in Text(type.rawValue).tag(Optional(type))}
        }
        if item.cycle == .monthly {Toggle("每月最后一个工作日（周一至周五）",isOn:Binding(get:{item.lastWeekday==true},set:{item.lastWeekday=$0}))}
        if item.cycle != nil {
            Toggle("跳过已错过的周期",isOn:Binding(get:{item.skipMissed ?? false},set:{item.skipMissed=$0}))
            Stepper("每 \(item.interval ?? 1) 个周期",value:Binding(get:{item.interval ?? 1},set:{item.interval=$0}),in:1...99)
            Toggle("设置重复结束日期",isOn:Binding(get:{item.until != nil},set:{item.until=$0 ? Civil.plus(item.due ?? Date(),30):nil}))
            if let end=Binding($item.until){DatePicker("重复至",selection:end,displayedComponents:.date)}
        }
        Picker("提醒",selection:$item.lead){
            Text("关闭").tag(nil as Int?)
            Text(item.timed ? "到期时":String(format:"当天 %02d:00",Todo.wholeHour)).tag(Optional(0))
            ForEach([5,10,15,30,60,1440],id:\.self){n in Text(n==1440 ? "提前一天":"提前 \(n) 分钟").tag(Optional(n))}
        }
        if let date=item.alertDate {
            Label(date < Date() ? "提醒时间已过":date.formatted(),systemImage:"bell")
                .font(.caption).foregroundStyle(date<Date() ? Color.orange:.secondary)
        }
        if !alerts.issue.isEmpty {Text(alerts.issue).foregroundStyle(.orange)}
        if item.cycle != nil {Text(item.skipMissed==true ? "完成后从原排期向后找到尚未过期的一次。":"完成后按原定日期生成下一次，子任务重置为未完成。").font(.caption).foregroundStyle(.secondary)}
    }
}
extension Home {
    func matches(_ task:Todo,_ key:String,_ query:String)->Bool {
        if query.isEmpty,let rule=store.data.smart?.first(where:{$0.id.uuidString==key}) {return rule.accepts(task,now:now)}
        return task.matches(key,query,now:now)
    }
    func applyBatch(_ edit:(inout Archive,Set<UUID>)->Void){
        let ids=checked.intersection(filtered.map(\.id))
        guard !ids.isEmpty else{return}
        var next=store.data
        edit(&next,ids)
        guard next != store.data else{store.feedback("所选任务没有变化");return}
        if store.commit(next){checked.removeAll();store.feedback("已处理所选任务  ·  ⌥⌘Z 撤销")}
    }
    func bulk(_ mutate:(inout Todo)->Void) {
        applyBatch{data,ids in
            for i in data.items.indices where ids.contains(data.items[i].id){mutate(&data.items[i])}
        }
    }
    var batchBar:some View {
        HStack {
            Button(checked.count==filtered.count ? "取消全选":"全选"){checked=checked.count==filtered.count ? []:Set(filtered.map(\.id))}
            Text("已选 \(checked.count)").monospacedDigit()
            Spacer()
            Menu("批量操作"){
                if todayView {
                    Button("置顶"){bulk{$0.todayPin=Habit.key(now)}}
                    Button("取消置顶"){bulk{$0.todayPin=nil}}
                    Divider()
                }
                if filter=="trash" {
                    Button("恢复"){bulk{$0.trashed=false}}
                } else {
                    Button("标记完成"){applyBatch{data,ids in data.setCompleted(ids,true)}}
                    Button("改为待办"){applyBatch{data,ids in data.setCompleted(ids,false)}}
                    Menu("设置优先级"){
                        ForEach(1...4,id:\.self){p in Button("P\(p)"){bulk{$0.priority=p}}}
                    }
                    Menu("移动到"){
                        Button("收集箱"){bulk{$0.list=nil}}
                        ForEach(store.data.groups.filter{!$0.isFolder}){g in Button(g.name){bulk{$0.list=g.id}}}
                    }
                    Menu("调整排期"){
                        Button("移至今天"){bulk{$0.moveDay(0)}}
                        ForEach([1,3,7],id:\.self){n in
                            Button("顺延 \(n) 天"){bulk{t in
                                if t.due==nil {t.moveDay(n)} else {t.shiftPlan(n)}
                            }}
                        }
                    }
                    Button("移至明天"){bulk{$0.moveDay(1)}}
                    Button("移入回收站"){bulk{$0.trashed=true}}
                }
            }.fixedSize().disabled(checked.isEmpty)
        }.padding(9).background(.teal.opacity(0.09),in:RoundedRectangle(cornerRadius:9))
    }
}
extension Todo {
    mutating func moveDay(_ offset:Int){
        let c=Calendar.current
        let day=c.date(byAdding:.day,value:offset,to:Date()) ?? Date()
        let old=self
        let clock=due ?? day
        due=c.date(bySettingHour:c.component(.hour,from:clock),minute:c.component(.minute,from:clock),second:0,of:day)
        anchor=nil
        alignPlan(from:old)
    }
}
