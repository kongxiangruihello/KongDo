import SwiftUI

struct ReviewGraphics {
    let report:ProjectReview
    func paint(_ cg:CGContext,_ width:CGFloat,_ dark:Bool){
        let ink=GanttInk(cg:cg,dark:dark)
        let points=report.points
        let left:CGFloat=46
        let step=(width-left-42)/7
        func x(_ i:Int)->CGFloat {left+CGFloat(i)*step}
        func line(_ a:CGFloat,_ b:CGFloat,_ c:CGFloat,_ d:CGFloat,_ tone:Color,_ weight:CGFloat=1,_ dash:[CGFloat]=[]){
            var p=Path();p.move(to:CGPoint(x:a,y:b));p.addLine(to:CGPoint(x:c,y:d))
            ink.stroke(p,tone,weight,dash)
        }
        let green=Color(red:0.07,green:0.59,blue:0.52)
        let blue=Color(red:0.40,green:0.50,blue:0.88)
        let rule=Color.gray.opacity(0.24)
        ink.text("累计完成比例",4,16,15,.primary)
        line(width-204,16,width-174,16,blue,2,[4,3])
        ink.text("计划",width-168,16,12,.secondary)
        line(width-104,16,width-74,16,green,3)
        ink.text("实际",width-68,16,12,.secondary)
        for n in 0...4 {
            let y=CGFloat(178-n*34)
            ink.text("\(n*25)%",3,y,11,.secondary)
            line(left,y,width-22,y,rule)
        }
        func y(_ n:Int)->CGFloat {178-136*CGFloat(n)/CGFloat(max(1,report.total))}
        for i in points.indices {
            let p=points[i]
            if i>0 {
                let prev=points[i-1]
                line(x(i-1),y(prev.planned),x(i),y(p.planned),blue,2,[5,4])
                line(x(i-1),y(prev.actual),x(i),y(p.actual),green,2.6)
            }
            ink.fill(Path(CGRect(x:x(i)-4,y:y(p.planned)-4,width:8,height:8)),blue)
            ink.fill(Path(ellipseIn:CGRect(x:x(i)-3,y:y(p.actual)-3,width:6,height:6)),green)
            ink.text(p.label,x(i)-20,198,10,.secondary,58)
        }
        ink.text("每"+report.period.rawValue+"完成任务数",4,236,15,.primary)
        ink.text("最右列为本期，统计至今",width-156,236,11,.secondary)
        let peak=max(1,points.map(\.count).max() ?? 0)
        line(left-18,356,width-18,356,rule)
        for (i,p) in points.enumerated(){
            let h=92*CGFloat(p.count)/CGFloat(peak)
            let w=min(42,step*0.56)
            if h>0 {
                ink.fill(Path(roundedRect:CGRect(x:x(i)-w/2,y:356-h,width:w,height:h),cornerRadius:min(4,h/2)),i==7 ? green:blue.opacity(0.78))
            }
            ink.text(String(p.count),x(i)-6,344-h,11,.primary)
            ink.text(p.label,x(i)-20,375,10,.secondary,58)
        }
    }
}

@MainActor enum ReviewFile {
    static func make(_ r:ProjectReview,_ ext:String)throws->Data {
        if ext=="md" {return Data(r.markdown.utf8)}
        let page=CGRect(x:0,y:0,width:595,height:842)
        func cover(_ cg:CGContext){
            cg.saveGState()
            cg.setFillColor(CGColor(gray:1,alpha:1));cg.fill(page)
            cg.translateBy(x:0,y:page.height);cg.scaleBy(x:1,y:-1)
            let ink=GanttInk(cg:cg,dark:false)
            ink.text("KongDo    /    项目复盘    ·    "+ProjectReview.date(r.now),32,41,12,.secondary,530)
            ink.text(r.goal.name,32,80,22,.primary,530)
            ink.text(r.health+"  ·  "+r.reason,32,119,13,.primary,530)
            ink.text("计划完成 \(r.last.planned) 项    实际完成 \(r.last.actual)/\(r.total) 项    逾期 \(r.overdue) 项    累计专注 "+ProjectReview.elapsed(r.seconds),32,150,12,.primary,530)
            ink.text("预计完成  "+r.forecast+"    项目截止  "+(r.goal.deadline.map{ProjectReview.date($0)} ?? "未设置"),32,178,12,.primary,530)
            cg.saveGState();cg.translateBy(x:32,y:216)
            ReviewGraphics(report:r).paint(cg,531,false)
            cg.restoreGState()
            ink.text("近八"+r.period.rawValue+"  ·  "+r.basis+"  ·  无计划日期 \(r.unscheduled) 项",32,643,13,.primary,530)
            ink.text("按当前项目任务回算，含子任务与里程碑。专注仅含已保存的非休息时段。",32,674,11,.secondary,530)
            ink.text("近 28 天完成 \(r.recent) 项。至少 3 项且跨 2 个日期才按平均速度预测，未考虑任务难度差异。",32,701,11,.secondary,530)
            ink.text("下一步",32,743,14,.primary)
            ink.text(r.priorities.first?.title ?? "没有待办任务",32,771,13,.primary,530)
            cg.restoreGState()
        }
        if ext=="png" {
            guard let cg=CGContext(data:nil,width:1190,height:1684,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{throw Failure("无法建立图表画布")}
            cg.scaleBy(x:2,y:2);cover(cg)
            guard let image=cg.makeImage(),let bytes=NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]) else{throw Failure("无法生成统计图片")}
            return bytes
        }
        let detail=try JournalFile.pdf(r.markdown.components(separatedBy:"\n").map{line in
            if line.hasPrefix("## "){return (String(line.dropFirst(3)),16)}
            if line.hasPrefix("# "){return (String(line.dropFirst(2)),20)}
            return (line,12)
        })
        let bytes=NSMutableData()
        var box=page
        guard let provider=CGDataProvider(data:detail as CFData),let document=CGPDFDocument(provider),document.numberOfPages>0,
              let sink=CGDataConsumer(data:bytes as CFMutableData),let ctx=CGContext(consumer:sink,mediaBox:&box,nil) else{throw Failure("无法生成复盘报告")}
        ctx.beginPDFPage(nil);cover(ctx);ctx.endPDFPage()
        for i in 1...document.numberOfPages {
            guard let sheet=document.page(at:i) else{ctx.closePDF();throw Failure("报告分页失败")}
            ctx.beginPDFPage(nil);ctx.drawPDFPage(sheet);ctx.endPDFPage()
        }
        ctx.closePDF()
        return bytes as Data
    }
}

@MainActor func projectReviewChecks()throws {
    let today=Civil.cal.date(from:DateComponents(year:2027,month:2,day:1))!
    let now=today.addingTimeInterval(3600)
    let p=GoalPhase(title:"核校")
    var goal=LongGoal(name:"项目复盘测试",deadline:Civil.plus(today,4),phases:[p])
    let a=Todo(title:"甲",due:today,completed:Civil.plus(today,-1),phase:p.id)
    let b=Todo(title:"乙",due:today,completed:Civil.plus(today,-2),phase:p.id)
    let c=Todo(title:"丙",due:today,completed:today,phase:p.id)
    var d=Todo(title:"校对引文",due:Civil.plus(today,-1),phase:p.id,milestone:true)
    goal.ganttPlan=[a,b,c,d].compactMap{GanttPlan($0)}
    d.due=Civil.plus(today,2)
    var run=FocusRun(kind:.up,taskID:a.id,title:"核校",limit:0,since:today.addingTimeInterval(-1800))
    run.pause(now)
    var rest=run;rest.id=UUID();rest.kind = .short
    var other=run;other.id=UUID();other.taskID=UUID()
    let removed=Todo(title:"已移除",trashed:true,phase:p.id)
    var db=Archive(items:[a,b,c,d,removed],focus:FocusBook(history:[run,rest,other]),goals:[goal])
    let report=ProjectReview(goal,db,.month,now:now)
    precondition(report.points.count==8 && report.last.seconds==3600 && report.points[6].seconds==1800 && report.seconds==5400)
    precondition(report.last.planned==4 && report.last.actual==3 && report.last.count==1 && report.total==4)
    precondition(report.variance==6 && report.health=="有延期风险" && report.overdue==0)
    let weekly=ProjectReview(goal,db,.week,now:now)
    precondition(weekly.points[6].count==2 && weekly.last.count==1)
    let bytes=try ReviewFile.make(report,"pdf")
    let png=try ReviewFile.make(report,"png")
    let md=try ReviewFile.make(report,"md")
    guard let source=CGDataProvider(data:bytes as CFData),let doc=CGPDFDocument(source),doc.numberOfPages>=2,
          let image=NSBitmapImageRep(data:png),image.pixelsWide==1190,image.pixelsHigh==1684,
          let text=String(data:md,encoding:.utf8),text.contains(d.title),!text.contains(removed.title) else{throw Failure("项目统计导出检查失败")}
    goal.stateName="已暂停"
    precondition(ProjectReview(goal,db,.week,now:now).estimate==nil)
    goal.stateName=nil;goal.deadline=Civil.plus(today,-1)
    precondition(ProjectReview(goal,db,.week,now:now).health=="已延期")
    db.items[0].completed=nil
    precondition(ProjectReview(goal,db,.week,now:now).estimate==nil)
    db.items=[]
    precondition(ProjectReview(goal,db,.month,now:now).health=="待规划")
    print("Project review verified: week/month, saved plan, prediction, paused, overdue, sparse history, focus split, PDF \(doc.numberOfPages) pages, PNG and Markdown")
}
