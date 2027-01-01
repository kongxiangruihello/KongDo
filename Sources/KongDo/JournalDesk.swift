import SwiftUI

struct JournalDesk:View {
    @Environment(\.narrowDesk) private var narrow
    @ObservedObject var store:Store
    @State private var date=Date()
    @State private var reports=false
    @State private var query=""
    @AppStorage("palette") private var palette=Palette.jade
    var body:some View {
        VStack(spacing:0){
            HStack{
                StudyHeading("工作日志","JOURNAL")
                Spacer()
                Picker("视图",selection:$reports){
                    Text("每日一页").tag(false)
                    Text("工作回顾").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width:200)
            }.studyHeader()
            Divider()
            if reports {ReportPage(store:store,anchor:date)}
            else {
                HStack(spacing:0){
                    library.frame(width:narrow ? 224:255).padding(narrow ? 10:14)
                    Divider()
                    JournalLeaf(store:store,date:date).id(Habit.key(date))
                }
            }
        }.onChange(of:store.searchTarget,initial:true){
            if let id=store.searchTarget,let key=store.data.logs.first(where:{$0.value.id==id})?.key,let d=Recess.date(key){
                reports=false;date=d;store.searchTarget=nil
            }
        }
    }
    private var library:some View {
        let month=ReviewPeriod.month.start(date)
        let start=Civil.week(month)
        let selected=Habit.key(date)
        let logs=store.data.logs
        let history=logs.keys.filter{d in
            query.isEmpty || dayTitle(d).contains(query) || (logs[d]?.lines(true).joined(separator:" ").localizedStandardContains(query) ?? false)
        }.sorted(by:>)
        return VStack(spacing:12){
            HStack{
                DatePicker("日期",selection:$date,in:Recess.date(10000101)!...Recess.date(99991231)!,displayedComponents:.date).labelsHidden()
                Spacer()
                Button{move(-1)}label:{Image(systemName:"chevron.left")}
                Button("今"){date=Date()}
                Button{move(1)}label:{Image(systemName:"chevron.right")}
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:2),count:7),spacing:3){
                ForEach(Habit.labels,id:\.self){Text($0).foregroundStyle(.secondary)}
                ForEach(0..<42,id:\.self){i in
                    let d=Civil.plus(start,i)
                    let k=Habit.key(d)
                    Button{date=d}label:{
                        Text(String(k%100)).monospacedDigit().frame(width:30,height:29)
                            .foregroundStyle(k==selected ? Color.white:Color.primary)
                            .background(k==selected ? palette.tint:Color.clear,in:Circle())
                            .overlay(alignment:.bottom){if logs[k] != nil {Circle().fill(k==selected ? Color.white:Color.orange).frame(width:4,height:4).padding(.bottom,2)}}
                    }.buttonStyle(.plain).opacity(k/100==selected/100 ? 1:0.34).disabled(Recess.date(k)==nil)
                }
            }
            Divider()
            TextField("检索日志正文或日期",text:$query)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:6){
                    if history.isEmpty {Text(query.isEmpty ? "写下第一篇日志后，会在这里留下日期。":"没有匹配的日志").foregroundStyle(.secondary)}
                    ForEach(history,id:\.self){k in
                        Button{if let d=Recess.date(k){date=d}}label:{
                            VStack(alignment:.leading,spacing:4){
                                Text(dayTitle(k)).font(.folio(15))
                                Text(logs[k]?.lines(false).first ?? "个人反思").font(.caption).lineLimit(1).foregroundStyle(.secondary)
                            }.padding(8).frame(maxWidth:.infinity,alignment:.leading).background(palette.tint.opacity(k==selected ? 0.12:0),in:RoundedRectangle(cornerRadius:7)).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
    private func move(_ n:Int){
        let d=ReviewPeriod.month.shift(date,n)
        if Recess.date(Habit.key(d)) != nil {date=d}
    }
}

private struct JournalLeaf:View {
    @ObservedObject var store:Store
    let date:Date
    @State private var personal=false
    @AppStorage("palette") private var palette=Palette.jade
    private func field<T>(_ path:WritableKeyPath<DayLog,T>)->Binding<T>{
        let k=Habit.key(date)
        return Binding(get:{(store.data.logs[k] ?? DayLog())[keyPath:path]},set:{value in
            var a=store.data
            var log=a.logs[k] ?? DayLog()
            log[keyPath:path]=value
            for i in 0..<3 where log.priorities[i].isEmpty {log.done[i]=false}
            a.setLog(log,k)
            store.commit(a)
        })
    }
    private func note(_ title:String,_ prompt:String,_ path:WritableKeyPath<DayLog,String>)->some View {
        VStack(alignment:.leading,spacing:6){
            Text(title).font(.folio(17)).foregroundStyle(palette.tint)
            TextField(prompt,text:field(path),axis:.vertical).lineLimit(2...10).textFieldStyle(.plain).font(.body)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    var body:some View {
        let day=JournalDay(store.data,date)
        let previous=store.data.logs[Habit.key(Civil.plus(date,-1))]?.tomorrow ?? ""
        return ScrollView {
            VStack(alignment:.leading,spacing:13){
                VStack(alignment:.leading,spacing:8){
                    Text(date.formatted(.dateTime.year().month().day().weekday(.wide))).font(.folio(25))
                    Text(day.totals).monospacedDigit()
                }.foregroundStyle(.white).padding(20).frame(maxWidth:.infinity,alignment:.leading)
                    .background(MountainScroll(tint:palette.tint)).clipShape(RoundedRectangle(cornerRadius:12))
                HStack{
                    Text("随写随存").foregroundStyle(.secondary)
                    Spacer()
                    Toggle("导出含个人反思",isOn:$personal)
                    JournalExport(store:store,name:"工作日志-"+dayTitle(day.key),text:day.text(personal))
                }
                VStack(alignment:.leading,spacing:10){
                    if !previous.isEmpty {Text("昨日留给今天　"+previous).foregroundStyle(.secondary).textSelection(.enabled)}
                    note("晨间计划","今天想推进什么？",\.morning)
                    Divider()
                    Text("最重要的三件事").font(.folio(17))
                    ForEach(0..<3,id:\.self){i in
                        HStack{
                            Toggle("完成第\(i+1)件事",isOn:field(\.done[i])).labelsHidden().disabled(day.entry.priorities[i].isEmpty)
                            TextField("第\(i+1)件事",text:field(\.priorities[i])).textFieldStyle(.plain).strikethrough(day.entry.done[i])
                        }
                    }
                }.deskCard()
                VStack(alignment:.leading,spacing:9){
                    Text("清单已完成 · \(day.completed.count)").font(.folio(17))
                    if day.completed.isEmpty {Text("完成任务后，清单会按完成日期自动汇入。").foregroundStyle(.secondary)}
                    ForEach(day.completed){t in Label(t.title,systemImage:"checkmark.circle").textSelection(.enabled)}
                }.deskCard()
                VStack(spacing:13){
                    note("科研","新发现、材料线索或尚待求证的问题",\.research)
                    Divider()
                    note("教学","备课、课堂反馈与教学调整",\.teaching)
                    Divider()
                    note("阅读","书名、页码与摘记",\.reading)
                    Divider()
                    note("写作","推进的章节与论证",\.writing)
                }.deskCard()
                VStack(spacing:13){
                    note("晚间回顾","今天有哪些收获？",\.review)
                    Divider()
                    note("个人反思","默认不导出，保留在本机搜索和备份中",\.reflection)
                    Divider()
                    note("明日计划","写在这里，次日晨间可见",\.tomorrow)
                }.deskCard()
            }.padding(18)
        }
    }
}
