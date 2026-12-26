import Foundation

struct Storage {
    var objects:Int64=0,index:Int64=0,backups:Int64=0
    var files=[String]()
    var risks=[String]()
    var excluded=[String]()
    var total:Int64 {objects+index+backups}
    var summary:String {"Rewind 1.2.0\nFiles \(files.count)\nObjects \(objects) bytes\nIndex \(index) bytes\nBackups \(backups) bytes\nReview \(risks.count)"}
    static func size(_ n:Int64)->String {ByteCountFormatter.string(fromByteCount:n,countStyle:.file)}
}
extension History {
    func archives(_ root:String)throws->[Recovery] {
        let dir=recoveryFolder(root)
        guard dir.exists else {return []}
        var rows=[Recovery]()
        for file in try fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)
        where file.pathExtension=="json" && file.lastPathComponent != "latest.json" {
            let r=try JSONDecoder().decode(Recovery.self,from:Data(contentsOf:file))
            guard r.root==root,r.paths.allSatisfy(validPath) else {throw Problem("非法的文件路径")}
            rows.append(r)
        }
        return rows.sorted{$0.date>$1.date}
    }
    func historical(_ b:Book,_ record:Recovery)throws->Proposal {
        guard record.root==b.root,!record.pending else {throw Problem("历史记录与项目不匹配")}
        let current=try scan(b.root,full:true).0,rules=try CaptureRules(b.root,settings())
        var p=Proposal(current:current,result:current,conflicts:[],name:L("恢复历史备份","Restore historical backup"),diffs:[:],root:b.root)
        p.context=branch(b.root);p.git=gitPoint(b.root)
        p.baseline=record.before;p.endpoint=record.after
        for f in record.paths where rules.permitsExport(f) && current[f] != record.before[f] {
            p.result[f]=record.before[f]
            if current[f] != record.after[f] || record.branch != p.context || (record.git != nil && p.git != record.git) {p.conflicts.append(f)}
            p.diffs[f]=Comparison(status:current[f]==nil ? "新增":p.result[f]==nil ? "删除":"修改")
            p.modes[f]=record.modes[f]
        }
        return p
    }
    func backupCopy(_ b:Book,_ record:Recovery,_ file:String?=nil)throws->Proposal {
        guard record.root==b.root else {throw Problem("历史记录与项目不匹配")}
        let live=try scan(b.root,full:true).0,rules=try CaptureRules(b.root,settings())
        let saved=record.before.filter{(file==nil || file==$0.key) && rules.permitsExport($0.key)}
        guard !saved.isEmpty else {throw Problem("没有可应用的变化")}
        return Proposal(current:live,result:saved,conflicts:[],name:"恢复备份",diffs:[:],root:b.root,mode:.snapshot)
    }
    func storage(_ b:Book)throws->Storage {
        var stats=Storage()
        let attrs:[URLResourceKey]=[.isRegularFileKey,.fileSizeKey]
        func bytes(_ folder:URL)->Int64 {
            guard let it=fm.enumerator(at:folder,includingPropertiesForKeys:attrs) else {return 0}
            var count:Int64=0
            for case let file as URL in it {
                if let v=try? file.resourceValues(forKeys:Set(attrs)),v.isRegularFile==true {count+=Int64(v.fileSize ?? 0)}
            }
            return count
        }
        stats.objects=bytes(home.child("Objects"))
        stats.backups=bytes(home.child("Backups"))+bytes(home.child("HookSetup"))
        for file in try fm.contentsOfDirectory(at:home,includingPropertiesForKeys:attrs) where ["sqlite","json"].contains(file.pathExtension) {
            stats.index+=Int64(try file.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)
        }
        let files=b.frames.last?.files ?? [:]
        var omissions=[String]()
        if (try? scan(b.root,inspect:true,skippedPath:{omissions.append($0)})) != nil {stats.excluded=omissions.sorted()}
        stats.files=files.keys.sorted()
        for name in stats.files {
            let value=String(decoding:try blob(files[name]!),as:UTF8.self)
            if value.contains("PRIVATE KEY-----") || value.range(of:#"(?i)(api[_-]?key|password|access[_-]?token)\s*[:=]\s*["']?[^\s"']{8,}"#,options:.regularExpression) != nil {
                stats.risks.append(name)
            }
        }
        return stats
    }

    // Only discard incidental automatic frames. Keep both ends of each
    // recorded interval, favorites and the most recent frame.
    func compact(_ b:Book,days:Int,budget:Int=0,now:Date=Date(),dryRun:Bool=false)throws->Book {
        guard b.frames.count>2,b.recording==nil,!b.frames.contains(where:{$0.turn?.state=="记录中"}) else {return b}
        let anchors=Set(b.frames.compactMap(\.startID)+b.frames.compactMap{$0.turn?.baseline})
        let cutoff=now.addingTimeInterval(-Double(days)*86400)
        let ids=b.frames.indices.filter{i in
            let f=b.frames[i]
            return i>0 && i<b.frames.count-1 && f.kind=="自动" && f.starred != true && !anchors.contains(f.id) && f.turn==nil && f.title != "写入前"
        }
        var discard=Set(ids.filter{days>0 && b.frames[$0].date<cutoff})
        if budget>0 {
            var seen=Set<String>(),used:Int64=0
            let candidates=Set(ids)
            for i in b.frames.indices.reversed() where !discard.contains(i) {
                if used>Int64(budget)*1048576,candidates.contains(i) {discard.insert(i);continue}
                for key in b.frames[i].files.values where seen.insert(key).inserted {
                    used+=Int64(try object(key).resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)
                }
            }
        }
        guard !discard.isEmpty else {return b}
        var result=b
        result.frames=[]
        for i in b.frames.indices where !discard.contains(i) {
            var f=b.frames[i]
            if discard.contains(i-1),f.startID==nil {f.touched=changed(result.frames.last?.files ?? [:],f.files)}
            result.frames.append(f)
        }
        if dryRun {return result}
        let saved=try persist(result,rebuild:true)
        try collect()
        return saved
    }
    func collect() throws {
        defer {cache.removeAll()}
        var keep=Set<String>()
        for root in try roots() {
            if database(root).exists {
                let db=try Database(database(root))
                var failed=false
                try db.sql("SELECT delta FROM frames"){row in
                    if let d=try? JSONDecoder().decode(Delta.self,from:Data(row[0].utf8)) {keep.formUnion(d.put.values)}
                    else {failed=true}
                }
                if failed {throw Problem("无效的快照索引")}
            }
            if index(root).exists {
                let legacy=try JSONDecoder().decode(Book.self,from:Data(contentsOf:index(root)))
                for f in legacy.frames {keep.formUnion(f.files.values)}
            }
        }
        if let it=fm.enumerator(at:home.child("Backups"),includingPropertiesForKeys:nil) {
            for case let file as URL in it where file.pathExtension=="json" {
                let r=try JSONDecoder().decode(Recovery.self,from:Data(contentsOf:file))
                keep.formUnion(r.before.values);keep.formUnion(r.after.values)
            }
        }
        if let it=fm.enumerator(at:home.child("Objects"),includingPropertiesForKeys:nil) {
            for case let file as URL in it {
                let k=file.lastPathComponent
                guard k.count==64,k.allSatisfy({$0.isHexDigit}),!keep.contains(k),try object(k)==file else {continue}
                try fm.removeItem(at:file)
            }
        }
    }
    func erase(_ root:String)throws {
        guard root != demo.path,try lastRecovery(root)?.pending != true else {throw Problem("请先恢复上次中断的写入。")}
        try saveRecipe(root,"")
        let db=database(root)
        for file in [index(root),db,recoveryFolder(root),home.child("HookSetup").child(digest(Data(root.utf8)))] where file.exists {
            guard file.resolvingSymlinksInPath().path==file.path else {throw Problem("非法的文件路径")}
            try fm.removeItem(at:file)
        }
        indexCache=nil
        try collect()
    }
}
