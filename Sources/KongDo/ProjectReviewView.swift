import SwiftUI
import UniformTypeIdentifiers

struct ProjectReviewView:View {
    @ObservedObject var store:Store
    let goal:LongGoal
    @State private var range=ReviewPeriod.week
    @State private var selected:Todo?
    @Environment(\.colorScheme) private var scheme
    var body:some View {
        TimelineView(.periodic(from:.now,by:60)){tick in
            let report=ProjectReview(goal,store.data,range,now:tick.date)
            VStack(alignment:.leading,spacing:16){
                header(report)
                ClosingReport(store:store,goal:goal)
                HStack(spacing:10){
                    metric("实际完成","\(report.last.actual) / \(report.total) 项")
                    metric("计划完成","\(report.last.planned) 项")
                    metric("已逾期","\(report.overdue) 项")
                    metric("累计专注",ProjectReview.elapsed(report.seconds))
                }
                VStack(alignment:.leading,spacing:12){
                    HStack{
                        Text("近八"+range.rawValue+"趋势").font(.folio(19))
                        Spacer()
                        Picker("统计周期",selection:$range){
                            Text("按周").tag(ReviewPeriod.week)
                            Text("按月").tag(ReviewPeriod.month)
                        }.pickerStyle(.segmented).labelsHidden().frame(width:150)
                    }
                    Canvas{context,size in
                        context.withCGContext{cg in ReviewGraphics(report:report).paint(cg,size.width,scheme == .dark)}
                    }.frame(height:392)
                    DisclosureGroup("查看各期明细"){
                        ForEach(report.points,id:\.start){p in
                            HStack{
                                Text(ProjectReview.date(p.start)+" 起")
                                Spacer()
                                Text("计划累计 \(p.planned)   实际累计 \(p.actual)   本期完成 \(p.count)   专注 "+ProjectReview.elapsed(p.seconds))
                            }.font(.callout.monospacedDigit())
                        }
                    }
                    Text(report.scope).font(.caption).foregroundStyle(.secondary)
                }.padding(18).background(.regularMaterial,in:RoundedRectangle(cornerRadius:14))
                Text("阶段进度与投入").font(.folio(19))
                ForEach(report.phases.indices,id:\.self){i in Text(report.phases[i]).textSelection(.enabled)}
                if !report.milestones.isEmpty {
                    Text("里程碑").font(.folio(19))
                    ForEach(report.milestones){t in task(t)}
                }
                Text("优先处理 · 按截止日和优先级").font(.folio(19))
                if report.priorities.isEmpty {Text("没有待办任务").foregroundStyle(.secondary)}
                ForEach(report.priorities){t in task(t)}
            }
        }.sheet(item:$selected){TaskSheet(store:store,original:$0)}
    }
    private func task(_ t:Todo)->some View {
        Button{selected=t}label:{
            HStack{
                Image(systemName:t.completed==nil ? "circle":"checkmark.circle.fill")
                Text(t.title).lineLimit(2)
                Spacer()
                Text(t.due.map{ProjectReview.date($0)} ?? "未排期").foregroundStyle(.secondary)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private func metric(_ label:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:8){
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.74)
        }.padding(14).frame(maxWidth:.infinity,alignment:.leading).background(.regularMaterial,in:RoundedRectangle(cornerRadius:12))
    }
    private func header(_ r:ProjectReview)->some View {
        let tone:Color=r.health=="已延期" ? .red:["有延期风险","需关注"].contains(r.health) ? .orange:goal.projectColor
        return VStack(alignment:.leading,spacing:10){
            HStack{
                Text(r.health).font(.folio(23)).foregroundStyle(tone)
                Text(r.reason).font(.callout)
                Spacer()
                Menu("导出复盘"){
                    Button("PDF 完整报告"){save(r,"pdf")}
                    Button("PNG 图表摘要"){save(r,"png")}
                    Button("Markdown 报告"){save(r,"md")}
                }.fixedSize()
            }
            Text("预计完成  "+r.forecast+"     项目截止  "+(goal.deadline.map{ProjectReview.date($0)} ?? "未设置")).font(.headline)
            Text(r.method).font(.caption).foregroundStyle(.secondary)
        }.padding(18).background(tone.opacity(0.09),in:RoundedRectangle(cornerRadius:14))
    }
    private func save(_ report:ProjectReview,_ ext:String){
        let panel=NSSavePanel()
        if let type=UTType(filenameExtension:ext){panel.allowedContentTypes=[type]}
        panel.nameFieldStringValue=goal.name.replacingOccurrences(of:"/",with:"-")+"-项目复盘-"+ProjectReview.date(report.now)+"."+ext
        guard panel.runModal() == .OK,let url=panel.url else{return}
        do {try ReviewFile.make(report,ext).write(to:url,options:.atomic);store.feedback("已导出项目复盘")}
        catch {store.message=error.localizedDescription}
    }
}
