import SwiftUI

@MainActor final class HomeWindow:NSObject,NSApplicationDelegate {
    static weak var main:NSWindow?
    static var opener:OpenWindowAction?
    private static var wantsFront=false
    private static var checking=false
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{
        guard Self.opener != nil || Self.main != nil else{return true}
        Self.present()
        return false
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{false}
    static func present(){
        KongStatusItem.shared.close()
        wantsFront=true
        DispatchQueue.main.async {
            NSApp.unhide(nil)
            NSApp.activate(ignoringOtherApps:true)
            if let window=main,window.isVisible || window.isMiniaturized {
                front(window)
            }else{
                opener?(id:"home")
                DispatchQueue.main.asyncAfter(deadline:.now()+0.25){
                    if wantsFront,let window=main {front(window)}
                }
            }
        }
    }
    static func reachable(_ frame:NSRect,_ screens:[NSRect])->Bool{
        let title=NSRect(x:frame.minX,y:frame.maxY-32,width:frame.width,height:32)
        return screens.contains{screen in
            let visible=title.intersection(screen)
            return !visible.isNull && visible.width>=100 && visible.height>=16
        }
    }
    static func front(_ window:NSWindow){
        wantsFront=false
        if window.isMiniaturized {window.deminiaturize(nil)}
        if !window.styleMask.contains(.fullScreen),let screen=NSScreen.main,
           !reachable(window.frame,NSScreen.screens.map(\.visibleFrame)){
            let visible=screen.visibleFrame
            let width=min(visible.width,window.frame.width)
            let height=min(visible.height,window.frame.height)
            window.setFrame(NSRect(x:visible.midX-width/2,y:visible.maxY-height,width:width,height:height),display:true)
        }
        window.makeKeyAndOrderFront(nil)
        window.attachedSheet?.makeKeyAndOrderFront(nil)
    }
    static func attach(_ window:NSWindow,_ action:OpenWindowAction){
        main=window;opener=action
        DispatchQueue.main.async {
            guard main===window else{return}
            if wantsFront || !window.isMiniaturized {front(window)}
            if CommandLine.arguments.contains("--window-check"),!checking {
                checking=true
                check(window)
            }
        }
    }
    private static func check(_ window:NSWindow){
        DispatchQueue.main.asyncAfter(deadline:.now()+1){
            precondition(window.isVisible && reachable(window.frame,NSScreen.screens.map(\.visibleFrame)))
            if !CommandLine.arguments.contains("--recovery"){
                let bar=KongStatusItem.shared
                precondition(bar.installed)
                let now=Date()
                bar.render(now)
                let initial=bar.updates
                for _ in 0..<10000 {bar.render(now)}
                precondition(bar.updates==initial)
                print("Status item passed: 10000 unchanged refreshes, no additional button writes")
            }else{precondition(!KongStatusItem.shared.installed);print("Recovery launch passed: no status item")}
            window.orderOut(nil)
            precondition(!window.isVisible)
            present()
            DispatchQueue.main.asyncAfter(deadline:.now()+1){
                guard let active=main,active.isVisible else{fatalError("Hidden window not restored")}
                active.performClose(nil)
                DispatchQueue.main.asyncAfter(deadline:.now()+0.5){
                    let delegate=HomeWindow()
                    _=delegate.applicationShouldHandleReopen(NSApp,hasVisibleWindows:true)
                    DispatchQueue.main.asyncAfter(deadline:.now()+1.5){
                        guard let reopened=main,reopened.isVisible else{fatalError("Closed window not reopened")}
                        print("Home window passed: launch, hide, show, close, Dock reopen with other windows")
                        exit(0)
                    }
                }
            }
        }
    }
}

struct HomeWindowAnchor:NSViewRepresentable {
    @Environment(\.openWindow) private var open
    final class Probe:NSView{
        var attach:((NSWindow)->Void)?
        override func viewDidMoveToWindow(){
            super.viewDidMoveToWindow()
            if let window {attach?(window)}
        }
    }
    func makeNSView(context:Context)->Probe{
        let probe=Probe()
        let action=open
        probe.attach={HomeWindow.attach($0,action)}
        return probe
    }
    func updateNSView(_ nsView:Probe,context:Context){}
}

struct StartupDesk:View {
    @ObservedObject var store:Store
    @AppStorage("KongDo.starting") private var starting=false
    @Environment(\.openSettings) private var openSettings
    @State private var services=false
    var body:some View {
        Group{
            if store.loading {
                VStack(spacing:20){
                    StudyHeading("正在打开资料库","KONGDO")
                    Image(systemName:"books.vertical").font(.title)
                    Button("以恢复模式打开数据中心"){store.recoveryLaunch=true}
                    Button("在访达中显示资料库"){NSWorkspace.shared.open(Storage.root)}
                }.frame(maxWidth:.infinity,maxHeight:.infinity).background(StudyPaper())
                .onAppear{
                    if starting || NSEvent.modifierFlags.contains(.shift) || CommandLine.arguments.contains("--recovery"){
                        store.recoveryLaunch=true
                    }
                    starting=true
                    store.startLibrary()
                }
            }else{
                VStack(spacing:0){
                    if store.recoveryLaunch {
                        HStack{
                            Label("恢复模式 · 暂停自动提醒初始化",systemImage:"lifepreserver")
                            Spacer()
                            Button("打开清单"){store.module = .tasks;store.recoveryLaunch=false}
                        }.padding(12)
                    }
                    if CommandLine.arguments.contains("--window-check"){
                        Text("KongDo").frame(maxWidth:.infinity,maxHeight:.infinity)
                    }else{Workspace(store:store)}
                }.task(id:store.recoveryLaunch){
                    guard store.database != nil else{return}
                    if !store.recoveryLaunch && !services {
                        services=true
                        let settingsAction=openSettings
                        KongStatusItem.shared.install(store){NSApp.activate(ignoringOtherApps:true);settingsAction()}
                        Alerts.shared.prepare()
                        QuickPanel.shared.register(store)
                        store.installClock()
                        Alerts.shared.connect(store)
                        HabitNotices.shared.update(store.data.habits ?? [])
                        Alerts.shared.refresh(store.data.items)
                    }
                    try? await Task.sleep(for:.milliseconds(600))
                    guard !Task.isCancelled,Storage.ready else{return}
                    AppUpdateInstaller.acknowledgeLaunch()
                    starting=false
                }
            }
        }.frame(minWidth:1024,minHeight:680)
    }
}
