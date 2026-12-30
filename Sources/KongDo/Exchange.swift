import Foundation

struct Incoming:Identifiable {
    var task:Todo
    var list=""
    var id:UUID {task.id}
    var fingerprint:String {
        [task.title.trimmingCharacters(in:.whitespacesAndNewlines),list,task.due.map{task.timed ? String(Int($0.timeIntervalSince1970/60)):String(Habit.key($0))} ?? ""].joined(separator:"\u{1f}")
    }
}
struct Batch:Identifiable {
    var id=UUID()
    var rows:[Incoming]=[]
    var warnings=0
    var duplicates=0
    func unique(_ data:Archive)->Batch {
        var seen=Set(Exchange.rows(data).map(\.fingerprint))
        var b=self
        b.rows=rows.filter{seen.insert($0.fingerprint).inserted}
        b.duplicates+=rows.count-b.rows.count
        return b
    }
    func merged(_ data:Archive)->Archive {
        var result=data
        var ids=[String:UUID]()
        for g in data.groups where !g.isFolder {ids[g.name]=g.id}
        for row in unique(data).rows {
            var t=row.task
            if !row.list.isEmpty {
                if ids[row.list]==nil {
                    let g=Grouping(name:row.list,tone:ids.count%tones.count)
                    result.groups.append(g);ids[row.list]=g.id
                }
                t.list=ids[row.list]
            }
            result.items.append(t)
        }
        return result
    }
}
enum Exchange {
    static func rows(_ data:Archive)->[Incoming]{
        let names=Dictionary(uniqueKeysWithValues:data.groups.map{($0.id,$0.name)})
        return data.items.filter{!$0.trashed}.map{Incoming(task:$0,list:$0.list.flatMap{names[$0]} ?? "")}
    }
    static func formatter(_ format:String,_ zone:TimeZone = .current)->DateFormatter {
        let f=DateFormatter()
        f.locale=Locale(identifier:"en_US_POSIX");f.calendar=Civil.cal;f.timeZone=zone;f.dateFormat=format
        return f
    }
    static func table(_ data:Archive)->[[String]] {
        let stamp=ISO8601DateFormatter(),day=formatter("yyyy-MM-dd")
        return [["Title","List Name","Tags","Content","Due Date","Is All Day","Priority","Status","Completed Time"]]+rows(data).map{r in
            let t=r.task
            let due=t.due.map{t.timed ? stamp.string(from:$0):day.string(from:$0)} ?? ""
            let done=t.completed.map{stamp.string(from:$0)} ?? ""
            return [t.title,r.list,t.labels,t.notes,due,t.timed ? "false":"true","P\(t.priority)",t.completed==nil ? "0":"2",done]
        }
    }
    static func csv(_ data:Archive)->String {
        "\u{feff}"+table(data).map{row in row.map{value in
            let s=value.drop(while:{$0.isWhitespace}).first.map{"=+-@".contains($0)} == true ? "'"+value:value
            return "\""+s.replacingOccurrences(of:"\"",with:"\"\"")+"\""
        }.joined(separator:",")}.joined(separator:"\r\n")
    }
    static func parseCSV(_ raw:String)throws->Batch {
        let input=raw.replacingOccurrences(of:"\u{feff}",with:"").replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n")
        var grid=[[String]](),row=[String](),cell="",quoted=false
        var iterator=(input+"\n").makeIterator()
        while let ch=iterator.next(){
            if ch=="\"" {
                if quoted {
                    var peek=iterator
                    if peek.next()=="\"" {cell.append(ch);iterator=peek}else{quoted=false}
                } else if cell.isEmpty {quoted=true} else {cell.append(ch)}
            } else if !quoted && (ch=="," || ch=="\n") {
                row.append(cell);cell=""
                if ch=="\n" {grid.append(row);row=[]}
            } else {cell.append(ch)}
        }
        guard !quoted else {throw Failure("CSV 引号不完整")}
        let titles=["title","标题","任务名称"]
        func clean(_ s:String)->String{s.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()}
        guard let start=grid.firstIndex(where:{r in r.contains{titles.contains(clean($0))}}) else{throw Failure("未找到 Title 或标题列")}
        let header=grid[start].map(clean)
        var batch=Batch()
        let formats=["yyyy-MM-dd'T'HH:mm:ss.SSSZ","yyyy-MM-dd'T'HH:mm:ssZ","yyyy-MM-dd HH:mm:ssZ","yyyy-MM-dd HH:mm:ss","yyyy-MM-dd HH:mm","yyyy-MM-dd"].map{formatter($0)}
        func parse(_ s:String)->Date? {
            if s.isEmpty{return nil}
            for f in formats {if let d=f.date(from:s){return d}}
            return nil
        }
        for r in grid.dropFirst(start+1) {
            func get(_ names:String...)->String {
                guard let i=header.firstIndex(where:{names.contains($0)}),i<r.count else{return ""}
                return r[i]
            }
            let title=get("title","标题","任务名称")
            let status=clean(get("status","状态"))
            guard !clean(title).isEmpty,!["-1","deleted","abandoned"].contains(status) else{continue}
            var t=Todo(title:title)
            t.notes=get("content","notes","备注");t.labels=get("tags","标签")
            let p=clean(get("priority","优先级"))
            t.priority=["5":1,"3":2,"1":3,"p1":1,"p2":2,"p3":3,"高":1,"中":2,"低":3][p] ?? 4
            let end=get("due date","截止日期","截止时间")
            let rawDate=end.isEmpty ? get("start date","开始日期"):end
            t.due=parse(rawDate)
            t.timed=t.due != nil && rawDate.count>10 && !["true","1","是"].contains(clean(get("is all day","全天")))
            if !rawDate.isEmpty && t.due==nil {batch.warnings+=1;t.notes+="\n原日期 "+rawDate}
            if ["2","completed","已完成","done"].contains(status){t.completed=parse(get("completed time","完成时间")) ?? Date()}
            if !get("repeat").isEmpty || !get("reminder").isEmpty {batch.warnings+=1}
            let name=get("list name","清单","清单名称")
            batch.rows.append(Incoming(task:t,list:["inbox","收集箱"].contains(clean(name)) ? "":name))
        }
        return batch
    }
    static func markdown(_ data:Archive)->String {
        rows(data).map{r in
            let t=r.task
            let lines=[(t.completed==nil ? "- [ ] ":"- [x] ")+t.title.replacingOccurrences(of:"\n",with:" ")]+t.steps.map{($0.done ? "  - [x] ":"  - [ ] ")+$0.title.replacingOccurrences(of:"\n",with:" ")}
            return lines.joined(separator:"\n")
        }.joined(separator:"\n")
    }
    static func parseMD(_ text:String)->Batch {
        var result=Batch()
        for line in text.components(separatedBy:.newlines){
            let s=line.trimmingCharacters(in:.whitespaces)
            guard let range=s.range(of:#"^[-*+] \[[xX ]\]\s+"#,options:.regularExpression) else{continue}
            let title=String(s[range.upperBound...])
            guard !title.isEmpty else{continue}
            let done=s[range].lowercased().contains("[x]")
            if line.first?.isWhitespace==true,!result.rows.isEmpty {
                let i=result.rows.count-1
                result.rows[i].task.steps.append(StepItem(title:title,done:done))
            } else {result.rows.append(Incoming(task:Todo(title:title,completed:done ? Date():nil)))}
        }
        return result
    }
    static func deepLink(_ url:URL)->Incoming? {
        guard url.scheme=="kongdo",url.host=="add",let parts=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems,
              let title=parts.first(where:{$0.name=="title"})?.value,!title.isEmpty,title.count<=500 else{return nil}
        var t=Todo.parse(title)
        t.notes=String((parts.first{$0.name=="notes"}?.value ?? "").prefix(20000))
        return Incoming(task:t)
    }
}
