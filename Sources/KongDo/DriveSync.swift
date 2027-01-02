import Foundation

extension Archive {
    // Only finished sessions travel. Live timers and the current cycle belong to this Mac.
    var portable:Archive {
        var copy=self
        copy.focus=FocusBook(history:focus?.history ?? [])
        return copy
    }
}

// Each writer creates a new immutable snapshot. The filename identifies the
// revision and its parents so even simultaneous offline writes have distinct names.
struct DriveIndex {
    let folder:URL
    var parents=[UUID:[UUID]]()
    var files=[UUID:URL]()
    var heads:[UUID] {
        Set(parents.keys).subtracting(parents.values.flatMap{$0}).sorted{$0.uuidString<$1.uuidString}
    }
    init(_ folder:URL)throws {
        self.folder=folder
        let fm=FileManager.default
        guard try folder.resourceValues(forKeys:[.isDirectoryKey]).isDirectory==true else{throw Failure("同步文件夹不可用，请重新选择。")}
        for url in try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil) {
            let filename=url.lastPathComponent
            if filename.hasPrefix(".KongDo3-") && filename.hasSuffix(".icloud") {
                let actual=folder.appendingPathComponent(String(filename.dropFirst().dropLast(7)))
                try? fm.startDownloadingUbiquitousItem(at:actual)
                throw Failure("云盘版本尚未下载，请在访达中保留下载后重试。")
            }
            guard filename.hasPrefix("KongDo3-") else{continue}
            let parts=url.deletingPathExtension().lastPathComponent.dropFirst(8).components(separatedBy:"_")
            let ids=parts.compactMap{UUID(uuidString:$0)}
            guard url.pathExtension=="json",ids.count==parts.count,let id=ids.first,parents[id]==nil,
                  Set(ids).count==ids.count else{throw Failure("同步目录有重名或格式不明的版本，请检查访达中的冲突副本。")}
            parents[id]=Array(ids.dropFirst());files[id]=url
        }
        guard parents.values.joined().allSatisfy({parents[$0] != nil}),parents.isEmpty || !heads.isEmpty else{
            throw Failure("版本链尚不完整，请等待云盘下载，勿删除历史文件。")
        }
        guard Self.acyclic(parents) else{throw Failure("版本关系异常，未修改本机数据。")}
    }
    static func acyclic(_ links:[UUID:[UUID]])->Bool{
        var counts=links.mapValues{_ in 0}
        for parent in links.values.joined(){
            guard let n=counts[parent] else{return false}
            counts[parent]=n+1
        }
        var stack=counts.compactMap{$0.value==0 ? $0.key:nil}
        var visited=0
        while let id=stack.popLast(){
            visited+=1
            for parent in links[id] ?? [] {
                counts[parent,default:0]-=1
                if counts[parent]==0 {stack.append(parent)}
            }
        }
        return visited==links.count
    }
    func ancestors(_ id:UUID)->Set<UUID>{
        var result=Set<UUID>(),todo=[id]
        while let n=todo.popLast(){
            if result.insert(n).inserted {todo.append(contentsOf:parents[n] ?? [])}
        }
        return result
    }
    func common(_ a:UUID?,_ b:UUID)throws->UUID? {
        guard let a else{return nil}
        let both=ancestors(a).intersection(ancestors(b))
        let newest=both.subtracting(both.flatMap{parents[$0] ?? []})
        guard newest.count<=1 else{throw Failure("存在多个共同版本，请先在原设备核对并备份，未执行合并。")}
        return newest.first
    }
    func read(_ id:UUID?)throws->Archive {
        guard let id else{return Archive()}
        guard let file=files[id] else{throw Failure("上次同步的版本尚未到达，请等待下载或检查文件夹。")}
        let attrs=try file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.ubiquitousItemDownloadingStatusKey,.ubiquitousItemHasUnresolvedConflictsKey])
        guard attrs.isSymbolicLink != true,attrs.ubiquitousItemHasUnresolvedConflicts != true else{throw Failure("文件有冲突或是链接，请在访达中检查。")}
        if let status=attrs.ubiquitousItemDownloadingStatus,status != .current {
            try? FileManager.default.startDownloadingUbiquitousItem(at:file)
            throw Failure("正在等待 iCloud 下载最新版本，请稍后重试。")
        }
        guard attrs.isRegularFile==true else{throw Failure("同步文件无效。")}
        return try JSONDecoder().decode(Archive.self,from:Data(contentsOf:file)).validated()
    }
}

struct DrivePreview {
    let index:DriveIndex
    let branchCopy:Archive?
    let ancestorID:UUID?
    let ancestorData:Archive
    let original:Archive
    let base:UUID?
    let incoming:UUID?
    let merged:Archive
    let conflicts:[String]
    let changes:Int
    let remote:Archive
    let remaining:Int
    init(folder:URL,local:Archive,base:UUID?,preferIncoming:Bool)throws {
        let graph=try DriveIndex(folder)
        if let base,graph.files[base]==nil {throw Failure("找不到上次同步的版本，请等待云盘下载或核对文件夹。")}
        let heads=graph.heads
        // Incorporate one branch at a time. Always fast-forward before reconciling sibling branches.
        let next=heads.first{h in h != base && (base.map{graph.ancestors(h).contains($0)} ?? true)} ?? heads.first{$0 != base} ?? heads.first
        let ancestor=try next.flatMap{try graph.common(base,$0)}
        let from=try graph.read(ancestor)
        branchCopy = base != nil && base != ancestor && base != next ? try graph.read(base):nil
        ancestorID=ancestor;ancestorData=from
        let other=ancestor==next ? from:try graph.read(next)
        var merge=ArchiveMerge(preferIncoming:preferIncoming)
        let result=try merge.combine(from,local,other)
        self.index=graph;self.base=base;self.incoming=next;self.original=local
        self.remote=other;self.merged=result;self.changes=merge.changes;self.conflicts=merge.conflicts
        self.remaining=heads.filter{$0 != base && $0 != next}.count
    }
    var parents:[UUID] {
        var ids=[UUID]()
        if let incoming {ids.append(incoming)}
        if let base,let incoming,!index.ancestors(incoming).contains(base){ids.append(base)}
        return ids
    }
    var willWrite:Bool {incoming==nil || parents.count>1 || merged.portable != remote}
    func publish()throws->UUID {
        let fresh=try DriveIndex(index.folder)
        guard fresh.parents==index.parents else{throw Failure("云盘版本已变化，请重新预览。")}
        if let branchCopy,try fresh.read(base) != branchCopy {
            throw Failure("本机对应的云盘版本在预览后发生变化，请重新预览。")
        }
        if let ancestorID,ancestorID != incoming {
            guard try fresh.read(ancestorID)==ancestorData else{throw Failure("共同版本在预览后发生变化，已停止同步，请重新预览。")}
        }
        if let incoming {
            guard try fresh.read(incoming)==remote else{throw Failure("同步文件已变化，请重新预览。")}
            if !willWrite {return incoming}
        }
        let id=UUID()
        let key=([id]+parents).map(\.uuidString).joined(separator:"_")
        let url=index.folder.appendingPathComponent("KongDo3-"+key+".json")
        let portable=try merged.portable.validated()
        let bytes=try JSONEncoder().encode(portable)
        guard try JSONDecoder().decode(Archive.self,from:bytes).validated()==portable else{throw Failure("同步数据无法完整还原，未发布。")}
        try bytes.write(to:url,options:.atomic)
        guard try Data(contentsOf:url)==bytes else{throw Failure("同步文件写入校验失败，请检查云盘。")}
        return id
    }
}

func driveChecks()throws {
    let fm=FileManager.default
    let root=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {try? fm.removeItem(at:root)}
    let a=root.appendingPathComponent("A"),b=root.appendingPathComponent("B")
    try fm.createDirectory(at:a,withIntermediateDirectories:true)
    var local=Archive(items:[Todo(title:"原稿"),Todo(title:"讲义")])
    local.focus=FocusBook(active:FocusRun(kind:.up,title:"运行中",limit:0))
    let first=try DrivePreview(folder:a,local:local,base:nil,preferIncoming:false)
    let start=try first.publish()
    try fm.copyItem(at:a,to:b)
    let reader=try DrivePreview(folder:b,local:Archive(),base:nil,preferIncoming:false)
    precondition(!reader.willWrite && reader.merged.focus?.active==nil && reader.merged.items==local.items)
    var left=first.merged,right=reader.merged
    left.items[0].title="本机修订"
    right.items[1].title="另机修订"
    right.setLog(DayLog(morning:"讨论"),20261230)
    let x=try DrivePreview(folder:a,local:left,base:start,preferIncoming:false).publish()
    let y=try DrivePreview(folder:b,local:right,base:start,preferIncoming:false).publish()
    let stale=try DrivePreview(folder:a,local:left,base:x,preferIncoming:false)
    let remote=try DriveIndex(b).files[y]!
    try fm.copyItem(at:remote,to:a.appendingPathComponent(remote.lastPathComponent))
    do {_=try stale.publish();fatalError("stale preview accepted")}catch{}
    let join=try DrivePreview(folder:a,local:left,base:x,preferIncoming:false)
    precondition(join.parents.count==2 && join.conflicts.isEmpty && join.merged.logs.count==1 && join.merged.items.map(\.title)==["本机修订","另机修订"])
    let branch=try DriveIndex(a).files[x]!
    let originalBranch=try Data(contentsOf:branch)
    try JSONEncoder().encode(Archive()).write(to:branch,options:.atomic)
    do {_=try join.publish();fatalError("changed local branch accepted")}catch{}
    try originalBranch.write(to:branch,options:.atomic)
    let commonFile=try DriveIndex(a).files[start]!
    let prior=try Data(contentsOf:commonFile)
    try JSONEncoder().encode(Archive()).write(to:commonFile,options:.atomic)
    do {_=try join.publish();fatalError("changed common version accepted")}catch{}
    try prior.write(to:commonFile,options:.atomic)
    let merged=try join.publish()
    let graph=try DriveIndex(a)
    precondition(graph.heads==[merged] && join.merged.focus?.active==local.focus?.active)
    right.items[0].title="另一版"
    let keep=try DrivePreview(folder:a,local:right,base:y,preferIncoming:false)
    let accept=try DrivePreview(folder:a,local:right,base:y,preferIncoming:true)
    precondition(keep.conflicts.count==1 && keep.merged.items[0].title=="另一版" && accept.merged.items[0].title=="本机修订")
    let db=try Storage(root.appendingPathComponent("device"))
    try db.backup(right,auto:false)
    let file=try fm.contentsOfDirectory(at:db.folder.appendingPathComponent("Backups"),includingPropertiesForKeys:nil)[0]
    let saved=try JSONDecoder().decode(Archive.self,from:Data(contentsOf:file)).validated()
    precondition(saved==right)
    try fm.removeItem(at:graph.files[start]!)
    do {_=try DriveIndex(a);fatalError("incomplete version chain accepted")}catch{}
    print("Sync checks passed: two offline copies, concurrent branches, stale preview, conflict choices, backup, missing version and timer isolation")
}
