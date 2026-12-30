import SwiftUI

extension Todo {
    mutating func shiftPlan(_ days:Int){
        guard days != 0 else{return}
        if let start=projectStart {projectStart=Civil.plus(start,days)}
        if let date=due {due=Civil.plus(date,days);anchor=nil}
    }
    mutating func alignPlan(from old:Todo){
        guard let a=old.finalDay,let b=finalDay,let start=old.projectStart else{return}
        let days=Civil.cal.dateComponents([.day],from:a,to:b).day ?? 0
        projectStart=Civil.plus(start,days)
    }
}
struct ShiftBar:View {
    @ObservedObject var store:Store
    let task:Todo
    let origin:Date
    let span:Int
    let tone:Color
    let open:()->Void
    @GestureState private var drag:CGFloat=0
    var movable:Bool {task.termID==nil && task.completed==nil}
    func days(_ a:Date,_ b:Date)->Int {Civil.cal.dateComponents([.day],from:a,to:b).day ?? 0}
    func shift(_ n:Int){
        guard movable,n != 0,var current=store.data.items.first(where:{$0.id==task.id}),current==task else{return}
        current.shiftPlan(n)
        var next=store.data
        guard let index=next.items.firstIndex(where:{$0.id==task.id}) else{return}
        next.items[index]=current
        if store.commit(next){store.feedback("已调整 \(n) 天  ·  ⌥⌘Z 撤销")}
    }
    var body:some View {
        let a=task.plannedDay ?? origin,b=task.finalDay ?? a
        return GeometryReader{geo in
            let w=max(1,geo.size.width)
            let unit=w/CGFloat(max(1,span))
            let length=min(w,max(6,unit*CGFloat(days(a,b)+1)))
            let x=min(w-length,unit*CGFloat(max(0,days(origin,a))))
            let offset=Int((drag/max(1,unit)).rounded())
            ZStack(alignment:.leading){
                Capsule().fill(Color.secondary.opacity(0.10)).frame(height:10)
                Capsule().fill(tone).frame(width:length,height:12).offset(x:x+CGFloat(offset)*unit)
                if offset != 0 {
                    Text("\(offset) 天").font(.caption.bold()).padding(3).background(.regularMaterial,in:Capsule())
                }
            }.frame(width:w,height:26).clipped().contentShape(Rectangle())
            .onTapGesture(perform:open)
            .gesture(DragGesture(minimumDistance:5,coordinateSpace:.global)
                .updating($drag){v,d,_ in if movable {d=v.translation.width}}
                .onEnded{v in shift(Int((v.translation.width/max(1,unit)).rounded()))})
            .contextMenu{
                Button("编辑排期",action:open)
                if movable {
                    Button("提前一天"){shift(-1)}
                    Button("顺延一天"){shift(1)}
                    Button("顺延一周"){shift(7)}
                }
            }
        }.frame(height:26).help(a.formatted(date:.abbreviated,time:.omitted)+" — "+b.formatted(date:.abbreviated,time:.omitted))
    }
}
