import Foundation

struct GitPoint:Codable,Equatable {
    var top:String
    var identity:String
    var commit:String
}
struct GitReview {
    var point:GitPoint
    var staged:String
    var unstaged:String
    var commits:[String]
}
extension History {
    func gitRead(_ root:String,_ args:[String])throws->Data {
        let (code,data)=try tool("/usr/bin/git",["--no-optional-locks","-c","core.fsmonitor=false","-c","core.hooksPath=/dev/null","-C",root]+args)
        guard code==0 else {throw Problem(L("无法读取 Git 记录","Cannot read Git history"))}
        return data
    }
    func gitPoint(_ root:String)->GitPoint? {
        var dir=URL(fileURLWithPath:root)
        while !dir.child(".git").exists {
            guard dir.path != "/",dir.path != "." else {return nil}
            let up=dir.deletingLastPathComponent()
            if up.path==dir.path {return nil}
            dir=up
        }
        let git=dir.child(".git")
        guard git.resolvingSymlinksInPath().path==git.path else {return nil}
        // The common loose-ref case avoids spawning Git on each file event.
        // Worktrees, packed refs and alternate ref stores use Git itself.
        if let a=try? git.resourceValues(forKeys:[.isDirectoryKey]),a.isDirectory==true,
           !git.child("commondir").exists,!git.child("reftable").exists,let ref=branch(dir.path) {
            func hash(_ s:String)->Bool {[40,64].contains(s.count) && s.allSatisfy{$0.isHexDigit}}
            let file=git.child("refs/heads/"+ref)
            if validPath(ref),file.path==file.resolvingSymlinksInPath().path,
               let attr=try? file.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey]),
               attr.isRegularFile==true,(attr.fileSize ?? 1000)<100,
               let oid=try? String(contentsOf:file,encoding:.utf8).trimmingCharacters(in:.newlines),hash(oid) {
                return GitPoint(top:dir.path,identity:digest(Data(git.path.utf8)),commit:oid)
            }
            if validPath(ref),!file.exists,!hash(ref),!git.child("packed-refs").exists {return nil}
        }
        guard let data=try? gitRead(root,["rev-parse","--show-toplevel","--absolute-git-dir","--verify","HEAD"]) else {return nil}
        let lines=String(decoding:data,as:UTF8.self).split(separator:"\n").map(String.init)
        guard lines.count==3,lines[0]==dir.path,[40,64].contains(lines[2].count),lines[2].allSatisfy({$0.isHexDigit}) else {return nil}
        return GitPoint(top:dir.path,identity:digest(Data(lines[1].utf8)),commit:lines[2])
    }
    func gitReview(_ root:String)throws->GitReview {
        guard let point=gitPoint(root) else {throw Problem(L("此目录没有可读取的 Git 提交","No Git commit available here"))}
        func read(_ a:[String])throws->String {String(decoding:try gitRead(root,a),as:UTF8.self)}
        let args=["diff","--no-ext-diff","--no-textconv","--name-status","--relative"]
        return try GitReview(point:point,staged:read(args+["--cached","--","."]),unstaged:read(args+["--","."]),commits:read(["log","-40","--format=%H %s","--","."]).split(separator:"\n").map(String.init))
    }
    func commitDiff(_ b:Book,_ i:Int,_ path:String,_ sha:String)throws->Comparison {
        guard b.frames.indices.contains(i),!path.isEmpty,try CaptureRules(b.root,settings()).permitsExport(path),
              [40,64].contains(sha.count),sha.allSatisfy({$0.isHexDigit}),let point=gitPoint(b.root) else {throw Problem("Invalid revision")}
        let rel=String(b.root.dropFirst(point.top.count+1))
        let spec=sha+":"+(rel.isEmpty ? "":rel+"/")+path
        let size=try gitRead(b.root,["cat-file","-s",spec])
        guard let n=Int(String(decoding:size,as:UTF8.self).trimmingCharacters(in:.newlines)),n<=2097152 else {throw Problem("Large object")}
        let bytes=try gitRead(b.root,["cat-file","blob",spec])
        guard !bytes.contains(0),String(data:bytes,encoding:.utf8) != nil else {throw Problem("Binary object")}
        return try compare(store(bytes),b.frames[i].key(path))
    }
    func snapshotFiles(_ b:Book,_ i:Int)throws->Tree {
        guard b.frames.indices.contains(i) else {throw Problem("请先选择快照")}
        let rules=try CaptureRules(b.root,settings())
        return b.frames[i].files.filter{rules.permitsExport($0.key) && !$0.key.split(separator:"/").contains(where:{$0.hasPrefix(".")})}
    }
    // Always materialize into a new sibling. No read of the original tree is required.
    func rescue(_ b:Book,_ i:Int,into parent:URL,only:Set<String>?=nil,worktree:Bool=false)throws->URL {
        let parent=parent.standardizedFileURL
        guard parent.path==parent.resolvingSymlinksInPath().path,parent.exists,
              parent.path != b.root,!parent.path.hasPrefix(b.root+"/") else {throw Problem(L("请选择项目外的普通文件夹","Select a folder outside the project"))}
        let tree=try snapshotFiles(b,i).filter{only?.contains($0.key) ?? true}
        guard !tree.isEmpty else {throw Problem("没有可应用的变化")}
        let nonce=String(UUID().uuidString.prefix(10))
        let folder=parent.child("Rewind-"+nonce),tmp=parent.child(".partial-"+nonce)
        try fm.createDirectory(at:tmp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {if tmp.exists {try? fm.removeItem(at:tmp)}}
        for (f,key) in tree {
            let url=tmp.child(f)
            try url.deletingLastPathComponent().folder()
            guard url.resolvingSymlinksInPath().path==url.path else {throw Problem("非法的文件路径")}
            try blob(key).write(to:url,options:.withoutOverwriting)
            guard digest(try Data(contentsOf:url))==key else {throw Problem("写入校验失败")}
        }
        if worktree {
            guard let saved=b.frames[i].git,let current=gitPoint(b.root),current.identity==saved.identity,current.top==b.root,
                  saved.commit.allSatisfy({$0.isHexDigit}),[40,64].contains(saved.commit.count) else {throw Problem("Worktree requires an identified repository root")}
            _=try gitRead(b.root,["worktree","add","--detach","--no-checkout",folder.path,saved.commit])
            do {
                _=try gitRead(folder.path,["read-tree",saved.commit])
                for child in try fm.contentsOfDirectory(at:tmp,includingPropertiesForKeys:nil) {
                    try fm.moveItem(at:child,to:folder.child(child.lastPathComponent))
                }
            } catch {throw Problem(L("工作树未完成，请检查 ","Incomplete worktree. Inspect ")+folder.path)}
        } else {try fm.moveItem(at:tmp,to:folder)}
        return folder
    }
}
enum Area:String,Identifiable,CaseIterable {
    case projects,rescue,trial,git,privacy,updates
    var id:String {rawValue}
    var label:String {
        switch self {
        case .projects:return L("项目","Projects")
        case .rescue:return L("救援","Rescue")
        case .trial:return L("试用版本","Try version")
        case .git:return "Git"
        case .privacy:return L("隐私","Privacy")
        case .updates:return L("更新","Updates")
        }
    }
}
struct Intake:Identifiable {
    var id=UUID()
    var path:String
    var tree:Tree
    var skips:[String]
    var risks:[String]
    var size:Int64
}
func possibleSecret(_ text:String)->Bool {
    text.contains("PRIVATE KEY-----") || text.range(of:#"(?i)(api[_-]?key|password|access[_-]?token)\s*[:=]\s*["']?[^\s"']{8,}"#,options:.regularExpression) != nil
}
extension History {
    func hookClients(_ root:String)throws->Set<CodingClient> {
        guard database(root).exists,let value=try Database(database(root)).one("SELECT header FROM project WHERE id=1") else {return []}
        return try JSONDecoder().decode(Book.self,from:Data(value.utf8)).hooks
    }
    func inventory(_ path:String)throws->Intake {
        var skips=[String](),risks=[String](),size:Int64=0
        let tree=try scan(path,full:true,inspect:true,skippedPath:{skips.append($0)},review:{name,bytes in
            size+=Int64(bytes.count)
            if possibleSecret(String(decoding:bytes,as:UTF8.self)){risks.append(name)}
        }).0
        return Intake(path:path,tree:tree,skips:skips.sorted(),risks:risks.sorted(),size:size)
    }
}
