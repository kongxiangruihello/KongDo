import Foundation

func planningChecks() throws {
    let c=Calendar.current
    let base=c.date(from:DateComponents(year:2026,month:1,day:30,hour:10))!
    let t=Todo.parse("下周三下午两点开会，提前一小时提醒",now:base)
    precondition(t.title=="开会" && t.lead==60 && t.timed)
    precondition(c.component(.weekday,from:t.due!)==4 && c.component(.hour,from:t.alertDate!)==13)
    let weekly=Todo.parse("每周五上午八点查阅新论文",now:base)
    precondition(weekly.title=="查阅新论文" && weekly.cycle == .weekly && c.component(.day,from:weekly.due!)==6)
    let item=Todo.parse("明天14:30备课，提前半小时提醒",now:base)
    precondition(item.title=="备课" && item.lead==30 && c.component(.minute,from:item.due!)==30)
    var m=Todo(title:"月末",due:item.due,steps:[StepItem(title:"对账",done:true)],cycle:.monthly)
    m.labels="教学"
    var a=Archive(items:[m,t])
    a.setCompleted([m.id,t.id],true)
    precondition(a.items.count==3 && a.items[1].alertDate==nil && !a.items[2].steps[0].done)
    precondition(c.component(.day,from:a.items[2].due!)==28)
    let feb=a.items[2].id
    a.setCompleted([feb],true)
    precondition(c.component(.day,from:a.items[3].due!)==31)
    let rule=Smart(name:"教学",tag:"教学",priority:4)
    precondition(a.items.filter{rule.accepts($0,now:base)}.count==1)
    let mon=Cycle.weekdays.following(base,anchor:base)!
    precondition(c.component(.weekday,from:mon)==2)
    let old=#"{"version":1,"groups":[],"items":[{"id":"F78ECF1B-9A87-429D-BC54-E6327D12C001","title":"旧任务","timed":false,"priority":2,"notes":"历史","labels":"","steps":[],"trashed":false}]}"#
    let loaded=try JSONDecoder().decode(Archive.self,from:Data(old.utf8)).validated()
    precondition(loaded.items.first?.priority==2 && loaded.items.first?.lead==nil && loaded.smart==nil)
    print("Legacy 1.0 data, Chinese date parsing, reminders, monthly anchor, weekdays, batch completion and smart rules passed")
}
