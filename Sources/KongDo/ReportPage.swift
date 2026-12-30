import SwiftUI
import UniformTypeIdentifiers

struct ReportPage:View {
    @ObservedObject var store:Store
    @State private var period=ReviewPeriod.week
    @State private var date=Date()
    @State private var item:Todo?
    @State private var now=Date()
    @State private var personal=false
    init(store:Store,anchor:Date=Date()){
        self.store=store;_date=State(initialValue:anchor)
    }
    var body:some View {
        let report=WorkReport(store.data,period,date,cutoff:max(now,Date()))
        let journal=store.data.journalSummary(report,personal)
        let output=report.markdown+"\n\n"+journal
        return VStack(spacing:0){
            HStack{
                Picker("周期",selection:$period){
                    ForEach(ReviewPeriod.allCases,id:\.self){p in Text(p.rawValue).tag(p)}
                }.pickerStyle(.segmented).labelsHidden().frame(width:170)
                Button{date=period.shift(date,-1)}label:{Image(systemName:"chevron.left")}
                Text(report.title).font(.headline)
                Button{date=period.shift(date,1)}label:{Image(systemName:"chevron.right")}.disabled(report.end>Date())
                Button("本"+period.rawValue){date=Date()}
                Spacer()
                Button("复制"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(output,forType:.string)}
                JournalExport(store:store,name:"工作回顾-"+dayTitle(Habit.key(report.start)),text:output)
            }.padding()
            ScrollView {
                VStack(alignment:.leading,spacing:16){
                    HStack(spacing:12){
                        metric("本期完成","\(report.finished.count) 项")
                        metric("本期到期仍待办","\(report.pending.count) 项")
                        metric("有效专注",clockText(report.seconds))
                        metric("专注天数","\(report.elapsedDays) 天")
                    }
                    StudyMetrics(report:report)
                    Text("按完成日期统计成果。待办取本期到期且目前未完成的任务。专注按实际时间分段，归入任务当前所属清单。").font(.caption).foregroundStyle(.secondary)
                    HStack(alignment:.top,spacing:18){
                        VStack(alignment:.leading,spacing:12){
                            Text("专注时间分布").font(.title3.bold())
                            if report.categories.isEmpty {Text("暂无已保存的专注记录").foregroundStyle(.secondary)}
                            ForEach(report.categories,id:\.self){name in
                                let n=report.byList[name] ?? 0
                                HStack{Text(name);Spacer();Text(clockText(n)).monospacedDigit()}
                                ProgressView(value:Double(n),total:Double(max(1,report.seconds)))
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                        Divider()
                        VStack(alignment:.leading,spacing:12){
                            Text("目标进展").font(.title3.bold())
                            if report.byGoal.isEmpty {Text("本期暂无关联目标的已完成任务").foregroundStyle(.secondary)}
                            ForEach(report.byGoal.indices,id:\.self){i in Text(report.byGoal[i])}
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.padding(18).background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:14))
                    rows("已完成",report.finished)
                    rows("本期到期仍待办",report.pending)
                    Toggle("在预览、复制和导出中包含个人反思",isOn:$personal)
                    Text(verbatim:journal).textSelection(.enabled).lineSpacing(5).deskCard()
                }.padding(.horizontal,20).padding(.bottom,20)
            }
        }.sheet(item:$item){t in TaskSheet(store:store,original:t)}
        .onReceive(Timer.publish(every:60,on:.main,in:.common).autoconnect()){v in
            if period.start(date)==period.start(now){date=v}
            now=v
        }
    }
    private func metric(_ label:String,_ text:String)->some View {
        VStack(alignment:.leading,spacing:7){
            Text(label).font(.callout).foregroundStyle(.secondary)
            Text(text).font(.system(size:24,weight:.semibold,design:.rounded)).monospacedDigit()
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading).background(.teal.opacity(0.09),in:RoundedRectangle(cornerRadius:13))
    }
    private func rows(_ title:String,_ tasks:[Todo])->some View {
        LazyVStack(alignment:.leading,spacing:10){
            Text(title+" · \(tasks.count)").font(.title3.bold())
            ForEach(tasks){t in
                Button{item=t}label:{
                    HStack{
                        Image(systemName:t.completed==nil ? "circle":"checkmark.circle.fill").foregroundStyle(t.completed==nil ? Color.orange:.teal)
                        Text(t.title)
                        Spacer()
                        if let d=t.completed ?? t.due {Text(d.formatted(date:.abbreviated,time:.omitted)).foregroundStyle(.secondary)}
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
}
