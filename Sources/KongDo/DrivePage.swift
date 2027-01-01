import SwiftUI

struct DrivePage:View {
    @ObservedObject var store:Store
    @AppStorage("driveFolder3") private var folder=""
    @AppStorage("driveStamp3") private var stamp=""
    @State private var preview:DrivePreview?
    @State private var prefer=false
    @State private var working=false
    @State private var notice=""
    @State private var confirm=false
    private var cursorKey:String {"driveBase3:"+(store.database?.libraryID ?? "")+":"+folder}
    private var base:UUID? {UserDefaults.standard.string(forKey:cursorKey).flatMap{UUID(uuidString:$0)}}
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16){
                StudyHeading("iCloud 云盘同步","KONGDO  ·  SYNC")
                VStack(alignment:.leading,spacing:12){
                    Text("在每台 Mac 上选择 iCloud 云盘中的同一个专用文件夹。离线可照常编辑，联网后先等待访达下载完成，再点击「预览同步」。")
                    Text("同步文件是未加密的 JSON，含日志、个人反思、内部备注和附件路径。请使用不共享的私人文件夹。附件原件、复制件、运行中的计时与设置不随文件传输。").foregroundStyle(.secondary)
                    HStack{
                        Button(folder.isEmpty ? "选择同步文件夹…":"更换文件夹…"){choose()}
                        if !folder.isEmpty {
                            Button("在访达中查看"){NSWorkspace.shared.open(URL(fileURLWithPath:folder))}
                            Button("断开"){folder="";stamp="";preview=nil;notice="已断开，文件保留在原位置。"}
                            Spacer()
                            Button("预览同步"){prefer=false;load(false)}.buttonStyle(.borderedProminent)
                        }
                    }
                    if !folder.isEmpty {
                        Text(folder).font(.caption).textSelection(.enabled)
                        Text(stamp.isEmpty ? "本次连接尚未同步":"上次本机操作 · "+stamp).foregroundStyle(.secondary)
                    }
                }.deskCard()
                if working {ProgressView("正在核对版本…")}
                if !notice.isEmpty {Text(notice).textSelection(.enabled)}
                if let p=preview {summary(p)}
                Text("断开不会删除云盘版本。每次有改动会新增完整快照，请预留空间并保留版本文件及原名。写入文件夹后，上传和下载由访达管理。").font(.caption).foregroundStyle(.secondary)
            }.padding(22)
        }.disabled(working)
        .alert("备份本机数据并同步？",isPresented:$confirm){
            Button("取消",role:.cancel){}
            Button("确认同步"){if let p=preview {apply(p)}}
        }message:{
            Text("将应用预览中的变更并清空本次会话的撤销记录。同步文件未加密，请确认所选文件夹为私人目录。")
        }
    }
    private func summary(_ p:DrivePreview)->some View {
        VStack(alignment:.leading,spacing:12){
            Text(p.incoming==nil ? "首次写入此文件夹":p.willWrite ? "合并并生成新版本":"使用已有版本").font(.folio(20))
            Text("本机："+p.original.countsForTransfer()).font(.callout)
            Text("合并后："+p.merged.countsForTransfer()).font(.callout)
            Text("本机将更新 \(p.changes) 条，冲突 \(p.conflicts.count) 条。")
            Text("任务 \(p.original.items.count) → \(p.merged.items.count)　日志 \(p.original.logs.count) → \(p.merged.logs.count)　成果 \(p.original.records.count) → \(p.merged.records.count)　专注记录 \(p.merged.focus?.history.count ?? 0)")
            if let id=p.incoming {Text("读取版本 "+String(id.uuidString.prefix(8))).font(.caption)}
            if !p.conflicts.isEmpty {
                Text("以下条目两端均有变动，包含删除与编辑冲突。选择适用于本批全部冲突。").foregroundStyle(.orange)
                Text(p.conflicts.joined(separator:"\n")).textSelection(.enabled)
                Picker("冲突处理",selection:Binding(get:{prefer},set:{v in prefer=v;load(v)})){
                    Text("保留本机").tag(false)
                    Text("采用传入版本").tag(true)
                }.pickerStyle(.segmented).frame(width:380)
            }
            if p.remaining>0 {Text("另有 \(p.remaining) 个离线分支，本次完成后请再次预览。").foregroundStyle(.orange)}
            Button("备份并同步…"){confirm=true}.buttonStyle(.borderedProminent)
        }.deskCard()
    }
    private func choose(){
        let panel=NSOpenPanel()
        panel.canChooseFiles=false;panel.canChooseDirectories=true;panel.canCreateDirectories=true
        panel.prompt="选择专用文件夹"
        guard panel.runModal() == .OK,let url=panel.url else{return}
        folder=url.resolvingSymlinksInPath().path
        stamp="";preview=nil;notice="仅已选择文件夹，尚未传输数据。请确认它位于 iCloud 云盘。"
    }
    private func load(_ incoming:Bool){
        let path=folder,snapshot=store.data,last=base
        working=true;preview=nil;notice=""
        Task {
            defer{working=false}
            do {
                let p=try await Task.detached(priority:.userInitiated){
                    try DrivePreview(folder:URL(fileURLWithPath:path),local:snapshot,base:last,preferIncoming:incoming)
                }.value
                guard path==folder,snapshot==store.data else{throw Failure("本机数据已变化，请重新预览。")}
                preview=p
            } catch {notice=error.localizedDescription}
        }
    }
    private func apply(_ p:DrivePreview){
        guard let db=store.database,p.original==store.data,p.base==base,p.index.folder.path==folder else{
            preview=nil;notice="本机或目录已变化，请重新预览。";return
        }
        working=true
        Task {
            defer {working=false;preview=nil}
            do {
                _=try db.integrity()
                try db.backup(p.original,auto:false)
                let id=try await Task.detached(priority:.userInitiated){try p.publish()}.value
                guard p.original==store.data,p.index.folder.path==folder,p.base==base else{
                    throw Failure("版本已写入，期间本机发生更改，未覆盖本机。请重新预览。")
                }
                guard store.commit(p.merged,history:EditHistory()) else{throw Failure("本机提交失败，请检查备份后重新同步。")}
                UserDefaults.standard.set(id.uuidString,forKey:cursorKey)
                store.listSelection=nil
                stamp=Date().formatted(date:.abbreviated,time:.standard)
                notice=(p.willWrite ? "已写入同步文件夹，请在访达确认上传进度。":"已核对并应用文件夹版本。")+(p.remaining>0 ? "尚有离线分支，请再次预览。":"")
            } catch {notice=error.localizedDescription}
        }
    }
}
