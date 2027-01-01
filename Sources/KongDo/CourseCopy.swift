import SwiftUI

struct CourseCopyPlan {
    var rows=[Todo]()
    var outside=0,duplicate=0,holiday=0,conflicts=0
    init(_ db:Archive,from source:Term,to target:Term,title:String?,skip:Bool,links:Bool){
        guard source.id != target.id else{return}
        let existing=db.items.filter{!$0.trashed && $0.termID==target.id}+target.suspended
        for t in db.items where t.termID==source.id && !t.trashed && (title==nil || title==t.title) {
            guard let date=t.blockStart,t.timed else{outside+=1;continue}
            let week=source.number(date)
            guard (1...min(source.weeks,target.weeks)).contains(week) else{outside+=1;continue}
            let day=Civil.plus(target.first,(week-1)*7+Habit.weekday(date)-1)
            let start=ScheduleDraft.combine(day,date)
            var row=Todo(title:t.title,priority:t.priority,labels:"教学",steps:t.steps.map{$0.fresh},termID:target.id)
            row.classInfo=t.classInfo
            row.schedule(start,minutes:t.minutes)
            if let plan=t.lessonPlan {row.lessonPlan=LessonPlan(topic:plan.topic,outline:plan.outline)}
            if links {row.resources=t.resources}
            if skip && db.school.breaks.contains(where:{$0.containsClass(row)}) {holiday+=1;continue}
            if (existing+rows).contains(where:{$0.title==row.title && $0.blockStart==row.blockStart}) {duplicate+=1;continue}
            if db.items.contains(where:{!$0.trashed && $0.completed==nil && row.overlaps($0)}) || rows.contains(where:{row.overlaps($0)}) {conflicts+=1}
            rows.append(row)
        }
        rows.sort{($0.blockStart ?? .distantFuture)<($1.blockStart ?? .distantFuture)}
    }
}

struct CopyCourseSheet:View {
    @ObservedObject var store:Store
    let target:Term
    @State private var sourceID:UUID?
    @State private var title:String?
    @State private var skip=true
    @State private var links=true
    @Environment(\.dismiss) var dismiss
    var body:some View {
        let origins=store.data.school.terms.filter{$0.id != target.id}.sorted{$0.first>$1.first}
        let source=origins.first{$0.id==sourceID} ?? origins.first
        VStack(alignment:.leading,spacing:14){
            StudyHeading("复制到"+target.name,"COPY COURSES")
            if let source {
                let names=Array(Set(store.data.items.filter{!$0.trashed && $0.termID==source.id}.map(\.title))).sorted()
                let plan=CourseCopyPlan(store.data,from:source,to:target,title:title,skip:skip,links:links)
                Picker("来源学期",selection:Binding(get:{source.id},set:{sourceID=$0;title=nil})){
                    ForEach(origins){term in Text(term.name).tag(term.id)}
                }
                Picker("课程",selection:$title){
                    Text("全部课程").tag(nil as String?)
                    ForEach(names,id:\.self){name in Text(name).tag(Optional(name))}
                }
                Toggle("沿用讲稿、课件与文献的原有链接",isOn:$links)
                Toggle("跳过目标学期寒暑假",isOn:$skip)
                Text("按来源学期实际教学周、星期和时间复制。保留主题与大纲，重置备课清单和授课状态，排除停课与课堂记录。").foregroundStyle(.secondary)
                Text("跳过重复 \(plan.duplicate) 次 · 超出学期或无时间 \(plan.outside) 次 · 假期 \(plan.holiday) 次")
                if plan.conflicts>0 {Text("有 \(plan.conflicts) 次与其他日程重叠，请核对。").foregroundStyle(.orange)}
                List(plan.rows){row in
                    HStack{
                        if let a=row.blockStart {Text(a.formatted(.dateTime.month().day().weekday())+" "+row.courseTime)}
                        Text(row.title).lineLimit(1)
                        Spacer()
                        Text(row.subject).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                HStack{
                    Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("复制 \(plan.rows.count) 次课程"){
                        var db=store.data
                        guard db.school.terms.contains(target) else{store.feedback("目标学期有变化，请重新打开");return}
                        db.items.append(contentsOf:plan.rows)
                        if store.commit(db){dismiss();store.feedback("已复制 \(plan.rows.count) 次课程")}
                    }.buttonStyle(.borderedProminent).disabled(plan.rows.isEmpty)
                }
            } else {
                ContentUnavailableView("需要另一个学期",systemImage:"calendar.badge.plus",description:Text("请先建立新学期，再从新学期复制原有课程。"))
                Button("关闭"){dismiss()}.keyboardShortcut(.cancelAction)
            }
        }.padding(22).frame(width:640,height:560)
    }
}
