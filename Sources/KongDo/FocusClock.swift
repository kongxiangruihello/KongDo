import SwiftUI
import UserNotifications
import Combine

enum ClockKind:String,Codable,CaseIterable {
    case tomato="番茄钟",up="正向计时",down="倒计时",short="短休息",long="长休息"
    var rest:Bool {self == .short || self == .long}
}
struct FocusRun:Codable,Equatable,Identifiable {
    var id=UUID()
    var kind:ClockKind
    var taskID:UUID?
    var habitID:UUID?
    var title:String
    var limit:Int
    var since:Date?
    var pieces:[DateInterval]=[]
    // Only rounds explicitly started for a count-based habit can award a check-in.
    var countsForHabit:Bool?
    var fullTomato:Bool {kind == .tomato && limit>0 && seconds>=Double(limit)-0.01}
    var seconds:Double {pieces.reduce(0){$0+$1.duration}}
    var deadline:Date? {
        guard let since,limit>0 else{return nil}
        return since.addingTimeInterval(max(0,Double(limit)-seconds))
    }
    func elapsed(_ now:Date)->Double {
        let live=since.map{max(0,now.timeIntervalSince($0))} ?? 0
        return min(seconds+live,limit>0 ? Double(limit):Double.greatestFiniteMagnitude)
    }
    func display(_ now:Date)->String {
        let n=elapsed(now)
        return clockText(limit==0 ? Int(n):Int(ceil(max(0,Double(limit)-n))))
    }
    mutating func pause(_ now:Date){
        guard let start=since else{return}
        let end=min(deadline ?? now,now)
        if end>start {pieces.append(DateInterval(start:start,end:end))}
        since=nil
    }
}
func clockText(_ value:Int)->String {
    value>=3600 ? String(format:"%02ld:%02ld:%02ld",value/3600,value/60%60,value%60):String(format:"%02ld:%02ld",value/60,value%60)
}
struct FocusBook:Codable,Equatable {
    var active:FocusRun?
    var history:[FocusRun]=[]
    var streak=0
    var next:ClockKind?
    var linked:UUID?
    mutating func finish(_ now:Date,save:Bool=true) {
        guard var run=active else{return}
        run.pause(now)
        active=nil
        next=nil
        if run.kind.rest {next = .tomato;return}
        guard save,run.seconds>=1 else{return}
        history.insert(run,at:0)
        if run.fullTomato {
            streak=(streak+1)%4
            next=streak==0 ? .long:.short
        }
    }
    func daily()->[Date:Double] {
        var result=[Date:Double]()
        for run in history {
            for interval in run.pieces {
                var start=interval.start
                while start<interval.end {
                    let day=Civil.cal.startOfDay(for:start)
                    let end=min(interval.end,Civil.plus(day,1))
                    guard end>start else{break}
                    result[day,default:0]+=end.timeIntervalSince(start)
                    start=end
                }
            }
        }
        return result
    }
}

@MainActor extension Store {
    var book:FocusBook {data.focus ?? FocusBook()}
    func startClock(_ kind:ClockKind,_ minutes:Int,_ id:UUID?){
        guard dataBaseReady,book.active==nil else{return}
        let t=data.items.first{$0.id==id && !$0.trashed && $0.completed==nil}
        var value=book
        let habit=data.habits?.first{$0.id==id && t==nil && $0.availableForFocus(Date())}
        if !kind.rest {value.linked=t?.id ?? habit?.id}
        value.next=nil
        value.active=FocusRun(kind:kind,taskID:kind.rest ? nil:t?.id,habitID:kind.rest ? nil:habit?.id,title:kind.rest ? kind.rawValue:(habit?.name ?? t?.title ?? "自由专注"),limit:kind == .up ? 0:min(720,max(1,minutes))*60,since:Date())
        if kind == .tomato,habit?.countsRounds==true {value.active?.countsForHabit=true}
        data.focus=value
    }
    var dataBaseReady:Bool {database != nil}
    func toggleClock(){
        guard var run=book.active else{return}
        let now=Date()
        if let end=run.deadline,end<=now {finishClock();return}
        if run.since==nil {run.since=now} else {run.pause(now)}
        data.focus?.active=run
    }
    func finishClock(save:Bool=true){
        guard book.active != nil else{return}
        data.focus?.finish(Date(),save:save)
    }
    func reconcileClock(){
        guard let end=data.focus?.active?.deadline,end<=Date() else{return}
        finishClock()
        if NSApp.isActive && !UserDefaults.standard.bool(forKey:"quietFocus") {NSSound.beep()}
    }
    func scheduleClock(){
        let key="KongDo.Focus"
        focusNotice?.cancel()
        let center=UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers:[key])
        guard let run=data.focus?.active,let end=run.deadline,end>Date() else{return}
        focusNotice=Task {
            do {
                guard try await center.requestAuthorization(options:[.alert,.sound]) else{return}
                try Task.checkCancellation()
                let seconds=end.timeIntervalSinceNow
                guard seconds>0 else{return}
                let content=UNMutableNotificationContent()
                content.title=run.kind.rawValue+"结束"
                content.body=run.kind.rest ? "休息结束，可以开始下一轮。":"本次专注已结束，请适当休息。"
                if !UserDefaults.standard.bool(forKey:"quietFocus"){content.sound = .default}
                let trigger=UNTimeIntervalNotificationTrigger(timeInterval:max(1,seconds),repeats:false)
                try await center.add(UNNotificationRequest(identifier:key,content:content,trigger:trigger))
            } catch is CancellationError {} catch {message=error.localizedDescription}
        }
    }
    func installClock(){
        guard database != nil,focusTimer==nil else{return}
        reconcileClock()
        scheduleClock()
        focusTimer=Timer.publish(every:1,on:.main,in:.common).autoconnect().sink{[weak self] _ in self?.reconcileClock()}
    }
}

func checkFocus() throws {
    let midnight=Civil.cal.startOfDay(for:Date())
    var run=FocusRun(kind:.tomato,title:"备课",limit:120,since:midnight.addingTimeInterval(-60))
    run.pause(midnight)
    precondition(run.seconds==60 && run.display(midnight.addingTimeInterval(300))=="01:00")
    run.since=midnight.addingTimeInterval(300)
    var book=FocusBook(active:run)
    book.finish(midnight.addingTimeInterval(900))
    precondition(book.daily()[midnight]==60 && book.history.first?.seconds==120 && book.next == .short)
    for _ in 0..<3 {book.active=run;book.finish(midnight.addingTimeInterval(900))}
    precondition(book.next == .long && book.history.count==4)
    var partial=FocusBook(active:FocusRun(kind:.tomato,title:"测试",limit:3600,since:midnight))
    let tick=midnight.addingTimeInterval(180)
    let live=FocusToday(partial,tick)
    precondition(live.label(partial.active,tick)=="今日专注：0 个番茄 · 3分钟")
    partial.finish(tick)
    let early=FocusToday(partial,tick)
    precondition(early.count==0 && early.seconds==180)
    let totals=FocusToday(book,midnight.addingTimeInterval(1000))
    precondition(totals.count==4 && totals.seconds==240 && minuteDial(3600)=="60:00" && minuteDial(3599)=="59:59")
    book.active=FocusRun(kind:.long,title:"休息",limit:60,since:midnight)
    book.finish(midnight.addingTimeInterval(90))
    precondition(book.next == .tomato && book.history.count==4)
    book.active=FocusRun(kind:.up,title:"写作",limit:0,since:midnight)
    precondition(book.active?.display(midnight.addingTimeInterval(3661))=="01:01:01")
    let saved=Archive(focus:book)
    let copy=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(saved)).validated()
    precondition(copy==saved)
    book.finish(Date(),save:false)
    precondition(book.history.count==4)
    print("Focus checks passed: pause, midnight split, deadline cap, breaks, count up, discard and persistence")
}

func minuteDial(_ seconds:Int)->String {String(format:"%02ld:%02ld",seconds/60,seconds%60)}

struct FocusToday {
    let first:Date,end:Date
    var count=0
    var seconds=0.0
    init(_ book:FocusBook,_ now:Date){
        first=Civil.cal.startOfDay(for:now)
        end=Civil.plus(first,1)
        for r in book.history where !r.kind.rest {
            if r.fullTomato,let d=r.pieces.last?.end,d>=first,d<end {count+=1}
            seconds+=saved(r,end)
        }
    }
    func saved(_ r:FocusRun,_ now:Date)->Double {
        var total=0.0
        for p in r.pieces {total+=max(0,min(now,end,p.end).timeIntervalSince(max(first,p.start)))}
        return total
    }
    func label(_ r:FocusRun?,_ now:Date)->String {
        var total=seconds
        if let r,!r.kind.rest {
            total+=saved(r,now)
            if let start=r.since {total+=max(0,min(now,end,r.deadline ?? now).timeIntervalSince(max(start,first)))}
        }
        let m=Int(total)/60
        let duration=m>=60 ? "\(m/60)小时\(m%60)分钟":"\(m)分钟"
        return "今日专注：\(count) 个番茄 · "+duration
    }
}
