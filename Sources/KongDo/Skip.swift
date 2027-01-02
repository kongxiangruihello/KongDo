import SwiftUI
import AppKit

struct SkipRecord:Codable,Equatable {
    let date:Date
    let reason:String
    init(_ text:String,now:Date=Date()){
        date=now
        reason=text.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    var label:String {reason.isEmpty ? "已跳过":"已跳过 · "+reason}
}

extension Todo {
    var isPending:Bool {completed==nil && skipped==nil}
}

extension Archive {
    mutating func skipTask(_ id:UUID,_ reason:String,now:Date=Date()){
        guard let i=items.firstIndex(where:{$0.id==id}),!items[i].trashed,
              items[i].termID==nil,items[i].completed==nil else{return}
        if let old=items[i].skipped {
            items[i].skipped=SkipRecord(reason,now:old.date)
            return
        }
        advanceOccurrence(i,now:now)
        items[i].skipped=SkipRecord(reason,now:now)
    }
}

@MainActor private func promptSkip(_ title:String,_ subject:String,_ previous:SkipRecord?,save:@escaping (String)->Void){
    let alert=NSAlert()
    alert.messageText=previous==nil ? title:"修改跳过说明"
    alert.informativeText=subject
    let field=NSTextField(frame:NSRect(x:0,y:0,width:320,height:26))
    field.placeholderString="简短说明原因（选填）"
    field.stringValue=previous?.reason ?? ""
    field.usesSingleLineMode=true
    field.cell?.isScrollable=true
    alert.accessoryView=field
    alert.addButton(withTitle:previous==nil ? "确认":"保存")
    alert.addButton(withTitle:"取消").keyEquivalent="\u{1b}"
    alert.window.initialFirstResponder=field
    if alert.runModal() == .alertFirstButtonReturn {save(field.stringValue)}
}

struct TaskSkipActions:View {
    let store:Store
    let task:Todo
    var body:some View {
        if !task.trashed && task.termID==nil && task.completed==nil {
            let title=task.repeatingSchedule ? "跳过本次":"标记为未执行"
            Button(task.skipped==nil ? title+"…":"修改跳过说明…",systemImage:"forward.end"){
                promptSkip(title,task.title,task.skipped){text in
                    store.data.skipTask(task.id,text)
                }
            }
            if task.skipped != nil {
                Button("撤销跳过",systemImage:"arrow.uturn.backward"){
                    if let i=store.data.items.firstIndex(where:{$0.id==task.id}){
                        store.data.items[i].skipped=nil
                    }
                }
            }
        }
    }
}

struct HabitSkipActions:View {
    let store:Store
    let habit:Habit
    let day:Date
    private var key:Int {Habit.key(day)}
    private func change(_ record:SkipRecord?){
        guard var all=store.data.habits,let i=all.firstIndex(where:{$0.id==habit.id}),
              !all[i].archived,all[i].scheduled(day),day<=Date() else{return}
        var skips=all[i].skips ?? [:]
        skips[key]=record
        all[i].skips=skips.isEmpty ? nil:skips
        store.data.habits=all
    }
    var body:some View {
        if !habit.archived && habit.scheduled(day) && day<=Date(){
            let previous=habit.skips?[key]
            if let previous {
                Button("撤销跳过",systemImage:"arrow.uturn.backward"){change(nil)}
                Button("修改跳过说明…"){
                    promptSkip("",habit.name,previous){change(SkipRecord($0,now:previous.date))}
                }
            } else {
                Button("跳过当天…",systemImage:"forward.end"){
                    let stats=HabitStats(habit,store.book.history)
                    guard stats.count(day)==0,!stats.done(day) else {
                        let alert=NSAlert()
                        alert.messageText="当天已有进度或本期已达标"
                        alert.informativeText="请保留已有记录，或先核对打卡与专注记录。"
                        alert.runModal()
                        return
                    }
                    promptSkip("跳过当天",habit.name+" · "+day.formatted(date:.abbreviated,time:.omitted),nil){
                        change(SkipRecord($0))
                    }
                }.disabled(store.book.active?.habitID==habit.id)
            }
        }
    }
}
