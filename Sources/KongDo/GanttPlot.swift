import SwiftUI
import CoreText

private struct GanttInk {
    let cg:CGContext
    let dark:Bool
    func ink(_ color:Color)->CGColor {
        if color == .secondary {return CGColor(gray:dark ? 0.76:0.32,alpha:1)}
        if color == .primary {return CGColor(gray:dark ? 0.96:0.09,alpha:1)}
        return NSColor(color).cgColor
    }
    func stroke(_ path:Path,_ color:Color,_ width:CGFloat,_ dash:[CGFloat]=[]){
        cg.saveGState()
        cg.addPath(path.cgPath);cg.setStrokeColor(ink(color));cg.setLineWidth(width)
        cg.setLineDash(phase:0,lengths:dash);cg.strokePath();cg.restoreGState()
    }
    func fill(_ path:Path,_ color:Color){
        cg.addPath(path.cgPath);cg.setFillColor(ink(color));cg.fillPath()
    }
    func text(_ title:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:Color,_ width:CGFloat=200){
        let font=NSFont.systemFont(ofSize:size,weight:.medium)
        let str=NSAttributedString(string:title,attributes:[.font:font,.foregroundColor:NSColor(cgColor:ink(color)) ?? NSColor.black])
        let line=CTLineCreateWithAttributedString(str)
        cg.saveGState()
        cg.clip(to:CGRect(x:x,y:y-size,width:width,height:size*2))
        cg.translateBy(x:x,y:y+size*0.35);cg.scaleBy(x:1,y:-1)
        cg.textMatrix = .identity;cg.textPosition = .zero;CTLineDraw(line,cg)
        cg.restoreGState()
    }
}

struct GanttPlot:View {
    let grid:GanttGrid
    @Environment(\.colorScheme) private var scheme
    var body:some View {
        Canvas{context,_ in
            context.withCGContext{cg in paint(cg,dark:scheme == .dark)}
        }.frame(width:grid.width,height:grid.height)
    }
    func paint(_ cg:CGContext,dark:Bool){
            var ctx=GanttInk(cg:cg,dark:dark)
            drawGrid(&ctx)
            for (i,r) in grid.rows.enumerated(){
                if let t=r.task,let p=GanttPlan(t){
                    drawTask(&ctx,t,p,grid.y(i))
                }
            }
            for (i,r) in grid.rows.enumerated(){
                if let t=r.task,let parent=t.predecessor,let j=grid.positions[parent],
                   let previous=grid.tasks[parent],let a=GanttPlan(previous),let b=GanttPlan(t){
                    connect(&ctx,grid.x(a.end)+grid.unit,grid.y(j),grid.x(b.start),grid.y(i),previous.completed==nil || a.end>b.start)
                }
            }
    }
    private func line(_ ctx:inout GanttInk,_ x:CGFloat,_ y:CGFloat,_ xx:CGFloat,_ yy:CGFloat,_ color:Color,_ weight:CGFloat=1){
        var path=Path()
        path.move(to:CGPoint(x:x,y:y));path.addLine(to:CGPoint(x:xx,y:yy))
        ctx.stroke(path,color,weight)
    }
    private func drawGrid(_ ctx:inout GanttInk){
        for (i,r) in grid.rows.enumerated(){
            let y=grid.y(i)-21
            if r.task==nil {ctx.fill(Path(CGRect(x:0,y:y,width:grid.width,height:42)),.teal.opacity(0.10))}
            line(&ctx,0,y,grid.width,y,Color(white:0.52).opacity(0.15))
        }
        var tick=grid.origin
        let minGap:CGFloat=grid.zoom == .day ? 40:82
        for _ in 0..<400 {
            let x=grid.x(tick)
            guard x<grid.width else{break}
            line(&ctx,x,0,x,grid.height,Color(white:0.52).opacity(0.18))
            ctx.text(grid.zoom.label(tick),x+5,19,11,.secondary)
            let next=grid.zoom.next(tick)
            guard next>tick else{break}
            if grid.x(next)-x<minGap {
                let jump=Int(ceil(minGap/grid.unit))
                tick=grid.zoom.next(grid.zoom.floorDate(Civil.plus(tick,jump)))
            } else {tick=next}
        }
        if let d=grid.goal.deadline {
            let x=grid.x(d)+grid.unit
            var path=Path()
            path.move(to:CGPoint(x:x,y:40));path.addLine(to:CGPoint(x:x,y:grid.height))
            ctx.stroke(path,.orange,1.5,[4,4])
        }
        let now=grid.x(grid.today)+grid.unit/2
        if now>=0 && now<=grid.width {
            line(&ctx,now,36,now,grid.height,.red.opacity(0.75),1.5)
            ctx.text("今天",min(grid.width-26,max(2,now-10)),33,10,.red)
        }
    }
    private func drawTask(_ ctx:inout GanttInk,_ t:Todo,_ p:GanttPlan,_ y:CGFloat){
        let a=grid.x(p.start),b=grid.x(p.end)+grid.unit
        let mid=(a+b)/2
        let prior=t.predecessor.flatMap{grid.tasks[$0]}
        let conflict=t.predecessor != nil && (prior?.completed==nil || (prior?.finalDay ?? .distantPast)>p.start)
        let color:Color=grid.delayed(t) || (t.completed==nil && p.end<grid.today) ? .red:t.completed != nil ? .teal:conflict ? .orange:.indigo
        if grid.goal.ganttPlan != nil,let base=grid.plans[t.id] {
            let x=grid.x(base.start)
            line(&ctx,x,y+14,max(x+3,grid.x(base.end)+grid.unit),y+14,Color(white:0.52).opacity(0.65),3)
        }
        if t.milestone==true {
            var path=Path()
            path.move(to:CGPoint(x:mid,y:y-8));path.addLine(to:CGPoint(x:mid+8,y:y))
            path.addLine(to:CGPoint(x:mid,y:y+8));path.addLine(to:CGPoint(x:mid-8,y:y));path.closeSubpath()
            ctx.fill(path,color)
        } else {
            let w=max(10,b-a)
            let rect=CGRect(x:mid-w/2,y:y-8,width:w,height:16)
            ctx.fill(Path(roundedRect:rect,cornerRadius:5),color.opacity(0.86))
            if w>=28 && t.termID==nil && t.completed==nil {
                for x in [a+5,b-5] {line(&ctx,x,y-4,x,y+4,.white.opacity(0.9),2)}
            }
        }
        if let done=t.completed {
            let x=grid.x(done)+grid.unit/2
            ctx.fill(Path(ellipseIn:CGRect(x:x-4,y:y+10,width:8,height:8)),color)
        }
    }
    private func connect(_ ctx:inout GanttInk,_ a:CGFloat,_ y:CGFloat,_ b:CGFloat,_ z:CGFloat,_ warn:Bool){
        let c:Color=warn ? .orange:.gray
        let turn=y+(z>y ? 19:-19)
        let stop=max(1,b-9)
        let points:[CGPoint]=[CGPoint(x:a,y:y),CGPoint(x:a+6,y:y),CGPoint(x:a+6,y:turn),CGPoint(x:stop,y:turn),CGPoint(x:stop,y:z),CGPoint(x:b,y:z)]
        var p=Path();p.addLines(points)
        p.move(to:CGPoint(x:b-4,y:z-4));p.addLine(to:CGPoint(x:b,y:z));p.addLine(to:CGPoint(x:b-4,y:z+4))
        ctx.stroke(p,c.opacity(0.8),1.4)
    }
}

@MainActor enum GanttFile {
    static func make(_ grid:GanttGrid,_ pdf:Bool)throws->Data {
        let width=grid.width+248,height=grid.height+117
        func paint(_ cg:CGContext){
            cg.saveGState()
            cg.setFillColor(CGColor(gray:1,alpha:1));cg.fill(CGRect(x:0,y:0,width:width,height:height))
            cg.translateBy(x:0,y:height);cg.scaleBy(x:1,y:-1)
            let ink=GanttInk(cg:cg,dark:false)
            ink.text(grid.goal.name+" · 项目甘特图",24,28,19,.primary,width-48)
            let title="截至 "+grid.today.formatted(date:.abbreviated,time:.omitted)+"    计划完成 \(grid.planned)    实际完成 \(grid.actual)    已逾期 \(grid.late)    灰线为原计划 · 圆点为实际完成日"
            ink.text(title,24,57,12,.secondary,width-48)
            cg.translateBy(x:24,y:81)
            ink.text(grid.origin.formatted(date:.abbreviated,time:.omitted)+" 起",6,20,12,.secondary)
            for (i,row) in grid.rows.enumerated(){
                let y=grid.y(i)
                if let t=row.task {
                    let indent:CGFloat=t.projectParent==nil ? 6:22
                    ink.text((t.milestone==true ? "◆ ":"")+t.title,indent,y-7,12,.primary,196-indent)
                    ink.text(t.finalDay?.formatted(date:.abbreviated,time:.omitted) ?? "未排期",indent,y+9,10,.secondary)
                } else {
                    ink.fill(Path(CGRect(x:0,y:y-21,width:200,height:42)),.teal.opacity(0.10))
                    ink.text(row.phase.title,6,y,14,.primary,188)
                }
            }
            cg.translateBy(x:200,y:0)
            cg.clip(to:CGRect(x:0,y:0,width:grid.width,height:grid.height))
            GanttPlot(grid:grid).paint(cg,dark:false)
            cg.restoreGState()
        }
        if pdf {
            let bytes=NSMutableData()
            var page=CGRect(x:0,y:0,width:width,height:height)
            guard let sink=CGDataConsumer(data:bytes as CFMutableData),let ctx=CGContext(consumer:sink,mediaBox:&page,nil) else{throw Failure("无法创建 PDF")}
            ctx.beginPDFPage(nil);paint(ctx);ctx.endPDFPage();ctx.closePDF()
            guard bytes.length>0 else{throw Failure("无法生成甘特图 PDF")}
            return bytes as Data
        }
        let area=width*height
        guard area<42000000,height<16000 else{throw Failure("甘特图过大，请折叠阶段或缩小时间尺度后导出 PNG。")}
        let scale=min(2,sqrt(42000000/area))
        guard let ctx=CGContext(data:nil,width:Int(ceil(width*scale)),height:Int(ceil(height*scale)),bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{throw Failure("无法建立图片画布")}
        ctx.scaleBy(x:scale,y:scale);paint(ctx)
        guard let image=ctx.makeImage(),let bytes=NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]) else{throw Failure("无法生成甘特图 PNG")}
        return bytes
    }
}

@MainActor func ganttChecks() throws {
    let day=Civil.cal.date(from:DateComponents(year:2028,month:2,day:29))!
    let phase=GoalPhase(title:"校对")
    var goal=LongGoal(name:"学术专著",deadline:Civil.plus(day,-1),phases:[phase])
    let first=Todo(title:"核对史料",due:Civil.plus(day,-1),phase:phase.id,projectStart:Civil.plus(day,-4))
    let mark=Todo(title:"交稿",due:Civil.plus(day,1),phase:phase.id,predecessor:first.id,milestone:true)
    goal.ganttPlan=[first,mark].compactMap{GanttPlan($0)}
    let moved=first.rescheduled(.body,3)!
    precondition(moved.finalDay==Civil.plus(day,2) && moved.plannedDay==Civil.plus(day,-1))
    precondition(first.rescheduled(.left,10)?.plannedDay==first.finalDay)
    precondition(first.rescheduled(.right,-10)?.finalDay==first.plannedDay)
    precondition(mark.rescheduled(.left,1)==nil)
    var done=first;done.completed=day
    precondition(done.rescheduled(.body,1)==nil)
    var course=first;course.termID=UUID()
    precondition(course.rescheduled(.right,1)==nil)
    var finite=first;finite.followingDays=[Habit.key(day)]
    precondition(finite.rescheduled(.body,1)==nil)
    for zoom in GanttZoom.allCases {
        let g=GanttGrid(goal,[first,mark],zoom,[],now:day)
        precondition(g.rows.count==3 && g.positions[first.id]==1 && g.positions[mark.id]==2)
        precondition(g.late==1 && g.projectLate && g.planned==1 && g.actual==0)
        precondition(g.x(day)>g.x(first.finalDay!) && zoom.next(g.origin)>g.origin)
        let hidden=GanttGrid(goal,[done,mark],zoom,[phase.id],now:day)
        precondition(hidden.rows.count==1 && hidden.actual==1 && hidden.delayed(done))
    }
    let saved=Archive(items:[moved,mark],goals:[goal])
    let decoded=try JSONDecoder().decode(Archive.self,from:JSONEncoder().encode(saved)).validated()
    precondition(decoded==saved && ProjectPattern(goal,saved.items).goal.ganttPlan==nil)
    let grid=GanttGrid(goal,[moved,mark],.day,[],now:day)
    precondition(grid.planned==1 && grid.late==0)
    let pdf=try GanttFile.make(grid,true)
    let png=try GanttFile.make(grid,false)
    guard let provider=CGDataProvider(data:pdf as CFData),let doc=CGPDFDocument(provider),doc.numberOfPages==1,
          let page=doc.page(at:1),page.getBoxRect(.mediaBox).width>grid.width,
          let bitmap=NSBitmapImageRep(data:png),bitmap.pixelsWide>Int(grid.width),bitmap.pixelsHigh>Int(grid.height) else{throw Failure("甘特图导出验证失败")}
    print("Gantt verified: 5 scales, resize, leap day, dependencies, milestone, baseline, collapse, late, PDF \(pdf.count) bytes and PNG \(png.count) bytes")
}
