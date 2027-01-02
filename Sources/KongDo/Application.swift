import SwiftUI

@main struct KongDoApp:App {
    @NSApplicationDelegateAdaptor(HomeWindow.self) private var homeDelegate
    @StateObject private var store = Store(deferred:true)
    @AppStorage("compactRail") private var compactRail=false
    @AppStorage("appearance") var appearance=0
    init(){
        if UserDefaults.standard.string(forKey:"palette")=="梅紫" {
            UserDefaults.standard.set(Palette.jade.rawValue,forKey:"palette")
        }
        if CommandLine.arguments.contains("--panel-check"){
            do {try menuPanelChecks();exit(0)} catch {print(error);exit(1)}
        }
        if CommandLine.arguments.contains("--desk-render"){
            deskRenderChecks(CommandLine.arguments.contains("--night") ? .dark:.light)
            exit(0)
        }
        if CommandLine.arguments.contains("--smoke-test") || CommandLine.arguments.contains("--feed-test"){
            do {try Self.check();exit(0)} catch {print(error);exit(1)}
        }
        if CommandLine.arguments.contains("--window-check"){
            DispatchQueue.main.asyncAfter(deadline:.now()+20){fatalError("No primary window")}
        }

    }
    var body:some Scene {
        Window("KongDo",id:"home"){
            StartupDesk(store:store).background(HomeWindowAnchor().frame(width:1,height:1))
        }.defaultSize(width:1220,height:800).restorationBehavior(.disabled).defaultLaunchBehavior(.presented)
        .commands {
            LibraryCommands(store:store)
            CommandMenu("导航"){
                Button("显示主窗口"){HomeWindow.present()}.keyboardShortcut("o",modifiers:[.command,.shift])
                Button(compactRail ? "恢复自动侧栏":"精简侧栏"){compactRail.toggle()}.keyboardShortcut("s",modifiers:[.control,.command])
                Button("提醒中心"){AlarmPanel.shared.show(store)}
                Divider()
                ForEach(Module.allCases){m in
                    Button(m.rawValue){store.module=m;HomeWindow.present()}.keyboardShortcut(KeyEquivalent(m.shortcut))
                }
            }
            CommandGroup(after:.appInfo){
                Button("检查更新…"){AppUpdateWindow.shared.show()}
            }
        }
        Settings {Preferences(store:store)}
    }
    @MainActor static func check() throws {
        if CommandLine.arguments.contains("--feed-test"){
            let release=try AppUpdateRelease.decode(Data(contentsOf:URL(fileURLWithPath:"latest.json")))
            try AppUpdateValidation.verify(URL(fileURLWithPath:release.filename),release:release)
            print("Verified live update feed and DMG")
            return
        }
        try Updater.testProgress()
        try planningChecks()
        calendarChecks()
        try navigationChecks()
        try todayPinChecks()
        try scheduleDraftChecks()
        try repeatPlanChecks()
        try alarmDeskChecks()
        try checkFocus()
        try habitChecks()
        checkDashboard()
        railLayoutChecks()
        try goalChecks()
        try academicChecks()
        try exchangeChecks()
        try stabilityTests()
        weekPlanChecks()
        calendarLookChecks()
        try captureChecks()
        dayPlanningChecks()
        try todayDeskChecks()
        try researchChecks()
        try ganttChecks()
        try resourceChecks()
        try projectReviewChecks()
        try subphaseChecks()
        try quickEntryChecks()
        try commandChecks()
        try flowChecks()
        try projectWorkspaceChecks()
        try projectAgendaChecks()
        try notebookChecks()
        workloadChecks()
        try revisionChecks()
        try deskChecks()
        try recessChecks()
        try allocationChecks()
        try dossierChecks()
        try journalChecks()
        try portfolioChecks()
        try facultyChecks()
        try facultyReviewChecks()
        try timetableChecks()
        try lessonSeriesChecks()
        semesterLedgerChecks()
        try courseFileChecks()
        try mergeChecks()
        try driveChecks()
        try editionChecks()
        try readingDeskChecks()
        try anniversaryChecks()
        let temp=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:temp)}
        let db=try Storage(temp)
        let list=Grouping(name:"科研")
        let now=Date()
        var t=Todo(title:"写作",list:list.id,due:now,labels:"书稿，专题",steps:[StepItem(title:"校对")])
        precondition(t.matches("today","",now:now) && t.matches("#专题","",now:now) && t.matches("week","校对",now:now))
        t.due=Calendar.current.date(byAdding:.day,value:1,to:now)
        precondition(t.matches("tomorrow","",now:now) && t.matches("week","",now:now))
        t.completed=now
        precondition(t.matches("done","",now:now) && !t.matches("week","",now:now))
        t.trashed=true
        precondition(t.matches("trash","",now:now) && !t.matches("done","",now:now))
        var data=Archive(groups:[list],items:[t])
        try db.write(data)
        let copy=try Storage(temp).read()
        precondition(copy==data)
        try db.backup(data,auto:true)
        let url=try FileManager.default.contentsOfDirectory(at:temp.appending(path:"Backups"),includingPropertiesForKeys:nil)[0]
        let restored=try JSONDecoder().decode(Archive.self,from:Data(contentsOf:url)).validated()
        precondition(restored==data)
        data.remove(list)
        precondition(data.items.first?.list==nil)
        print("Task filters, tags, search, trash, SQLite persistence, backups and update validation passed")
    }
}
