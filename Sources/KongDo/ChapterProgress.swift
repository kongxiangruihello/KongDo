import SwiftUI

extension Manuscript {
    mutating func addWords(_ n:Int,to chapter:UUID,on date:Date,now:Date=Date())->Bool {
        let key=Habit.key(date)
        guard !archived,key<=Habit.key(now),(1...1000000).contains(n),
              let i=chapters?.firstIndex(where:{$0.id==chapter}),let current=chapters?[i].words,
              current<=100000000-n,(log[key] ?? 0)<=1000000-n else{return false}
        chapters?[i].words=current+n
        log[key,default:0]+=n
        return true
    }
    func writingStats(_ date:Date)->(total:Int,met:Int){
        let values=(0..<7).map{log[Habit.key(Civil.plus(date,-$0))] ?? 0}
        return (values.reduce(0,+),values.filter{$0>=daily}.count)
    }
    func outputDraft()->OutputRecord {
        var r=OutputRecord(.book)
        r.title=name;r.link=id;r.stage=total>=target ? "修订":"撰写"
        return r
    }
}
struct ChapterProgress:View {
    @ObservedObject var store:Store
    let book:Manuscript
    let date:Date
    let saved:()->Void
    @State private var editing:Chapter?
    var body:some View {
        let chapters=book.chapters ?? []
        if chapters.isEmpty {
            ContentUnavailableView("尚未设置章节",systemImage:"list.number",description:Text("点击上方「章节规划」添加章节和目标字数。"))
        } else {
            List(chapters){chapter in
                HStack(spacing:12){
                    Text(chapter.name).font(.headline).lineLimit(2).frame(maxWidth:.infinity,alignment:.leading)
                    ProgressView(value:Double(min(chapter.target,chapter.words)),total:Double(chapter.target)).frame(width:128)
                    Text("\(chapter.words) / \(chapter.target) 字").monospacedDigit().frame(minWidth:140,alignment:.trailing)
                    Text(chapter.words>=chapter.target ? "已达标":"还差 \(chapter.target-chapter.words) 字").foregroundStyle(.secondary).frame(width:120,alignment:.trailing)
                    if !book.archived {Button("记字数"){editing=chapter}.buttonStyle(.borderless)}
                }.padding(.vertical,7)
            }.sheet(item:$editing){chapter in
                ChapterIncrement(store:store,bookID:book.id,chapter:chapter,date:date,saved:saved)
            }
        }
    }
}
struct ChapterIncrement:View {
    @ObservedObject var store:Store
    let bookID:UUID
    let chapter:Chapter
    let date:Date
    let saved:()->Void
    @State private var words=0
    @State private var issue=""
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            StudyHeading("记录新增字数","WRITING")
            Text(chapter.name).font(.headline)
            if let book=store.data.school.books.first(where:{$0.id==bookID}){
                let n=(1...1000000).contains(words) ? words:0
                let before=book.log[Habit.key(date)] ?? 0
                Text(date.formatted(date:.complete,time:.omitted))
                TextField("本次新增",value:$words,format:.number.grouping(.never))
                Text("章节  \(chapter.words) → \(chapter.words+n) 字")
                Text("当日  \(before) → \(before+n) 字　全书  \(book.total) → \(book.total+n) 字")
                Text("同一笔只需记录一次。已经计入当日总量的字数，请到章节规划中单独校正。").foregroundStyle(.secondary)
                if !issue.isEmpty {Text(issue).foregroundStyle(.orange)}
                HStack{
                    Spacer()
                    Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                    Button("确认增加"){
                        var db=store.data
                        guard let i=db.school.books.firstIndex(where:{$0.id==bookID}),
                              db.school.books[i].chapters?.contains(chapter)==true,
                              db.school.books[i].addWords(words,to:chapter.id,on:date),
                              store.commit(db) else{issue="记录发生变化或超出字数范围，请核对后重试。";return}
                        saved();dismiss();store.feedback("已记录 \(words) 字 · ⌥⌘Z 撤销")
                    }.disabled(n==0 || book.archived).keyboardShortcut(.defaultAction)
                }
            } else {Button("关闭"){dismiss()}}
        }.padding(24).frame(width:430)
    }
}
struct WritingStats:View {
    let book:Manuscript
    var body:some View {
        TimelineView(.everyMinute){tick in
            let stats=book.writingStats(tick.date)
            let today=book.log[Habit.key(tick.date)] ?? 0
            HStack(spacing:16){
                Label("今日 \(today) / \(book.daily) 字",systemImage:"pencil.line")
                ProgressView(value:Double(min(book.daily,today)),total:Double(book.daily)).frame(maxWidth:145)
                Text(today>=book.daily ? "今日达标":"还差 \(book.daily-today) 字")
                Spacer()
                Text("近七天 \(stats.total) 字 · 达标 \(stats.met) 天")
            }.font(.callout).monospacedDigit()
        }
    }
}
