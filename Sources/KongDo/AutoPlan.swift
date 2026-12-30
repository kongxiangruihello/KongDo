import SwiftUI

struct AutoPlan:View {
    @ObservedObject var store:Store
    @Environment(\.dismiss) var dismiss
    @State private var rules:PlanRules
    @State private var chosen:Set<UUID>
    @State private var proposal:Allocation?
    @State private var notice=""
    @State private var search=""
    let jump:(Date)->Void
    init(store:Store,first:Date,jump:@escaping (Date)->Void){
        self.store=store;self.jump=jump
        _rules=State(initialValue:PlanRules(first:max(first,Civil.cal.startOfDay(for:Date()))))
        let ids=store.data.items.filter{$0.schedulable && $0.openMinutes>0}.sorted(by:Allocation.ordered).prefix(10).map(\.id)
        _chosen=State(initialValue:Set(ids))
    }
    var jobs:[Todo]{store.data.items.filter{$0.schedulable}.sorted(by:Allocation.ordered)}
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack{
                StudyHeading("智能排程","TIME BLOCKING")
                Spacer()
                Text(proposal==nil ? "选择任务和工作时段":"预览 · 尚未写入日历").foregroundStyle(.secondary)
            }
            if let plan=proposal {preview(plan)} else {settings}
            Divider()
            Text(notice).font(.callout).foregroundStyle(.orange).lineLimit(2)
            HStack{
                Button("取消"){dismiss()}.keyboardShortcut(.cancelAction)
                Spacer()
                if let plan=proposal {
                    Button("返回调整"){proposal=nil;notice=""}
                    Button("确认写入 \(plan.count) 个时间块"){
                        var next=store.data
                        guard plan.apply(to:&next,at:Date()) else{notice="任务或可用时间已变化，请返回重新生成。";return}
                        if store.commit(next){
                            jump(plan.additions.values.joined().map(\.start).min() ?? rules.first)
                            store.feedback("已安排 \(plan.count) 个时间块 · ⌥⌘Z 撤销");dismiss()
                        } else {notice=store.message ?? "保存失败"}
                    }.disabled(!plan.applicable).buttonStyle(.borderedProminent)
                } else {
                    Text("已选 \(chosen.count) 项")
                    Button("生成预览"){
                        let result=Allocation(store.data.items,chosen:chosen,rules:rules,now:Date().addingTimeInterval(60))
                        proposal=result
                        if !result.missing.isEmpty && !result.replacements.isEmpty {notice="重新规划时长不足，原排期不会被删除。请扩大日期范围或减少任务。"}
                        else if result.count==0 {notice="没有可新增的时间块。请核对截止日、前置任务、已安排时长及工作时间。"}
                    }.disabled(chosen.isEmpty || rules.begin>=rules.end).buttonStyle(.borderedProminent)
                }
            }
        }.padding(22).frame(width:790,height:590).background(StudyPaper())
    }
    private var settings:some View {
        HStack(alignment:.top,spacing:18){
            VStack(alignment:.leading,spacing:13){
                DatePicker("开始日期",selection:$rules.first,in:Civil.cal.startOfDay(for:Date())...,displayedComponents:.date)
                Stepper("规划 \(rules.days) 天",value:$rules.days,in:1...90)
                Stepper("开始 \(rules.begin):00",value:$rules.begin,in:0...23)
                Stepper("结束 \(rules.end):00",value:$rules.end,in:1...24)
                Stepper("每块最多 \(rules.chunk) 分钟",value:$rules.chunk,in:15...180,step:15)
                Stepper("间隔 \(rules.gap) 分钟",value:$rules.gap,in:0...60,step:5)
                Toggle("保留午休 12:00–13:00",isOn:$rules.lunch)
                Toggle("允许周六、周日",isOn:$rules.weekends)
                Toggle("重新规划未锁定时段",isOn:$rules.replan)
                Text(rules.replan ? "重排选中任务已错过和范围内尚未开始的时间块。保留已完成、进行中和已锁定时段。":"仅补足预计耗时。已定时任务和课程保留原排期。按优先级、截止日期依次安排。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }.frame(width:245).deskCard()
            VStack{
                HStack{
                    TextField("筛选任务",text:$search)
                    Button("全选匹配"){chosen.formUnion(jobs.filter{search.isEmpty || $0.title.localizedStandardContains(search)}.map(\.id))}
                    Button("清空"){chosen=[]}
                }
                List(jobs.filter{search.isEmpty || $0.title.localizedStandardContains(search)}){t in
                    HStack{
                        Toggle("",isOn:Binding(get:{chosen.contains(t.id)},set:{on in if on {chosen.insert(t.id)}else{chosen.remove(t.id)}})).labelsHidden()
                        VStack(alignment:.leading){
                            Text(t.title).lineLimit(1)
                            Text("P\(t.priority) · 已排 \(t.planned) 分 · "+(t.due?.formatted(date:.abbreviated,time:.omitted) ?? "无期限")).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        TextField("预计",value:Binding(get:{rules.estimates[t.id] ?? t.estimateMinutes},set:{rules.estimates[t.id]=min(100800,max(1,$0))}),format:.number).frame(width:67)
                        Text("分")
                    }.padding(.vertical,4)
                }
                Text("右侧为预计总耗时。初始勾选前 10 项待排任务。").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private func preview(_ plan:Allocation)->some View {
        let tasks=plan.source.filter{chosen.contains($0.id)}.sorted(by:Allocation.ordered)
        return VStack(alignment:.leading){
            Text("新增 \(plan.count) 块 · \(plan.minutes) 分钟　替换 \(plan.replacements.values.reduce(0){$0+$1.count}) 块　未排满 \(plan.missing.count) 项").font(.headline)
            List(tasks){t in
                VStack(alignment:.leading,spacing:6){
                    Text(t.title).font(.folio(17))
                    ForEach(plan.additions[t.id] ?? []){block in
                        Label(block.start.formatted()+" — "+block.end.formatted(date:.omitted,time:.shortened)+"  ·  \(block.minutes) 分钟",systemImage:"clock").monospacedDigit()
                    }
                    if let left=plan.missing[t.id] {
                        let waiting=plan.source.contains{$0.id==t.predecessor && !$0.trashed && $0.completed==nil}
                        Text("剩余 \(left) 分钟 · "+(waiting ? "前置任务未完成":"期限或可用时段不足")).foregroundStyle(.orange)
                    } else if plan.additions[t.id]==nil {Text("已排满").foregroundStyle(.secondary)}
                }.padding(.vertical,6)
            }
        }
    }
}

struct BlockManager:View {
    @ObservedObject var store:Store
    let id:UUID
    @Environment(\.dismiss) var dismiss
    @State private var start=Date()
    @State private var length=60
    var task:Todo? {store.data.items.first{$0.id==id}}
    func change(_ body:(inout Todo)->Void){
        store.adjustTask(id,body)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            if let t=task {
                StudyHeading("时间块","WORK SESSIONS")
                Text(t.title).font(.folio(20)).lineLimit(2)
                HStack{
                    TextField("预计",value:Binding(get:{t.estimateMinutes},set:{n in change{$0.estimate=min(100800,max(1,n))}}),format:.number).frame(width:80)
                    Text("分钟预计 · 已排 \(t.planned) 分钟 · 实际专注 "+clockText(store.data.actualSeconds(t.id)))
                }
                HStack{
                    DatePicker("开始",selection:$start)
                    Stepper("\(length) 分钟",value:$length,in:5...1440,step:5)
                    Button("添加"){change{v in v.blocks=v.work+[WorkBlock(start:start,minutes:length)]}}
                }
                List(t.work.sorted{$0.start<$1.start}){b in
                    HStack{
                        VStack(alignment:.leading){
                            Text(b.start.formatted()+" · \(b.minutes) 分钟").monospacedDigit()
                            if b.end<Date() && !b.done {Text("已错过，可在智能排程中重新规划").foregroundStyle(.orange).font(.caption)}
                        }
                        Spacer()
                        Button(b.done ? "重开":"完成"){update(b.id){$0.done.toggle()}}
                        Button(b.locked ? "解锁":"锁定"){update(b.id){$0.locked.toggle()}}
                        Button("移除",role:.destructive){change{$0.blocks?.removeAll{$0.id==b.id}}}.disabled(b.locked)
                    }.padding(.vertical,4)
                }
                Text("完成时间块不会完成整个任务。实际时长只计入关联此任务的专注记录。").font(.caption).foregroundStyle(.secondary)
            }
            HStack{Spacer();Button("关闭"){dismiss()}.keyboardShortcut(.cancelAction)}
        }.padding(22).frame(width:590,height:440)
    }
    func update(_ key:UUID,_ edit:(inout WorkBlock)->Void){
        change{t in if let i=t.work.firstIndex(where:{$0.id==key}) {var b=t.work[i];edit(&b);t.blocks?[i]=b}}
    }
}
