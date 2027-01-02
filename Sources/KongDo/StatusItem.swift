import SwiftUI

/// Keep the status button independent of SwiftUI scene invalidations.
@MainActor final class KongStatusItem:NSObject,NSPopoverDelegate {
    static let shared=KongStatusItem()
    private var item:NSStatusItem?
    private let panel=NSPopover()
    private weak var store:Store?
    private var tick:Timer?
    private var last:String?
    private var settings:(()->Void)?
    private(set) var updates=0
    var installed:Bool {item?.button != nil}
    func install(_ store:Store,settings:@escaping()->Void){
        self.store=store;self.settings=settings
        guard item==nil else{return}
        let status=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item=status
        status.button?.target=self
        status.button?.action=#selector(toggle(_:))
        status.button?.toolTip="KongDo"
        panel.behavior = .transient
        panel.delegate=self
        render(Date())
        tick=Timer.scheduledTimer(withTimeInterval:1,repeats:true){[weak self] _ in
            Task{@MainActor in self?.render(Date())}
        }
    }
    static func label(_ run:FocusRun?,_ day:Anniversary?,_ now:Date)->String{
        let timer=run.map{($0.since==nil ? "Ⅱ ":$0.kind.rest ? "休 ":"")+$0.display(now)}
        return [timer,day?.distance(now)].compactMap{$0}.joined(separator:" · ")
    }
    func render(_ now:Date){
        guard let button=item?.button,let store else{return}
        let pin=UserDefaults.standard.bool(forKey:"pinDaysInBar") ? store.data.pinned:nil
        let value=Self.label(store.book.active,pin,now)
        guard value != last else{return}
        let changeMode=last?.isEmpty != value.isEmpty
        last=value;updates+=1
        if changeMode {
            let icon=NSImage(systemSymbolName:"checkmark.circle",accessibilityDescription:"KongDo")
            icon?.isTemplate=true
            button.image=value.isEmpty ? icon:nil
            button.imagePosition=value.isEmpty ? .imageOnly:.noImage
            button.font=NSFont.monospacedDigitSystemFont(ofSize:13,weight:.regular)
        }
        button.title=value
    }
    @objc private func toggle(_ sender:NSStatusBarButton){
        if panel.isShown {close();return}
        guard let store else{return}
        let view=MenuClockPanel(store:store,openSettings:{[weak self] in
            self?.close()
            DispatchQueue.main.async {self?.settings?()}
        })
        panel.contentViewController=NSHostingController(rootView:view)
        panel.contentSize=NSSize(width:312,height:554)
        panel.show(relativeTo:sender.bounds,of:sender,preferredEdge:.minY)
    }
    func close(){if panel.isShown {panel.performClose(nil)}}
    func popoverDidClose(_ notification:Notification){panel.contentViewController=nil}
}
