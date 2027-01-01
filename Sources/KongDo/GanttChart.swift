import SwiftUI
import UniformTypeIdentifiers

struct ProjectChart:View {
    @ObservedObject var store:Store
    let goal:LongGoal
    let tasks:[Todo]
    @State private var editing:Todo?
    @State private var folded=Set<UUID>()
    @State private var zoom=GanttZoom.week
    @State private var replacing=false
    var body:some View {
        TimelineView(.periodic(from:.now,by:60)){tick in
            let grid=GanttGrid(goal,tasks,zoom,folded,now:tick.date)
            VStack(alignment:.leading,spacing:12){
                HStack{
                    Text("项目甘特图").font(.folio(20))
                    Picker("时间尺度",selection:$zoom){
                        ForEach(GanttZoom.allCases,id:\.self){Text($0.rawValue).tag($0)}
                    }.labelsHidden().pickerStyle(.segmented).frame(width:210)
                    Spacer()
                    Button(goal.ganttPlan==nil ? "保存原计划":"更新原计划"){
                        if goal.ganttPlan==nil {savePlan()}else{replacing=true}
                    }.disabled(!tasks.contains{$0.due != nil})
                    Menu("导出"){
                        Button("PDF 文档"){export(grid,true)}
                        Button("PNG 图片"){export(grid,false)}
                    }.fixedSize()
                }
                HStack(spacing:20){
                    Text("计划完成 \(grid.planned) / \(tasks.count)")
                    Text("实际完成 \(grid.actual) / \(tasks.count)").foregroundStyle(.teal)
                    Text("已逾期 \(grid.late)").foregroundStyle(grid.late>0 ? Color.red:Color.secondary)
                    if grid.projectLate {Label("项目已延期",systemImage:"exclamationmark.triangle.fill").foregroundStyle(.red)}
                    Spacer()
                    Button(folded.isEmpty ? "折叠阶段":"展开阶段"){
                        folded=folded.isEmpty ? Set(goal.phases.map(\.id)):[]
                    }
                }.monospacedDigit()
                Text(goal.ganttPlan==nil ? "计划按当前排期统计。保存原计划后，可对照改期前的日期。":"计划按保存时截至今天应完成的任务数统计。灰线为原计划，圆点为实际完成日。")
                    .font(.caption).foregroundStyle(.secondary)
                HStack(alignment:.top,spacing:0){
                    GanttNames(grid:grid){r in
                        if let t=r.task {editing=t}
                        else if folded.contains(r.id) {folded.remove(r.id)}else{folded.insert(r.id)}
                    }
                    ScrollView(.horizontal){
                        GanttPlot(grid:grid)
                            .overlay(alignment:.topLeading){
                                ZStack(alignment:.topLeading){
                                    ForEach(grid.rows){r in
                                        if let t=r.task,let i=grid.positions[t.id],let p=GanttPlan(t){
                                            GanttControl(store:store,grid:grid,t:t,plan:p,open:{editing=t})
                                                .offset(y:grid.y(i)-16)
                                        }
                                    }
                                }.frame(width:grid.width,height:grid.height,alignment:.topLeading)
                            }
                    }.frame(height:grid.height+12)
                }
                Text("点任务名设置排期和前置任务。拖动条身整体改期，拖两端调整工期。橙色表示依赖待处理，红色表示延期。短任务可切到日视图。")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(14).background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:14))
        }
        .sheet(item:$editing){t in ProjectSchedule(store:store,task:t,tasks:tasks)}
        .alert("用当前排期替换原计划？",isPresented:$replacing){
            Button("取消",role:.cancel){}
            Button("替换",role:.destructive){savePlan()}
        }
    }
    private func savePlan(){
        var g=goal
        g.ganttPlan=tasks.compactMap{GanttPlan($0)}
        var data=store.data
        data.updateGoal(g)
        if store.commit(data){store.feedback("原计划已保存")}
    }
    private func export(_ grid:GanttGrid,_ pdf:Bool){
        let panel=NSSavePanel()
        panel.allowedContentTypes=pdf ? [.pdf]:[.png]
        panel.nameFieldStringValue=goal.name.replacingOccurrences(of:"/",with:"-")+"-甘特图"+(pdf ? ".pdf":".png")
        guard panel.runModal() == .OK,let url=panel.url else{return}
        do {
            try GanttFile.make(grid,pdf).write(to:url,options:.atomic)
            store.feedback("已导出甘特图")
        } catch {store.message=error.localizedDescription}
    }
}

struct GanttNames:View {
    let grid:GanttGrid
    let action:(GanttLine)->Void
    var body:some View {
        VStack(spacing:0){
            Text(grid.origin.formatted(date:.abbreviated,time:.omitted)+" 起")
                .font(.caption).foregroundStyle(.secondary).frame(width:200,height:42)
            ForEach(grid.rows){r in
                HStack(spacing:5){
                    if let t=r.task {
                        if t.projectParent != nil {Image(systemName:"arrow.turn.down.right").foregroundStyle(.secondary)}
                        Image(systemName:t.milestone==true ? "diamond.fill":t.completed==nil ? "circle":"checkmark.circle.fill")
                            .foregroundStyle(grid.delayed(t) ? Color.red:Color.teal)
                        VStack(alignment:.leading,spacing:1){
                            Text(t.title).lineLimit(1)
                            Text(t.finalDay?.formatted(date:.abbreviated,time:.omitted) ?? "设置排期")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    } else {
                        Image(systemName:grid.folded.contains(r.id) ? "chevron.right":"chevron.down")
                        Text(r.phase.outlineName).font(.headline).lineLimit(1)
                    }
                    Spacer(minLength:0)
                }.padding(.horizontal,7).frame(width:200,height:42)
                    .background(r.task==nil ? Color.teal.opacity(0.10):Color.clear)
                    .contentShape(Rectangle()).onTapGesture{action(r)}
                    .help(r.task?.title ?? r.phase.outlineName)
            }
        }
    }
}

private struct GanttControl:View {
    @ObservedObject var store:Store
    let grid:GanttGrid
    let t:Todo
    let plan:GanttPlan
    let open:()->Void
    @State private var hovering=false
    private struct DragStep:Equatable {let days:Int;let side:GanttEdge}
    @GestureState private var drag:DragStep?
    private var movable:Bool {!grid.goal.archived && t.completed==nil && t.termID==nil}
    private var length:CGFloat {max(12,grid.x(plan.end)+grid.unit-grid.x(plan.start))}
    private func edge(_ x:CGFloat)->GanttEdge {
        if length<28 || t.milestone==true {return .body}
        return x<10 ? .left:x>length-10 ? .right:.body
    }
    @ViewBuilder private var preview:some View {
        if let step=drag,step.days != 0 {
            if let moved=t.rescheduled(step.side,step.days),let p=GanttPlan(moved) {
                let w=max(12,grid.x(p.end)+grid.unit-grid.x(p.start))
                let warning=grid.risk(moved)
                let text=ProjectReview.date(p.start)+(p.start==p.end ? "":" — "+ProjectReview.date(p.end))
                let dx=(grid.x(p.start)+grid.x(p.end)-grid.x(plan.start)-grid.x(plan.end))/2
                let center=(grid.x(plan.start)+grid.x(plan.end)+grid.unit)/2
                let labelX=min(max(0,grid.width-132),max(132,center+dx))
                Capsule().fill((warning==nil ? Color.accentColor:Color.orange).opacity(0.75))
                    .frame(width:w,height:19).offset(x:dx)
                VStack(spacing:1){
                    Text(text+" · "+String(GanttGrid.days(p.start,p.end)+1)+" 天")
                    if let warning {Text(warning).foregroundStyle(.orange)}
                }.font(.caption.bold()).monospacedDigit().fixedSize().padding(5)
                    .background(.regularMaterial,in:RoundedRectangle(cornerRadius:6)).offset(x:labelX-center,y:-28)
            } else {
                Text("排期不可用").fixedSize().padding(5).background(.regularMaterial).offset(y:-24)
            }
        }
    }
    private func apply(_ edge:GanttEdge,_ n:Int){
        guard n != 0,movable else{return}
        var data=store.data
        guard let i=data.items.firstIndex(where:{$0.id==t.id}),data.items[i]==t else{return}
        guard let value=t.rescheduled(edge,n) else{store.feedback("未改期，请检查起止日期与重复规则");return}
        data.items[i]=value
        if store.commit(data){store.feedback((grid.risk(value) ?? "排期已调整")+" · ⌥⌘Z 撤销")}
    }
    var body:some View {
        let x=grid.x(plan.start)+(grid.x(plan.end)+grid.unit-grid.x(plan.start)-length)/2
        return Color.clear.frame(width:length,height:32).contentShape(Rectangle())
            .overlay{
                if movable && hovering && length>=28 && t.milestone != true {
                    HStack{
                        Capsule().fill(.primary).frame(width:3,height:14)
                        Spacer()
                        Capsule().fill(.primary).frame(width:3,height:14)
                    }.padding(.horizontal,3).allowsHitTesting(false)
                }
            }
            .overlay{preview.allowsHitTesting(false)}
            .zIndex(drag==nil ? 0:1)
            .onHover{hovering=$0}
            .onTapGesture(perform:open)
            .gesture(DragGesture(minimumDistance:4,coordinateSpace:.local)
                .updating($drag){v,state,transaction in
                    guard movable else{return}
                    transaction.disablesAnimations=true
                    let change=DragStep(days:Int((v.translation.width/grid.unit).rounded()),side:edge(v.startLocation.x))
                    if state != change {state=change}
                }
                .onEnded{v in apply(edge(v.startLocation.x),Int((v.translation.width/grid.unit).rounded()))})
            .contextMenu{
                Button("编辑排期",action:open)
                if movable {
                    Button("提前一天"){apply(.body,-1)}
                    Button("顺延一天"){apply(.body,1)}
                    Button("顺延一周"){apply(.body,7)}
                }
            }.help(plan.start.formatted(date:.abbreviated,time:.omitted)+" — "+plan.end.formatted(date:.abbreviated,time:.omitted))
            .offset(x:x)
    }
}
