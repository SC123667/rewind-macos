import Foundation
import Darwin

extension Proposal {
    func previewFiles(_ path:String)->Set<String> {
        Set([path,moves[path]].compactMap{$0})
    }
}
extension History {
    func selectable(_ p:Proposal,_ path:String,_ a:String,_ z:String)throws->Patch {
        let tokens=p.evidence[path] ?? []
        if !p.forward {
            let value=try patch(a,z)
            return tokens.isEmpty ? value.separatingDeclarations():value.separating(tokens)
        }
        let raw=try patch(z,a)
        let reverse=tokens.isEmpty ? raw.separatingDeclarations():raw.separating(tokens)
        return Patch(before:reverse.after,after:reverse.before,edits:reverse.edits.map{EditRange(old:$0.new,new:$0.old)})
    }
    func forwardPlan(_ b:Book,_ i:Int)throws->Proposal {
        guard b.frames.indices.contains(i),i>0,b.frames[i].kind != "任务起点",b.frames[i].turn?.state != "记录中" else {throw Problem("Select a completed change")}
        let old=try snapshotFiles(b,b.parent(i)),new=try snapshotFiles(b,i)
        var changes=[String:Comparison]()
        for f in changed(old,new){changes[f]=Comparison(status:old[f]==nil ? "新增":new[f]==nil ? "删除":"修改")}
        let inverse=Proposal(current:new,result:old,conflicts:[],name:L("提取所选修改","Keep selected edits"),diffs:changes,root:b.root)
        var p=assess(b,i,inverse)
        // The evidence describes the inverse. Remap IDs before flipping direction.
        for (f,ids) in p.matchingEdits {
            if let a=new[f],let z=old[f] {
                let edits=try selectable(p,f,a,z).edits
                p.matchingEdits[f]=Set(edits.filter{ids.contains($0.id)}.map{$0.new.lowerBound})
            }
        }
        p.forward=true;p.current=old;p.result=new
        p.indexFingerprint=try? indexIdentity(b.root)
        return p
    }
    private func regularIndex(_ root:String)throws->URL {
        let index=URL(fileURLWithPath:root).child(".git/index")
        var st=stat()
        guard index.path==index.resolvingSymlinksInPath().path,lstat(index.path,&st)==0,
              st.st_mode&S_IFMT==S_IFREG,st.st_nlink==1,st.st_size<=128*1024*1024 else {throw Problem(L("需要标准 Git 仓库及已有索引","Requires a standard Git root and an existing index"))}
        return index
    }
    func indexIdentity(_ root:String)throws->String {try digest(Data(contentsOf:regularIndex(root)))}
    func keepPatch(_ p:Proposal)throws->Data {
        let rules=try CaptureRules(p.root,settings())
        guard p.forward,p.current != p.result,changed(p.current,p.result).allSatisfy({validPath($0) && rules.permitsExport($0)}) else {throw Problem("Review selection and exclusions")}
        return try gitPatch(p.root,p.current,p.result)
    }
    // No git add, checkout or reset in the active working tree. A competing
    // index writer wins if anything changed since the user opened the sheet.
    func publishSelection(_ p:Proposal,branchTrial:Bool=false)throws->URL? {
        let root=p.root,stale=Problem(L("Git 状态改变或补丁冲突。请重新预览或导出补丁。","Git changed or patch conflicts. Refresh or export the patch."))
        guard let point=p.git,point.top==root,point==gitPoint(root),p.context==branch(root),
              let token=p.indexFingerprint,try indexIdentity(root)==token,
              try gitRead(root,["ls-files","-u","-z"]).isEmpty else {throw stale}
        let bytes=try keepPatch(p)
        let temp=home.child("tmp").child(UUID().uuidString)
        try temp.folder()
        defer {try? fm.removeItem(at:temp)}
        let shadow=temp.child("index"),delta=temp.child("selected.patch")
        try bytes.write(to:delta,options:.withoutOverwriting)
        let live=try regularIndex(root)
        let base=["--no-optional-locks","-c","core.hooksPath=/dev/null","-c","core.fsmonitor=false","-c","core.splitIndex=false","-C",root]
        func run(_ args:[String])throws {
            guard try tool("/usr/bin/git",base+args,indexFile:shadow).0==0 else {throw stale}
        }
        if branchTrial {try run(["read-tree",point.commit])}
        else {
            let original=try Data(contentsOf:live)
            guard digest(original)==token else {throw stale}
            try original.write(to:shadow)
        }
        // Require a three-way calculation to agree with Git's context match.
        // A hunk can otherwise relocate to a repeated block elsewhere.
        func staged(_ f:String)throws->String? {
            let listing=try tool("/usr/bin/git",base+["--literal-pathspecs","ls-files","--stage","-z","--",f],indexFile:shadow)
            guard listing.0==0 else {throw stale}
            if listing.1.isEmpty {return nil}
            let records=listing.1.split(separator:0)
            guard records.count==1 else {throw stale}
            let fields=String(decoding:records[0],as:UTF8.self).split(separator:" ",maxSplits:2)
            guard fields.count==3,["100644","100755"].contains(fields[0]),fields[2]=="0\t"+f else {throw stale}
            let oid=String(fields[1])
            let size=try gitRead(root,["cat-file","-s",oid])
            guard let n=Int(String(decoding:size,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)),n<=2097152 else {throw stale}
            let value=try gitRead(root,["cat-file","blob",oid])
            guard value.count==n,!value.contains(0) else {throw stale}
            let key=digest(value)
            // External index-only bytes are never stored in the snapshot vault.
            return key
        }
        let paths=changed(p.current,p.result)
        guard paths.count<=200 else {throw Problem("Select at most 200 paths per Git operation")}
        var expected=Tree()
        for path in paths {
            let existing=try staged(path)
            if existing==p.current[path] {expected[path]=p.result[path];continue}
            guard existing != nil,let before=p.current[path],let after=p.result[path] else {throw stale}
            let indexed=try tool("/usr/bin/git",base+["show",":"+path],indexFile:shadow)
            guard indexed.0==0,digest(indexed.1)==existing else {throw stale}
            let saved=temp.child("indexed")
            try indexed.1.write(to:saved)
            let merge=try usingBlobs([before,after]){try tool("/usr/bin/git",["merge-file","-p",saved.path]+$0)}
            guard merge.0==0 else {throw stale}
            expected[path]=digest(merge.1)
        }
        try run(["apply","--cached","--check","--whitespace=nowarn",delta.path])
        try run(["apply","--cached","--whitespace=nowarn",delta.path])
        for path in paths {guard try staged(path)==expected[path] else {throw stale}}
        guard gitPoint(root)==point,branch(root)==p.context else {throw stale}
        if branchTrial {
            let key=UUID().uuidString.lowercased()
            let folder=home.child("Trials").child(key)
            try folder.deletingLastPathComponent().folder()
            guard folder.path==folder.resolvingSymlinksInPath().path,!folder.exists,!folder.path.hasPrefix(root+"/") else {throw stale}
            _=try gitRead(root,["worktree","add","-b","rewind/"+key,folder.path,point.commit])
            do {_=try gitRead(folder.path,["apply","--whitespace=nowarn",delta.path])}
            catch {throw Problem(L("试用工作树已创建，补丁未应用。请检查 ","Worktree created but patch failed. Inspect ")+folder.path)}
            return folder
        }
        let lock=live.deletingLastPathComponent().child("index.lock")
        let replacement=try Data(contentsOf:shadow)
        let fd=open(lock.path,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW,0o600)
        guard fd>=0 else {throw stale}
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        var installed=false
        defer {try? handle.close();if !installed {try? fm.removeItem(at:lock)}}
        try handle.write(contentsOf:replacement);try handle.synchronize()
        guard try indexIdentity(root)==token,gitPoint(root)==point,branch(root)==p.context,
              Darwin.rename(lock.path,live.path)==0 else {throw stale}
        installed=true
        return nil
    }
}
