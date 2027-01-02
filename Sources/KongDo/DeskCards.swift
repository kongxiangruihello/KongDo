import SwiftUI

extension View {
    func deskCard()->some View {
        self.studyPanel()
    }
}
struct CompletionMap:View {
    let items:[Todo]
    let now:Date
    let open:(Todo)->Void
    @State private var offset=0
    @State private var selected:Int?
    @AppStorage("palette") private var palette=Palette.jade
    var body:some View {
        let year=Civil.cal.component(.year,from:now)+offset
        let record=YearRecord(items,year:year)
        return VStack(alignment:.leading,spacing:10){
            HStack{
                Label("年度足迹",systemImage:"calendar").font(.folio(19))
                Spacer()
                Button{offset-=1;selected=nil}label:{Image(systemName:"chevron.left")}.disabled(year<=1900)
                Button(String(year)+" 年"){offset=0;selected=nil}.help("回到今年")
                Button{offset+=1;selected=nil}label:{Image(systemName:"chevron.right")}.disabled(offset>=0)
            }.buttonStyle(.plain)
            HStack{
                Text("完成 \(record.count) 项  ·  活跃 \(record.days.count) 天").foregroundStyle(.secondary)
                Spacer()
                Text("少").font(.caption2)
                HStack(spacing:2){ForEach([0,1,2,4,8],id:\.self){n in RoundedRectangle(cornerRadius:2).fill(shade(n)).frame(width:10,height:10)}}
                Text("多").font(.caption2)
            }
            VStack(spacing:3){
                HStack(spacing:2){
                    Color.clear.frame(width:29)
                    ForEach(1...31,id:\.self){d in
                        Text([1,5,10,15,20,25,31].contains(d) ? String(d):"").font(.system(size:9)).frame(minWidth:0,maxWidth:.infinity).lineLimit(1).minimumScaleFactor(0.65)
                    }
                }.frame(height:12).foregroundStyle(.secondary)
                ForEach(1...12,id:\.self){m in month(m,record)}
            }
            if let key=selected {
                let tasks=record.days[key] ?? []
                Text("\(key/100) 月 \(key%100) 日 · 完成 \(tasks.count) 项").font(.callout.weight(.medium))
                if !tasks.isEmpty {
                    ScrollView{
                        VStack(alignment:.leading,spacing:6){
                            ForEach(tasks){t in
                                Button{open(t)}label:{Label(t.title,systemImage:"checkmark.circle").lineLimit(1)}.buttonStyle(.plain)
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(height:min(100,CGFloat(tasks.count)*24))
                }
            } else {Text("点击日期查看当天完成的任务").font(.caption).foregroundStyle(.secondary)}
        }.deskCard()
    }
    private func shade(_ n:Int)->Color {
        if n==0 {return Color.secondary.opacity(0.12)}
        return palette.tint.opacity(n>=8 ? 1:n>=4 ? 0.8:n>=2 ? 0.58:0.32)
    }
    private func month(_ m:Int,_ r:YearRecord)->some View {
        HStack(spacing:2){
            Text("\(m)月").font(.caption2).foregroundStyle(.secondary).frame(width:29,alignment:.leading)
            ForEach(1...31,id:\.self){d in
                let key=m*100+d
                let n=r.days[key]?.count ?? 0
                if d<=r.lengths[m-1] {
                    Button{selected=selected==key ? nil:key}label:{
                        RoundedRectangle(cornerRadius:2).fill(shade(n))
                            .overlay(RoundedRectangle(cornerRadius:2).stroke(selected==key ? Color.primary:Color.clear,lineWidth:1.5))
                    }.buttonStyle(.plain).frame(minWidth:0,maxWidth:.infinity)
                        .help("\(m)月\(d)日 · \(n) 项").accessibilityLabel("\(m)月\(d)日完成 \(n) 项")
                } else {Color.clear.frame(minWidth:0,maxWidth:.infinity)}
            }
        }.frame(height:11)
    }
}

struct TimeBalance:View {
    let archive:Archive
    let now:Date
    @AppStorage("deskTimePeriod") private var range="周"
    var body:some View {
        let period=ReviewPeriod(rawValue:range) ?? .week
        let stats=HourTotals(archive,start:period.start(now),end:now)
        return VStack(alignment:.leading,spacing:13){
            HStack{
                Label("专注分布",systemImage:"chart.bar").font(.folio(19))
                Spacer()
                Picker("周期",selection:$range){
                    ForEach(ReviewPeriod.allCases,id:\.self){p in Text("本"+p.rawValue).tag(p.rawValue)}
                }.labelsHidden().pickerStyle(.segmented).frame(width:160)
            }
            Text(clockText(Int(stats.total))).font(.system(size:28,weight:.medium,design:.serif)).monospacedDigit()
            ForEach(WorkArea.allCases){area in
                let seconds=stats.byArea[area] ?? 0
                HStack(spacing:10){
                    Text(area.rawValue).frame(width:34)
                    ProgressView(value:seconds,total:max(1,stats.total)).tint(area.tone)
                    Text(clockText(Int(seconds))).monospacedDigit().frame(width:81,alignment:.trailing)
                    Text("\(Int((seconds*100/max(1,stats.total)).rounded()))%").font(.caption).foregroundStyle(.secondary).frame(width:36,alignment:.trailing)
                }
            }
            Divider()
            Text("仅统计已保存的专注时段。可在任务详情中指定分类，历史记录跟随当前分类。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }.deskCard()
    }
}

struct DeskLayoutEditor:View {
    @Binding var order:String
    let visible:(DeskBlock)->Binding<Bool>
    @Binding var done:Bool
    let reset:()->Void
    @Environment(\.dismiss) var dismiss
    var body:some View {
        let blocks=DeskBlock.order(order)
        return VStack(alignment:.leading,spacing:14){
            StudyHeading("自定义首页","DESK LAYOUT")
            Text("拖动行或使用箭头调整顺序。可见模块按从左到右、从上到下排列。").font(.callout).foregroundStyle(.secondary)
            List{
                ForEach(blocks){block in
                    HStack(spacing:12){
                        Image(systemName:"line.3.horizontal").foregroundStyle(.secondary)
                        Image(systemName:block.symbol).frame(width:20).foregroundStyle(Color.accentColor)
                        Toggle(block == .writing ? "项目与写作" : block.rawValue,isOn:visible(block))
                        Spacer()
                        Button{move(block,-1)}label:{Image(systemName:"arrow.up")}.disabled(block==blocks.first).help("上移")
                        Button{move(block,1)}label:{Image(systemName:"arrow.down")}.disabled(block==blocks.last).help("下移")
                    }.buttonStyle(.borderless).padding(.vertical,5)
                }.onMove{from,to in
                    var list=blocks
                    list.move(fromOffsets:from,toOffset:to)
                    order=DeskBlock.encode(list)
                }
            }
            Toggle("今日任务中显示已完成项",isOn:$done)
            HStack{
                Button("恢复默认",action:reset)
                Spacer()
                Button("完成"){dismiss()}.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }.padding(24).frame(width:480,height:500).background(StudyPaper())
    }
    func move(_ block:DeskBlock,_ delta:Int){
        var list=DeskBlock.order(order)
        guard let i=list.firstIndex(of:block),list.indices.contains(i+delta) else{return}
        list.swapAt(i,i+delta)
        order=DeskBlock.encode(list)
    }
}

@MainActor func deskRenderChecks(_ scheme:ColorScheme){
    for theme in Palette.allCases {
        guard let url=Bundle.main.url(forResource:theme.asset,withExtension:"jpg"),
              let image=NSImage(contentsOf:url),image.isValid,image.size.width>0 else{fatalError("Missing theme illustration")}
        print("Theme artwork verified: \(theme.name) \(scheme)")
        checkTheme(theme,scheme)
    }
}
@MainActor private func checkTheme(_ theme:Palette,_ scheme:ColorScheme){
    let today=Date()
    let sample=Todo(title:"备课",completed:today)
    autoreleasepool {
        let project=LongGoal(name:"史料整理与研究计划 · 长标题显示测试")
        let summary=ProjectSummary(project,[sample],Civil.cal.startOfDay(for:today))
        let term=Term(name:"秋季")
        let rows=term.timetable("中国近现代思想史专题研究",info:LessonInfo(campus:"松江",room:"201",color:3),
                                weekday:4,range:1...1,pattern:.every,slots:0...1,time:today,minutes:90)
        let grid=CourseGrid(term:term,grid:WeekSchedule(term,1,rows),edit:{_ in},change:{_ in},suspend:{_ in},
                            complete:{_ in},place:{_ in},add:{_,_ in})
        for window:CGFloat in [1024,1220,1440] {
            let layout=DeskWidth(window,compact:false)
            let available=window-(layout.automatic ? 59:169)-40
            let overview=VStack(spacing:10){
                WeekRibbon(ledger:TermLedger(term,rows,course:""),current:1,selected:1,select:{_ in})
                if let lesson=rows.first {
                    SemesterLine(term:term,lesson:lesson,edit:{_,_ in},complete:{_ in})
                }
            }.environment(\.colorScheme,scheme).environment(\.deskTheme,theme)
            let check=ImageRenderer(content:overview)
            check.proposedSize=ProposedViewSize(width:available,height:nil)
            var bounds=CGSize.zero
            check.render{size,_ in bounds=size}
            precondition(bounds.width<=available+1 && bounds.height>60 && bounds.height<340)
            print("Semester layout passed \(scheme) at \(window): \(bounds)")
            let strip=VStack(spacing:10){
                HStack{
                    StudyHeading("教学与成果","TEACHING & OUTPUTS")
                    Spacer()
                    Label("排课",systemImage:"plus").labelStyle(DeskActionLabel(short:layout.narrow))
                }.studyHeader()
                WeekStrip(grid:grid.grid,compact:.constant(false),foldWeekend:.constant(true))
                grid.line(480)
                ProjectTile(row:summary,folder:"科研",compact:true,open:{_ in},pin:{})
            }.environment(\.colorScheme,scheme).environment(\.narrowDesk,layout.narrow).environment(\.deskTheme,theme)
            let probe=ImageRenderer(content:strip)
            probe.proposedSize=ProposedViewSize(width:available,height:nil)
            var measured=CGSize.zero
            probe.render{size,_ in measured=size}
            precondition(measured.width<=available+1 && measured.height>100 && measured.height<500)
            print("Layout check \(scheme) at \(window): \(measured)")
        }
        let view=VStack(spacing:12){
            grid.line(480)
            grid.line(535)
            if let lesson=rows.first,let start=lesson.blockStart {
                HStack(spacing:8){
                    ForEach([48,60,84,108],id:\.self){h in
                        TimeTile(item:lesson,date:Civil.cal.startOfDay(for:start),scale:CalendarScale(h,15),details:true,tint:lesson.classColor,conflict:h==60,canResize:true,length:70,width:CGFloat(h+45),open:{},quick:{},resize:{_ in})
                    }
                }
            }
            ProjectTile(row:summary,folder:"科研",compact:true,open:{_ in},pin:{}).frame(width:745)
            ProjectTile(row:summary,folder:"科研",compact:false,open:{_ in},pin:{}).frame(width:330)
            DeskMasthead(date:today,season:"春季学期",completed:3,total:7,palette:theme,highlight:"09:00  ·  中国近现代思想史专题研究")
            HStack(spacing:44){
                PomodoroDial(remaining:3600,ratio:0,size:300,color:.blue,paused:false)
                PomodoroDial(remaining:1800,ratio:0.5,size:300,color:.blue,paused:true)
            }.padding()
            HStack(alignment:.top,spacing:16){
                CompletionMap(items:[sample],now:today,open:{_ in})
                TimeBalance(archive:Archive(items:[sample]),now:today)
            }
        }.frame(width:940).background(StudyPaper()).environment(\.deskTheme,theme).environment(\.colorScheme,scheme)
        let renderer=ImageRenderer(content:view)
        var rendered=false
        renderer.render{size,draw in
            let width=Int(size.width.rounded(.up))
            let height=Int(size.height.rounded(.up))
            guard width==940,height>350,height<1800,
                  let image=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return}
            draw(image)
            guard let pixels=image.data?.assumingMemoryBound(to:UInt8.self) else{return}
            var colors=Set<UInt32>()
            for p in stride(from:0,to:width*height,by:32) where pixels[p*4+3]>0 {
                let k=UInt32(pixels[p*4])*65536+UInt32(pixels[p*4+1])*256+UInt32(pixels[p*4+2])
                colors.insert(k)
            }
            rendered=colors.count>64
            print("Desk render passed \(scheme) \(width) x \(height), \(colors.count) sample colors")
        }
        precondition(rendered,"Dashboard bitmap failed")
    }
}
