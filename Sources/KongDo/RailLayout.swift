import SwiftUI

extension Module {
    static func sequence(_ raw:String)->[Module]{
        var result=[Module]()
        for name in raw.split(separator:"|") {
            if let m=Module(rawValue:name=="倒计时" ? "倒数纪念日":String(name)),!result.contains(m){result.append(m)}
        }
        return result+allCases.filter{!result.contains($0)}
    }
    static func rail(_ raw:String,_ hidden:String,current:Module)->[Module]{
        let omitted=Set(hidden.replacingOccurrences(of:"倒计时",with:"倒数纪念日").components(separatedBy:"|"))
        return sequence(raw).filter{$0==current || !omitted.contains($0.rawValue)}
    }
    var purpose:String {
        switch self {
        case .overview:return "汇总今天的进度和日程"
        case .tasks:return "收集、拆分和完成待办"
        case .calendar:return "安排时间块，查看冲突"
        case .academic:return "课程表、寒暑假和成果登记"
        case .goals:return "管理阶段、任务、书稿和项目资料"
        case .notes:return "编辑、预览和检索 Markdown 笔记"
        case .anniversary:return "查看重要日期、周年和剩余天数"
        case .journal:return "记录当天工作与反思"
        case .habits:return "打卡和回顾习惯"
        case .focus:return "计时与专注记录"
        case .transfer:return "导入、导出与备份"
        }
    }
}
struct RailLayout:View {
    @Binding var order:String
    @Binding var hidden:String
    @Environment(\.dismiss) private var dismiss
    private func visible(_ m:Module)->Binding<Bool>{
        Binding(get:{!hidden.replacingOccurrences(of:"倒计时",with:"倒数纪念日").components(separatedBy:"|").contains(m.rawValue)},set:{on in
            var omitted=Set(hidden.replacingOccurrences(of:"倒计时",with:"倒数纪念日").split(separator:"|").map(String.init))
            if on {omitted.remove(m.rawValue)}else{omitted.insert(m.rawValue)}
            hidden=omitted.sorted().joined(separator:"|")
        })
    }
    private func move(_ index:Int,_ delta:Int){
        var list=Module.sequence(order)
        guard list.indices.contains(index+delta) else{return}
        list.swapAt(index,index+delta)
        order=list.map(\.rawValue).joined(separator:"|")
    }
    var body:some View {
        let modules=Module.sequence(order)
        VStack(alignment:.leading,spacing:12){
            StudyHeading("自定义侧边栏","NAVIGATION")
            Text("取消勾选即可隐藏。正在使用的模块会暂时显示，快捷键始终有效。").foregroundStyle(.secondary)
            ScrollView{
                VStack(spacing:0){
                    ForEach(modules){m in
                        let index=modules.firstIndex(of:m) ?? 0
                        HStack(spacing:12){
                            Toggle(m.rawValue,isOn:visible(m)).labelsHidden().toggleStyle(.checkbox)
                            Image(systemName:m.symbol).foregroundStyle(Color.accentColor).frame(width:22)
                            VStack(alignment:.leading,spacing:2){
                                Text(m.rawValue).font(.headline)
                                Text(m.purpose).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("⌘"+String(m.shortcut).uppercased()).foregroundStyle(.secondary)
                            Button{move(index,-1)}label:{Image(systemName:"arrow.up")}.disabled(index==0).help("上移")
                            Button{move(index,1)}label:{Image(systemName:"arrow.down")}.disabled(index==modules.count-1).help("下移")
                        }.padding(.vertical,7)
                        if m != modules.last {Divider()}
                    }
                }.padding(.horizontal,14)
            }.studySurface()
            HStack{
                Button("恢复默认"){order="";hidden=""}
                Spacer()
                Button("完成"){dismiss()}.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }.padding(22).frame(width:490,height:580).background(StudyPaper())
    }
}
func railLayoutChecks(){
    let order="项目|项目|教学与成果|失效",hidden="项目|数据"
    let rows=Module.rail(order,hidden,current:.goals)
    precondition(rows.first == .goals && rows[1] == .academic && !rows.contains(.transfer))
    precondition(Module.sequence(order).count==Module.allCases.count)
    precondition(Module.rail("",Module.allCases.map(\.rawValue).joined(separator:"|"),current:.journal)==[.journal])
    precondition(DeskBlock.order("目标与写作|今日任务").first == .writing)
    print("Rail layout checks passed")
}
