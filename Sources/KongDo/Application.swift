import SwiftUI

@main struct KongDoApp:App {
    @StateObject private var store = Store()
    @AppStorage("appearance") var appearance=0
    init(){
        if CommandLine.arguments.contains("--smoke-test") || CommandLine.arguments.contains("--feed-test"){
            do {try Self.check();exit(0)} catch {print(error);exit(1)}
        }
    }
    var body:some Scene {
        Window("KongDo",id:"home"){
            Workspace(store:store).onAppear{QuickPanel.shared.register(store);store.installClock()
                if Storage.ready{HabitNotices.shared.update(store.data.habits ?? []);Alerts.shared.refresh(store.data.items);AppUpdateInstaller.acknowledgeLaunch()}}
        }.defaultSize(width:1220,height:800)
        .commands {
            CommandMenu("导航"){
                ForEach(Array(Module.allCases.enumerated()),id:\.offset){index,m in
                    Button(m.rawValue){store.module=m}.keyboardShortcut(KeyEquivalent(Character(String(index))))
                }
            }
            CommandGroup(after:.appInfo){
                Button("检查更新…"){AppUpdateWindow.shared.show()}
            }
        }
        MenuBarExtra {StatusMenu(store:store)} label:{ClockBadge(store:store)}
        Settings {
            Form {
                Picker("外观",selection:$appearance){
                    Text("跟随系统").tag(0)
                    Text("浅色").tag(1)
                    Text("深色").tag(2)
                }
                Section("快速添加"){
                    Text("⌥⌘K · 在其他应用中呼出输入框")
                    Text("试试“下周三下午两点开会，提前一小时提醒”").foregroundStyle(.secondary)
                }
                Section("本地数据"){
                    Text("每天首次修改前自动备份已有任务。备份包含任务和备注，请妥善保管。")
                    HStack {
                        Button("立即备份"){store.backup()}
                        Button("恢复备份…"){store.restore()}
                    }.disabled(store.database == nil)
                }
                Section("KongDo 1.9.0"){Button("检查更新…"){AppUpdateWindow.shared.show()}}
            }.formStyle(.grouped).frame(width:420,height:430)
        }
    }
    static func check() throws {
        if CommandLine.arguments.contains("--feed-test"){
            let release=try AppUpdateRelease.decode(Data(contentsOf:URL(fileURLWithPath:"latest.json")))
            try AppUpdateValidation.verify(URL(fileURLWithPath:release.filename),release:release)
            print("Verified live update feed and DMG")
            return
        }
        try Updater.testProgress()
        try planningChecks()
        calendarChecks()
        try boardChecks()
        try checkFocus()
        try habitChecks()
        checkDashboard()
        try goalChecks()
        try academicChecks()
        try exchangeChecks()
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
