import Foundation
import EventKit

extension Exchange {
    static func event(_ title:String,_ notes:String,_ start:Date,_ end:Date?,_ all:Bool)->Todo {
        var t=Todo(title:title,due:start,notes:notes)
        if !all {
            let length=end.map{max(1,Int(($0.timeIntervalSince(start)/60).rounded()))} ?? 30
            t.schedule(start,minutes:length)
        }
        return t
    }
    static func parseICS(_ text:String)->Batch {
        let lines=text.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\n ",with:"").replacingOccurrences(of:"\n\t",with:"").components(separatedBy:"\n")
        var batch=Batch(),inside=false,alarm=false
        var fields=[String:String](),zones=[String:TimeZone]()
        let utc=formatter("yyyyMMdd'T'HHmmss'Z'",TimeZone(secondsFromGMT:0)!)
        let local=formatter("yyyyMMdd'T'HHmmss")
        let day=formatter("yyyyMMdd")
        func date(_ name:String)->Date? {
            guard let value=fields[name] else{return nil}
            if value.count==8{return day.date(from:value)}
            if value.hasSuffix("Z"){return utc.date(from:value)}
            local.timeZone=zones[name] ?? .current
            return local.date(from:value)
        }
        func decode(_ s:String)->String {
            var result="",slash=false
            for c in s {
                if slash {result.append(c=="n" || c=="N" ? "\n":c);slash=false}
                else if c=="\\" {slash=true}
                else {result.append(c)}
            }
            return result
        }
        for line in lines {
            if line=="BEGIN:VEVENT" || line=="BEGIN:VTODO" {inside=true;fields=[:];zones=[:];alarm=false;continue}
            guard inside else{continue}
            if line=="BEGIN:VALARM" {alarm=true;continue}
            if line=="END:VALARM" {alarm=false;continue}
            if alarm {continue}
            if line=="END:VEVENT" || line=="END:VTODO" {
                inside=false
                guard fields["STATUS"] != "CANCELLED",let title=fields["SUMMARY"],!title.isEmpty else{batch.warnings+=1;continue}
                let note=decode([fields["DESCRIPTION"],fields["LOCATION"]].compactMap{$0}.joined(separator:"\n"))
                let all=(fields["DTSTART"] ?? fields["DUE"])?.count==8
                var t=Todo(title:decode(title),notes:note)
                if line=="END:VTODO" {
                    t.due=date("DUE") ?? date("DTSTART");t.timed=t.due != nil && !all
                    if fields["STATUS"]=="COMPLETED"{t.completed=date("COMPLETED") ?? Date()}
                } else if let start=date("DTSTART") {
                    let end=date("DTEND")
                    t=event(decode(title),note,start,end,all)
                    if all,let end,end>Civil.plus(start,1){batch.warnings+=1}
                } else {batch.warnings+=1;continue}
                if fields["RRULE"] != nil || fields["DURATION"] != nil {batch.warnings+=1}
                batch.rows.append(Incoming(task:t))
                continue
            }
            guard let colon=line.firstIndex(of:":") else{continue}
            let keys=line[..<colon].split(separator:";")
            guard let key=keys.first?.uppercased() else{continue}
            fields[key]=String(line[line.index(after:colon)...])
            if let z=keys.first(where:{$0.hasPrefix("TZID=")}) {zones[key]=TimeZone(identifier:String(z.dropFirst(5)))}
        }
        return batch
    }
    static func ics(_ data:Archive)->String {
        let utc=formatter("yyyyMMdd'T'HHmmss'Z'",TimeZone(secondsFromGMT:0)!)
        let day=formatter("yyyyMMdd")
        let stamp=utc.string(from:Date())
        func escape(_ s:String)->String {
            s.replacingOccurrences(of:"\\",with:"\\\\").replacingOccurrences(of:"\r",with:"").replacingOccurrences(of:"\n",with:"\\n").replacingOccurrences(of:",",with:"\\,").replacingOccurrences(of:";",with:"\\;")
        }
        func fold(_ s:String)->String {
            var line="",size=0
            for scalar in s.unicodeScalars {
                let str=String(scalar)
                if size+str.utf8.count>75 {line+="\r\n ";size=1}
                line+=str;size+=str.utf8.count
            }
            return line
        }
        var lines=["BEGIN:VCALENDAR","VERSION:2.0","PRODID:-//KongDo//Mac//ZH"]
        for t in data.items where !t.trashed && t.completed==nil {
            guard let due=t.due,let start=t.blockStart else{continue}
            lines+=["BEGIN:VEVENT","UID:"+t.id.uuidString+"@kongdo","DTSTAMP:"+stamp,"SUMMARY:"+escape(t.title),"DESCRIPTION:"+escape(t.notes)]
            if t.timed {lines+=["DTSTART:"+utc.string(from:start),"DTEND:"+utc.string(from:due)]}
            else {lines+=["DTSTART;VALUE=DATE:"+day.string(from:start),"DTEND;VALUE=DATE:"+day.string(from:Civil.plus(start,1))]}
            lines.append("END:VEVENT")
        }
        return (lines+["END:VCALENDAR",""]).map(fold).joined(separator:"\r\n")
    }
}

@MainActor final class AppleBridge {
    static let shared=AppleBridge()
    private let store=EKEventStore()
    func read(_ reminders:Bool,from:Date,to:Date) async throws ->Batch {
        var batch=Batch()
        if reminders {
            guard try await store.requestFullAccessToReminders() else{throw Failure("请在系统设置中允许访问提醒事项。")}
            let predicate=store.predicateForReminders(in:nil)
            let results:[EKReminder]=try await withCheckedThrowingContinuation{continuation in
                _=store.fetchReminders(matching:predicate){items in
                    if let items {continuation.resume(returning:items)}
                    else {continuation.resume(throwing:Failure("未能读取提醒事项"))}
                }
            }
            for r in results where !r.isCompleted {
                let due=r.dueDateComponents
                let t=Todo(title:r.title ?? "提醒事项",due:due.flatMap{($0.calendar ?? Civil.cal).date(from:$0)},timed:due?.hour != nil,priority:r.priority==0 ? 4:r.priority<=4 ? 1:r.priority==5 ? 2:3,notes:r.notes ?? "")
                batch.rows.append(Incoming(task:t,list:r.calendar.title))
                if r.hasRecurrenceRules || r.hasAlarms {batch.warnings+=1}
            }
        } else {
            guard try await store.requestFullAccessToEvents() else{throw Failure("请在系统设置中允许访问日历。")}
            let query=store.predicateForEvents(withStart:Civil.cal.startOfDay(for:from),end:Civil.plus(Civil.cal.startOfDay(for:to),1),calendars:nil)
            for event in store.events(matching:query) where event.status != .canceled {
                let note=[event.notes,event.location].compactMap{$0}.joined(separator:"\n")
                let task=Exchange.event(event.title ?? "日程",note,event.startDate,event.endDate,event.isAllDay)
                batch.rows.append(Incoming(task:task,list:event.calendar.title))
                if event.isAllDay && event.endDate>Civil.plus(event.startDate,1){batch.warnings+=1}
            }
        }
        return batch
    }
}
