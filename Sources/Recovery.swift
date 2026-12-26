import Foundation
import Darwin

// The journal references verified, content-addressed blobs in the same vault.
// A pending record survives interruption and can be inspected on the next launch.
struct Recovery: Codable {
    var id=UUID().uuidString
    var date=Date()
    let root:String
    var before:Tree
    var after:Tree
    var modes:[String:UInt16]
    var pending=true
    var branch:String?
    var git:GitPoint?
    var reason:String?
    var failure:String?
    var paths:[String] {changed(before,after)}
}

private let unsafeFile=Problem("文件已变化、路径不安全或没有写入权限。请检查项目后重试。")
private let stale=Problem("预览后项目已有变动。请重新生成预览。")

// Walk each component with no-follow descriptors. Only rebuild missing
// subdirectories for restores. Never follow a link or replace an untracked entry.
private func withParent<T>(_ root:String,_ path:String,create:Bool=false,_ body:(Int32,String)throws->T) throws -> T {
    let parts=path.components(separatedBy:"/")
    guard validPath(path),!parts.contains(where:{$0.hasPrefix(".")}) else {throw unsafeFile}
    let flags=O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC
    var dir=open("/",flags)
    guard dir>=0 else {throw unsafeFile}
    defer {close(dir)}
    let prefix=root.split(separator:"/").map(String.init)
    for (i,part) in (prefix+Array(parts.dropLast())).enumerated() {
        var next=openat(dir,part,flags)
        if next<0,errno==ENOENT,create,i>=prefix.count,mkdirat(dir,part,0o700)==0 {next=openat(dir,part,flags)}
        guard next>=0 else {throw unsafeFile}
        close(dir);dir=next
    }
    return try body(dir,parts.last!)
}

@discardableResult
private func verifyEntry(_ dir:Int32,_ name:String,_ key:String?) throws -> UInt16 {
    var st=stat()
    if fstatat(dir,name,&st,AT_SYMLINK_NOFOLLOW) != 0 {
        guard errno==ENOENT,key==nil else {throw unsafeFile}
        return 0o600
    }
    guard let key,(st.st_mode&S_IFMT)==S_IFREG,st.st_nlink==1,st.st_size<=2*1024*1024,
          st.st_uid==geteuid(),st.st_mode&0o7000==0 else {throw unsafeFile}
    let fd=openat(dir,name,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
    guard fd>=0 else {throw unsafeFile}
    let file=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
    defer {try? file.close()}
    var actual=stat()
    guard fstat(fd,&actual)==0,actual.st_ino==st.st_ino,actual.st_dev==st.st_dev,
          digest(try file.read(upToCount:2*1024*1024+1) ?? Data())==key else {throw stale}
    return st.st_mode&0o777
}

extension History {
    func recoveryFolder(_ root:String)->URL {home.child("Backups").child(digest(Data(root.utf8)))}
    func lastRecovery(_ root:String) throws -> Recovery? {
        let file=recoveryFolder(root).child("latest.json")
        guard file.exists else {return nil}
        let record=try JSONDecoder().decode(Recovery.self,from:Data(contentsOf:file))
        guard record.root==root,record.paths.allSatisfy(validPath) else {throw unsafeFile}
        return record
    }
    func reverse(_ b:Book,_ live:Tree,resume:Bool=false) throws ->Proposal {
        guard let record=try lastRecovery(b.root) else {throw Problem("当前项目没有可恢复的备份。")}
        if resume && !record.pending {throw stale}
        guard record.branch==branch(b.root),record.git==nil || record.git==gitPoint(b.root) else {throw Problem(L("请先切回原分支","Switch back to the original branch"))}
        let rules=try CaptureRules(b.root,settings())
        var output=live,views=[String:Comparison]()
        for f in record.paths {
            guard rules.permitsExport(f) else {throw unsafeFile}
            if resume {
                guard live[f]==record.before[f] || live[f]==record.after[f] else {throw stale}
                if live[f] != record.after[f] {
                    output[f]=record.after[f]
                    views[f]=try compare(live[f],output[f])
                }
                continue
            }
            if record.pending && live[f]==record.before[f] {
                try withParent(b.root,f){try verifyEntry($0,$1,live[f]);return ()}
                continue
            }
            guard live[f]==record.after[f] else {throw Problem("上次写入后文件又有编辑，已阻止覆盖。")}
            output[f]=record.before[f]
            views[f]=views.count<50 ? try compare(live[f],output[f]) : Comparison(status:"超出前 50 项，仅列出路径")
        }
        return Proposal(current:live,result:output,conflicts:[],name:resume ? L("继续中断的写入","Resume interrupted write"):(record.pending ? "恢复中断的写入":"恢复备份"),diffs:views,root:b.root,mode:.redo,backupID:record.id,resume:resume,modes:record.modes)
    }

    private func replace(_ root:String,_ f:String,_ from:String?,_ to:String?,_ mode:UInt16) throws {
        let data=try to.map{try blob($0)}
        try withParent(root,f,create:from==nil && to != nil) {dir,name in
            let temp=".rewind-"+UUID().uuidString
            if let data {
                let fd=openat(dir,temp,O_CREAT|O_EXCL|O_WRONLY|O_NOFOLLOW,0o600)
                guard fd>=0 else {throw unsafeFile}
                let file=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
                do {
                    try file.write(contentsOf:data)
                    guard fchmod(fd,mode&0o777)==0 else {throw unsafeFile}
                    try file.synchronize()
                    try file.close()
                    try verifyEntry(dir,temp,to)
                    try verifyEntry(dir,name,from)
                } catch {unlinkat(dir,temp,0);throw error}
                let flag=from==nil ? RENAME_EXCL:RENAME_SWAP
                guard renameatx_np(dir,temp,dir,name,UInt32(flag))==0 else {
                    unlinkat(dir,temp,0);throw unsafeFile
                }
            } else {
                try verifyEntry(dir,name,from)
                guard renameatx_np(dir,name,dir,temp,UInt32(RENAME_EXCL))==0 else {throw unsafeFile}
            }
            if from != nil {
                // Verify the displaced inode as well, in case an editor raced the swap.
                do {try verifyEntry(dir,temp,from)}
                catch {
                    _=renameatx_np(dir,temp,dir,name,UInt32(to==nil ? RENAME_EXCL:RENAME_SWAP))
                    throw error
                }
                guard unlinkat(dir,temp,0)==0 else {throw unsafeFile}
            }
            try verifyEntry(dir,name,to)
        }
    }

    func apply(_ plan:Proposal,_ source:Book, afterWrite:((Int)throws->Void)?=nil) throws ->Book {
        let root=source.root, paths=changed(plan.current,plan.result)
        guard plan.mode != .undo || (plan.context==branch(root) && plan.git==gitPoint(root) && paths.allSatisfy({plan.caution[$0]==nil || plan.approved.contains($0)})) else {throw Problem(L("分支变化或归属不明，请重新确认","Review uncertain paths or branch changes"))}
        guard plan.conflicts.isEmpty else {throw Problem("有冲突或没有可导出的文件。")}
        guard !plan.forward,plan.root==root,plan.mode == .undo || plan.mode == .redo,
              !paths.isEmpty || plan.mode == .redo else {throw Problem("没有可应用的变化")}
        try ready()
        let folder=recoveryFolder(root)
        try folder.folder()
        guard folder.resolvingSymlinksInPath().path==folder.path else {throw unsafeFile}
        let lock=open(folder.child("lock").path,O_WRONLY|O_CREAT|O_NOFOLLOW,0o600)
        guard lock>=0 else {throw unsafeFile}
        defer {close(lock)}
        guard flock(lock,LOCK_EX|LOCK_NB)==0 else {throw Problem("另一个恢复操作正在进行。")}
        let book=try self.book(URL(fileURLWithPath:root))
        guard book.root==root,book.recording==nil,!book.frames.contains(where:{$0.turn?.state=="记录中"}) else {
            throw Problem("请先结束正在记录的任务。")
        }
        let previous=try lastRecovery(root)
        if plan.mode == .redo {
            guard previous != nil,previous?.id==plan.backupID,
                  try reverse(book,plan.current,resume:plan.resume).result==plan.result else {throw stale}
        } else if previous?.pending==true {throw Problem("请先恢复上次中断的写入。")}
        let rules=try CaptureRules(root,settings())
        let (current,skipped)=try scan(root,full:true)
        guard current==plan.current else {throw stale}
        var modes=[String:UInt16]()
        for f in paths {
            let parts=f.lowercased().split(separator:"/")
            let name=String(parts.last ?? "")
            guard rules.permitsExport(f),!parts.dropLast().contains(where:{omit.contains(String($0)) || $0=="backups"}),
                  allowed.contains((name as NSString).pathExtension) || ["dockerfile","makefile","license","readme","gemfile","yarn.lock","cargo.lock","podfile.lock","poetry.lock","uv.lock"].contains(name),
                  !home.path.hasPrefix(root+"/") || !(root+"/"+f).hasPrefix(home.path+"/") else {throw unsafeFile}
            for key in [plan.current[f],plan.result[f]].compactMap({$0}) {
                let data=try blob(key)
                guard data.count<=2*1024*1024,!data.contains(0),String(data:data,encoding:.utf8) != nil else {throw unsafeFile}
            }
            let parent=URL(fileURLWithPath:root).child(f).deletingLastPathComponent()
            if !parent.exists,plan.current[f]==nil,parent.resolvingSymlinksInPath().path==parent.path {
                modes[f]=0o600
            } else {modes[f]=try withParent(root,f){try verifyEntry($0,$1,plan.current[f])}}
        }
        let latest=folder.child("latest.json")
        if paths.isEmpty,previous?.pending==true {
            if plan.resume,var done=previous {
                done.pending=false;done.failure=nil
                try JSONEncoder().encode(done).write(to:latest,options:.atomic)
                if UUID(uuidString:done.id) != nil {try JSONEncoder().encode(done).write(to:folder.child(done.id+".json"),options:.atomic)}
            } else {try fm.removeItem(at:latest)}
            return book
        }
        let keys=Set(paths)
        var record=Recovery(root:root,before:plan.current.filter{keys.contains($0.key)},after:plan.result.filter{keys.contains($0.key)},modes:modes)
        if plan.resume,let old=previous {
            record.before=old.before;record.after=old.after;record.modes=old.modes
        }
        record.git=gitPoint(root);record.branch=branch(root);record.reason=plan.name
        let required=try paths.reduce(Int64(16*1024*1024)){partial,f in
            partial + Int64(try plan.result[f].map{try blob($0).count} ?? 0)
        }
        for volume in [home,URL(fileURLWithPath:root)] {
            if let free=try volume.resourceValues(forKeys:[.volumeAvailableCapacityKey]).volumeAvailableCapacity,Int64(free)<required {
                throw Problem(L("磁盘空间不足以完成本次操作","Insufficient free space for this operation"))
            }
        }
        let file=folder.child(record.id+".json")
        let pending=try JSONEncoder().encode(record)
        try pending.write(to:file,options:.atomic)
        try pending.write(to:latest,options:.atomic)
        var attempted=[String]()
        var postSkipped=0
        do {
            for f in paths {
                attempted.append(f)
                let mode=plan.current[f]==nil ? plan.modes[f] ?? 0o600 : modes[f]!
                try replace(root,f,plan.current[f],plan.result[f],mode)
                try afterWrite?(attempted.count)
            }
            let final=try scan(root,full:true)
            guard record.git==gitPoint(root),record.branch==branch(root),final.0==plan.result else {throw stale}
            postSkipped=final.1
            record.pending=false
            let finished=try JSONEncoder().encode(record)
            try finished.write(to:file,options:.atomic)
            try finished.write(to:latest,options:.atomic)
        } catch {
            record.pending=true
            record.failure=error.localizedDescription
            try? JSONEncoder().encode(record).write(to:file,options:.atomic)
            do {
                for f in attempted.reversed() {
                    if (try? withParent(root,f,{try verifyEntry($0,$1,plan.current[f])})) != nil {continue}
                    try replace(root,f,plan.result[f],plan.current[f],modes[f]!)
                }
                if let previous {try JSONEncoder().encode(previous).write(to:latest,options:.atomic)}
                else {try fm.removeItem(at:latest)}
            } catch {throw Problem("写入中断。请在记录诊断中检查备份，再恢复。")}
            throw error
        }
        // The journal remains usable if recording the new frame fails.
        // Save independent edits in their own frame. A later undo of this
        // recovery must never include changes made before the preview.
        var updated=book
        let other=changed(book.frames.last?.files ?? [:],plan.current)
        if !other.isEmpty {
            updated.frames.append(Frame(id:UUID().uuidString,date:record.date,title:"写入前",files:plan.current,touched:other,skipped:skipped,kind:"自动",branch:branch(root),git:record.git))
        }
        updated.frames.append(Frame(id:UUID().uuidString,date:Date(),title:plan.name,files:plan.result,touched:paths,skipped:postSkipped,kind:"恢复",branch:branch(root),git:record.git))
        do {return try persist(updated)}
        catch {return book}
    }
}
