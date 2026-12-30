import SwiftUI

struct MaterialCenter:View {
    @ObservedObject var store:Store
    @State private var query=""
    @State private var filter=0
    @State private var editing:Todo?
    var body:some View {
        let root=store.database?.folder ?? Storage.root
        let tasks=store.data.items.filter{!$0.trashed && !$0.materials.isEmpty}
        return VStack(alignment:.leading,spacing:15){
            HStack{
                Picker("范围",selection:$filter){
                    Text("全部").tag(0)
                    Text("本机复制件").tag(1)
                    Text("关联原件").tag(2)
                    Text("网页").tag(3)
                }.pickerStyle(.segmented).labelsHidden().frame(width:360)
                TextField("搜索任务、题名或地址",text:$query)
                Button("打开附件库"){
                    let dir=root.appending(path:"Attachments")
                    do {try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);NSWorkspace.shared.open(dir)}
                    catch {store.message=error.localizedDescription}
                }
            }
            Text("汇总清单中的附件与网页。打开所属任务的「资料」页可重新关联或移除，原文件会保留。").foregroundStyle(.secondary)
            ScrollView{
                LazyVStack(alignment:.leading,spacing:12){
                    if tasks.isEmpty {ContentUnavailableView("暂无附件",systemImage:"paperclip")}
                    ForEach(tasks){t in
                        ForEach(t.materials){r in
                            let url=r.location(root)
                            let web=url?.isFileURL==false
                            let category=web ? 3:r.managed ? 1:2
                            if (filter==0 || filter==category) && (query.isEmpty || [t.title,r.name,r.address].joined(separator:" ").localizedStandardContains(query)){
                                HStack(spacing:14){
                                    Image(systemName:web ? "globe":r.managed ? "doc.fill":"paperclip").font(.title2).foregroundStyle(Color.accentColor)
                                    VStack(alignment:.leading,spacing:4){
                                        Text(r.name).font(.folio(16)).lineLimit(1)
                                        Text((web ? "网页":r.managed ? "本机复制件":"关联原件")+" · "+t.title).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    if !web {Button("定位"){open(url,true)}}
                                    Button("打开"){open(url,false)}
                                    Button("所属任务"){editing=t}
                                }.deskCard()
                            }
                        }
                    }
                }.padding(3)
            }
        }.padding(20).sheet(item:$editing){t in TaskSheet(store:store,original:t)}
    }
    private func open(_ address:URL?,_ reveal:Bool){
        guard let address else{store.message="地址无效，请在所属任务中重新关联。";return}
        if address.isFileURL {
            let file=address.resolvingSymlinksInPath()
            guard MaterialRef.accepts(file),(try? file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile)==true else{
                store.message="原文件不可用，请在所属任务中重新关联。";return
            }
            if reveal {NSWorkspace.shared.activateFileViewerSelecting([file]);return}
            if !NSWorkspace.shared.open(file){store.message="无法打开文件。"}
        } else if !NSWorkspace.shared.open(address){store.message="无法打开网页。"}
    }
}
