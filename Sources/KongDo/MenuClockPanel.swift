import SwiftUI

struct MenuClockPanel:View {
    @ObservedObject var store:Store
    var openSettings:(()->Void)?=nil
    @AppStorage("appearance") private var appearance=0
    @AppStorage("quietFocus") private var quiet=false
    @AppStorage("focusWork") private var minutes=60
    @State private var tab=2
    @State private var showDays=false
    @State private var date=Date()
    @State private var filter="today"
    @AppStorage("palette") private var palette=Palette.jade
    private var blue:Color {palette.tint}
    var body:some View {
        VStack(spacing:0){
            if let d=store.data.pinned,!showDays {DayRibbon(entry:d,compact:true){showDays=true}}
            Group {
                if showDays {DayManager(store:store){showDays=false}} else {
                switch tab {
                case 0: tasks
                case 1: calendar
                case 3: settings
                default: FocusRoom(store:store,compact:true,manageDays:{showDays=true},immersive:.constant(false))
                }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
            HStack(spacing:0){
                icon(0,"checkmark.square.fill","清单")
                icon(1,"calendar","日历")
                icon(2,"record.circle","专注")
                icon(3,"gearshape.fill","设置")
                Divider().frame(height:20)
                Button{HomeWindow.present()}label:{
                    Image(systemName:"macwindow").font(.system(size:19,weight:.medium))
                        .frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
                }.buttonStyle(.plain).help("显示主窗口 · ⇧⌘O").accessibilityLabel("显示主窗口")
            }.frame(height:48)
        }.frame(width:312,height:554)
        .background(Color(nsColor:.textBackgroundColor))
        .tint(blue)
        .environment(\.deskTheme,palette)
        .preferredColorScheme(appearance==0 ? nil:appearance==1 ? .light:.dark)
        .onAppear{tab=2;date=Date();store.installClock()}
        .onDisappear{tab=2;showDays=false}
    }
    private func icon(_ index:Int,_ symbol:String,_ label:String)->some View {
        Button{showDays=false;tab=index}label:{
            Image(systemName:symbol).font(.system(size:index==2 ? 23:19,weight:.semibold))
                .foregroundStyle(tab==index ? blue:Color.secondary.opacity(0.55))
                .frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
        .accessibilityAddTraits(tab==index ? .isSelected:[])
    }
    private func heading(_ title:String,_ module:Module)->some View {
        HStack{
            Text(title).font(.system(size:18,weight:.semibold))
            Spacer()
            Button{store.module=module;HomeWindow.present()}label:{
                Image(systemName:"arrow.up.right.square").font(.title3)
            }.buttonStyle(.plain).help("在主窗口打开")
        }
    }
    private var tasks:some View {
        let due=store.data.items.filter{$0.matches(filter,"",now:Date())}
        return VStack(spacing:14){
            heading("清单",.tasks)
            Picker("查看",selection:$filter){
                Text("今天").tag("today")
                Text("逾期").tag("late")
                Text("收集箱").tag("inbox")
            }.labelsHidden().pickerStyle(.segmented)
            rows(due,today:filter=="today")
            Button("快速添加",systemImage:"plus"){QuickPanel.shared.show()}.disabled(store.database==nil)
        }.padding(16)
    }
    private var calendar:some View {
        let items=store.data.items.filter{t in
            !t.trashed && t.completed==nil && (t.due.map{Civil.cal.isDate($0,inSameDayAs:date)} ?? false)
        }
        return VStack(spacing:10){
            heading("日历",.calendar)
            DatePicker("日期",selection:$date,displayedComponents:.date).labelsHidden().datePickerStyle(.graphical)
            HStack{
                Text("待办 · \(items.count)").foregroundStyle(.secondary)
                Spacer()
                Button("今天"){date=Date()}
            }
            rows(items)
        }.padding(16)
    }
    private func rows(_ items:[Todo],today:Bool=false)->some View {
        let now=Date()
        let ordered=items.sorted{($0.due ?? .distantFuture)<($1.due ?? .distantFuture)}
        return ScrollView{
            LazyVStack(alignment:.leading,spacing:14){
                if items.isEmpty {Text("暂无待办").foregroundStyle(.secondary).padding(.vertical)}
                ForEach(today ? ordered.pinsFirst(now):ordered){t in
                    HStack{
                        Button{store.data.setCompleted([t.id],true)}label:{Image(systemName:"circle")}.help("标记完成")
                        VStack(alignment:.leading,spacing:4){
                            Text(t.title).lineLimit(2)
                            if !t.scheduleText.isEmpty {Text(t.scheduleText).font(.caption).foregroundStyle(.secondary)}
                        }
                        Spacer()
                        if today {
                            let pinned=t.isPinned(now)
                            Button{store.adjustTask(t.id){$0.todayPin=pinned ? nil:Habit.key(now)}}label:{
                                Image(systemName:pinned ? "pin.fill":"pin").foregroundStyle(pinned ? Color.orange:Color.secondary)
                            }.help(pinned ? "取消置顶":"置顶")
                        }
                        Button{store.focusLink=t.id;store.focusMode = .tomato;tab=2}label:{
                            Image(systemName:"timer").foregroundStyle(blue)
                        }.disabled(store.book.active != nil).help("关联此任务")
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal,2)
        }
    }
    private var settings:some View {
        VStack(alignment:.leading,spacing:22){
            Text("计时设置").font(.system(size:18,weight:.semibold))
            Button("倒数纪念日",systemImage:"calendar.badge.clock"){showDays=true}
            Stepper("番茄时长 · \(minutes) 分钟",value:$minutes,in:1...720)
            Toggle("关闭结束提示音",isOn:$quiet).onChange(of:quiet){store.scheduleClock()}
            Text("时长调整从下一轮生效。收起面板不会暂停计时。").font(.callout).foregroundStyle(.secondary)
            Divider()
            Button("全部设置",systemImage:"gearshape"){openSettings?()}
            Button("打开 KongDo"){HomeWindow.present()}
            Spacer()
            Button("退出 KongDo"){NSApp.terminate(nil)}
        }.padding(18)
    }
}

@MainActor func menuPanelChecks()throws {
    _=NSApplication.shared
    let screen=NSRect(x:0,y:0,width:1280,height:800)
    precondition(!HomeWindow.reachable(NSRect(x:1500,y:0,width:1100,height:700),[screen]))
    precondition(!HomeWindow.reachable(NSRect(x:0,y:400,width:1100,height:700),[screen]))
    precondition(HomeWindow.reachable(NSRect(x:10,y:50,width:1100,height:700),[screen]))
    let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {try? FileManager.default.removeItem(at:root)}
    let store=Store(folder:root)
    guard store.database != nil else{throw Failure("测试库不可用")}
    let sample=MarkdownNote(title:"讲稿",source:"# 孔子\n**仁**\n"+MarkdownNote.table)
    store.snapshot.putNote(sample)
    let leaf=NSHostingView(rootView:MarkdownLeaf(store:store,note:sample,visit:{_ in}).frame(width:720,height:540))
    precondition(leaf.fittingSize.width>=520)
    for width:CGFloat in [234,260,335] {
        let browser=NoteBrowser(store:store,scope:.constant(NoteScope()),selected:.constant(sample.id),list:[sample],create:{},load:{},trash:{},remove:{_ in})
        let host=NSHostingView(rootView:browser.frame(width:width,height:580))
        let measured=host.fittingSize
        precondition(measured.width==width && measured.height==580)
    }
    print("Note browser host passed: 234, 260 and 335 points")
    let editor=LiveMarkdownEditor(text:.constant(sample.source),live:true,cursor:NoteCursor())
    let view=NSTextView(frame:NSRect(x:0,y:0,width:500,height:300))
    view.string=sample.source
    view.setSelectedRange(NSRange(location:5,length:0))
    editor.makeCoordinator().paint(view)
    precondition(view.string==sample.source)
    let heading=view.textStorage?.attribute(.font,at:2,effectiveRange:nil) as? NSFont
    precondition((heading?.pointSize ?? 0)>16)
    let cursor=NoteCursor()
    cursor.view=view
    view.setSelectedRange(NSRange(location:2,length:2))
    cursor.format("**","**")
    precondition(view.string.hasPrefix("# **孔子**") && view.selectedRange()==NSRange(location:4,length:2))
    let picture=NSImage(size:NSSize(width:120,height:60))
    precondition(NotePlate.measure(picture,240)==NSSize(width:240,height:120))
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:40,pixelsHigh:20,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let png=bitmap.representation(using:.png,properties:[:])!
    let imageText="![图](kongdo-image:test)\n正文"
    let live=LiveMarkdownEditor(text:.constant(imageText),live:true,cursor:NoteCursor(),images:["test":png],scales:.constant(["test":50]))
    let canvas=NSTextView(frame:NSRect(x:0,y:0,width:500,height:400))
    canvas.string=imageText
    let coordinator=live.makeCoordinator()
    coordinator.paint(canvas)
    precondition(coordinator.plates.count==1 && canvas.string==imageText)
    let plate=coordinator.plates[0]
    precondition(plate.superview===canvas && abs(plate.frame.width*2-plate.maximum)<1)
    let report=NotePrint(note:MarkdownNote(title:"导出测试",source:"# 史料\n**原文**\n"+imageText+"\n"+MarkdownNote.table,pictures:["test":png]))
    try JournalFile.word([],report).write(to:URL(fileURLWithPath:"note-test.docx"))
    let output=try report.pdf()
    guard let provider=CGDataProvider(data:output as CFData),let pdf=CGPDFDocument(provider),pdf.numberOfPages>0 else{throw Failure("笔记 PDF 无法打开")}
    let gridEditor=LiveMarkdownEditor(text:.constant(MarkdownNote.table),live:true,cursor:NoteCursor(),tableChange:{_,_ in})
    let gridDelegate=gridEditor.makeCoordinator()
    canvas.string=MarkdownNote.table
    gridDelegate.paint(canvas)
    precondition(gridDelegate.tables.count==1 && canvas.string==MarkdownNote.table)
    print("Notebook PDF and inline table layout passed")
    print("Notebook inline image layout passed")
    let longText=String(repeating:"中国思想史 · **校勘**\n",count:4000)
    let longView=NSTextView(frame:NSRect(x:0,y:0,width:700,height:420))
    longView.string=longText
    let delegate=editor.makeCoordinator()
    delegate.paint(longView)
    let position=NSRange(location:1002,length:0)
    let accepted=delegate.textView(longView,shouldChangeTextIn:position,replacementString:"甲")
    longView.textStorage?.replaceCharacters(in:position,with:"甲")
    delegate.textDidChange(Notification(name:NSText.didChangeNotification,object:longView))
    precondition(accepted && delegate.lastRegion.length<80 && NSLocationInRange(position.location,delegate.lastRegion))
    print("Incremental layout passed: \(delegate.lastRegion.length) of \(longView.string.utf16.count) UTF16 units")
    let unicode="😀甲乙\n# 文献\n新的段落"
    longView.string=unicode
    delegate.line=nil
    delegate.paint(longView)
    let insertion=NSRange(location:8,length:0)
    _=delegate.textView(longView,shouldChangeTextIn:insertion,replacementString:"史")
    longView.textStorage?.replaceCharacters(in:insertion,with:"史")
    delegate.textDidChange(Notification(name:NSText.didChangeNotification,object:longView))
    let visible=longView.textStorage?.attribute(.font,at:8,effectiveRange:nil) as? NSFont
    precondition(visible != nil && visible!.pointSize>editor.typography.size)
    print("Unicode paragraph formatting passed")

    print("Notebook live editor and layout checks passed")
    let picker=NSHostingView(rootView:SchedulePicker(task:Todo(title:"测试日期")){_ in})
    precondition(picker.fittingSize==NSSize(width:332,height:550))
    let host=NSHostingView(rootView:MenuClockPanel(store:store))
    let size=host.fittingSize
    precondition(size.width==312 && size.height==554)
    let now=Date()
    var clock=FocusBook(active:FocusRun(kind:.tomato,title:"测试",limit:3600,since:now))
    clock.active?.pause(now.addingTimeInterval(90))
    store.snapshot.focus=clock
    precondition(host.fittingSize==size && store.book.active?.display(now.addingTimeInterval(120))=="58:30")
    store.snapshot.saveDay(Anniversary(name:"交稿",day:20271231),pin:true)
    precondition(host.fittingSize==size)
    let other=NSHostingView(rootView:FocusRoom(store:store,immersive:.constant(false)))
    precondition(other.fittingSize.width>=800 && store.book.active?.seconds==90)
    store.finishClock()
    precondition(store.book.history.count==1 && store.book.active==nil)
    print("Menu panel checks passed: 312 x 554, shared paused timer, main window and single history entry")
}
