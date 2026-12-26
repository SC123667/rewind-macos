import Foundation
import Darwin

// A single long-lived recorder owns a vault. Short-lived hook clients never
// claim it. Kernel locks disappear even on SIGKILL.
final class VaultLease {
    private var fd:Int32 = -1
    init(_ v:History)throws {
        try v.ready()
        fd=open(v.home.child(".recorder.lock").path,O_RDWR|O_CREAT|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK,0o600)
        var info=stat()
        guard fd>=0,fstat(fd,&info)==0,info.st_mode&S_IFMT==S_IFREG,info.st_nlink==1,flock(fd,LOCK_EX|LOCK_NB)==0 else {
            throw Problem(L("快照库不可写或已有记录进程。请检查存储位置或退出另一实例。","Vault unavailable or already recording. Check the volume or quit the other instance."))
        }
        try v.prepareUpgrade()
    }
    func active(_ home:URL)->Bool {
        var held=stat(),live=stat()
        return fstat(fd,&held)==0 && lstat(home.child(".recorder.lock").path,&live)==0 && live.st_ino==held.st_ino && live.st_dev==held.st_dev
    }
    deinit {if fd>=0 {close(fd)}}
}

extension History {
    // Called under the exclusive recorder lease, before loading legacy books.
    // Keep rollback data on the vault's own volume and never re-copy it.
    func prepareUpgrade()throws {
        let marker=home.child(".writer-version"),version="1.2.0"
        let prior=try? String(contentsOf:marker,encoding:.utf8)
        guard marker.resolvingSymlinksInPath().path==marker.path,
              !marker.exists || (prior?.range(of:#"^\d+\.\d+\.\d+$"#,options:.regularExpression) != nil && prior!.compare(version,options:.numeric) != .orderedDescending)
        else {throw Problem(L("快照库版本不兼容，请在独立位置恢复旧版备份","Incompatible vault version. Restore an older backup separately."))}
        if prior==version {return}
        let files=try fm.contentsOfDirectory(at:home,includingPropertiesForKeys:nil)
        let books=files.filter{$0.lastPathComponent.range(of:#"^[a-f0-9]{64}\.(json|sqlite)$"#,options:.regularExpression) != nil}
        if !books.isEmpty {
            let base=home.child(".Upgrades")
            guard base.path==base.resolvingSymlinksInPath().path else {throw Problem("Unsafe backup location")}
            try base.folder()
            let tmp=base.child(".partial-"+UUID().uuidString)
            try tmp.folder()
            defer {if tmp.exists {try? fm.removeItem(at:tmp)}}
            let include=["Objects","Backups","Checks","HookSetup","Aurora","language.txt","settings.json","active.json","trials.json",".writer-version"]
            for url in files where include.contains(url.lastPathComponent) || books.contains(url) || url.lastPathComponent.hasSuffix(".sqlite-wal") || url.lastPathComponent.hasSuffix(".sqlite-journal") {
                guard url.resolvingSymlinksInPath().path==url.path else {throw Problem("Unsafe vault item")}
                try fm.copyItem(at:url,to:tmp.child(url.lastPathComponent))
            }
            for url in books where url.pathExtension=="sqlite" {
                var valid=false
                try Database(tmp.child(url.lastPathComponent)).sql("PRAGMA quick_check"){row in valid=row==["ok"]}
                guard valid else {throw Problem(L("升级副本校验失败","Upgrade copy failed its integrity check"))}
            }
            try fm.moveItem(at:tmp,to:base.child("Before-"+version+"-"+UUID().uuidString))
        }
        try Data(version.utf8).write(to:marker,options:.atomic)
    }
}

struct Chronicle:Codable {
    struct Entry:Codable {
        let date:Date
        let delta:Delta
    }
    var format=1
    var entries=[Entry]()
    // The archive intentionally omits original paths, commands and prompts.
    static func file(_ base:URL,_ path:String,_ limit:Int)throws->Data {
        let url=base.child(path)
        guard validPath(path),url.resolvingSymlinksInPath().path==url.path else {throw Problem("Invalid archive path")}
        let fd=open(url.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK)
        guard fd>=0 else {throw Problem("Missing archive entry")}
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer {try? handle.close()}
        var s=stat()
        guard fstat(fd,&s)==0,s.st_mode&S_IFMT==S_IFREG,s.st_nlink==1,s.st_size<=limit else {throw Problem("Invalid archive entry")}
        let data=try handle.read(upToCount:limit+1) ?? Data()
        guard data.count==s.st_size else {throw Problem("Archive changed")}
        return data
    }
    static func read(_ directory:URL,consume:(Int,Date,Delta,Tree)throws->Void)throws->Int {
        let data=try file(directory,"history.json",128*1024*1024)
        guard Data(digest(data).utf8)==(try file(directory,"checksum",64)) else {throw Problem("Archive checksum mismatch")}
        let list=try JSONDecoder().decode(Self.self,from:data)
        guard list.format==1,!list.entries.isEmpty,list.entries.count<=250000 else {throw Problem("Unsupported history format")}
        var tree=Tree(),known=Set<String>()
        for (i,record) in list.entries.enumerated() {
            for path in record.delta.drop {guard tree.removeValue(forKey:path) != nil else {throw Problem("Invalid deletion")}}
            for (path,key) in record.delta.put {
                guard validPath(path),!path.split(separator:"/").contains(where:{$0.hasPrefix(".")}),
                      !CaptureRules.sensitive((path as NSString).lastPathComponent.lowercased()),
                      key.utf8.count==64,key.allSatisfy({$0.isHexDigit}) else {throw Problem("Invalid archive path")}
                if known.insert(key).inserted {_=try content(directory,key)}
                tree[path]=key
            }
            guard tree.count<=25000 else {throw Problem("Archive too large")}
            try consume(i,record.date,record.delta,tree)
        }
        return list.entries.count
    }
    static func content(_ directory:URL,_ key:String)throws->Data {
        let d=try file(directory,"Text/"+key,2097152)
        guard digest(d)==key,!d.contains(0),String(data:d,encoding:.utf8) != nil else {throw Problem("Archive object mismatch")}
        return d
    }
    // Rebuild into an independent vault and workspace, never trust a foreign
    // SQLite database, symlink, original absolute path or executable bit.
    static func recover(_ source:URL,into parent:URL,frame:Int?=nil)throws->URL {
        guard source.pathExtension=="rewind",parent.exists,parent.path==parent.resolvingSymlinksInPath().path,
              parent.path != source.path,!parent.path.hasPrefix(source.path+"/") else {throw Problem("Choose an independent destination")}
        let id=String(UUID().uuidString.prefix(10))
        let temp=parent.child(".recover-"+id),dest=parent.child("Recovered-"+id)
        try fm.createDirectory(at:temp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {if temp.exists {try? fm.removeItem(at:temp)}}
        let v=History(temp.child("Vault"))
        var b=Book(root:dest.child("Project").path),objects=Set<String>()
        b.tracking = .off;b.cursorEnabled=false
        try v.ready()
        let count=try read(source){i,date,d,tree in
            for key in d.put.values where objects.insert(key).inserted {
                guard try v.store(content(source,key))==key else {throw Problem("Copy failed")}
            }
            var f=Frame(id:UUID().uuidString,date:date,title:"#\(i+1)",files:[:],touched:Array(d.put.keys)+d.drop,skipped:0,kind:"Archive")
            if i%128==0 {f.files=tree} else {f.share(b.frames.last,d)}
            b.frames.append(f)
        }
        let k=frame ?? count-1
        guard b.frames.indices.contains(k) else {throw Problem("Invalid revision")}
        let project=temp.child("Project")
        try project.folder()
        for (path,key) in b.frames[k].files {
            let file=project.child(path)
            try file.deletingLastPathComponent().folder()
            try v.blob(key).write(to:file,options:.withoutOverwriting)
            guard digest(try Data(contentsOf:file))==key else {throw Problem("Restore mismatch")}
        }
        try v.persist(b,appendOnly:true)
        try JSONEncoder().encode(b.root).write(to:v.prefs)
        try fm.moveItem(at:temp,to:dest)
        return dest
    }
}
extension History {
    func archive(_ b:Book,to url:URL,reusing previous:URL?=nil)throws {
        if let previous {
            guard previous.pathExtension=="rewind",previous.path==previous.resolvingSymlinksInPath().path,
                  !url.path.hasPrefix(previous.path+"/") else {throw Problem("Select a separate prior archive")}
            _=try Chronicle.read(previous){_,_,_,_ in}
        }
        guard !url.exists,url.pathExtension=="rewind",!url.path.hasPrefix(b.root+"/"),
              url.resolvingSymlinksInPath().path==url.path else {throw Problem("Choose a new .rewind folder outside the project")}
        let tmp=url.deletingLastPathComponent().child(".rewind-"+UUID().uuidString)
        try fm.createDirectory(at:tmp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {if tmp.exists {try? fm.removeItem(at:tmp)}}
        let text=tmp.child("Text");try text.folder()
        var list=Chronicle(),prev=Tree(),seen=Set<String>()
        let rules=try CaptureRules(b.root,settings())
        for (i,f) in b.frames.enumerated() {
            let paths=i==0 ? Array(f.files.keys):f.startID==nil ? f.touched:changed(b.frames[i-1].files,f.files)
            var delta=Delta()
            for path in paths where rules.permitsExport(path) && !path.split(separator:"/").contains(where:{$0.hasPrefix(".")}) {
                let key=f.key(path)
                if prev[path]==key {continue}
                if let key {
                    if seen.insert(key).inserted {
                        let out=text.child(key)
                        if let previous,previous.child("Text").child(key).exists {
                            let prior=previous.child("Text").child(key)
                            guard prior.resolvingSymlinksInPath().path==prior.path else {throw Problem("Invalid prior archive")}
                            if clonefile(prior.path,out.path,UInt32(CLONE_NOFOLLOW)) != 0 {
                                try Chronicle.content(previous,key).write(to:out,options:.withoutOverwriting)
                            }
                        } else {try blob(key).write(to:out,options:.withoutOverwriting)}
                    }
                    delta.put[path]=key
                } else {delta.drop.append(path)}
                prev[path]=key
            }
            list.entries.append(.init(date:f.date,delta:delta))
        }
        let data=try JSONEncoder().encode(list)
        try data.write(to:tmp.child("history.json"))
        try Data(digest(data).utf8).write(to:tmp.child("checksum"))
        _=try Chronicle.read(tmp){_,_,_,_ in}
        try fm.moveItem(at:tmp,to:url)
    }
    func integrity(_ root:String)throws {
        guard database(root).exists,try Database(database(root)).one("PRAGMA quick_check")=="ok" else {throw Problem("SQLite integrity check failed")}
    }
}

extension History {
    func sealedArchive(_ b:Book,_ dest:URL,_ password:String)throws {
        guard !dest.exists,dest.pathExtension=="dmg",dest.path==dest.resolvingSymlinksInPath().path,
              !dest.path.hasPrefix(b.root+"/"),password.count>=12,password.utf8.count<=256,!password.utf8.contains(0) else {throw Problem("Choose a new DMG outside the project and a passphrase of at least 12 characters")}
        let dir=home.child("tmp").child(UUID().uuidString)
        try dir.folder()
        defer {try? fm.removeItem(at:dir)}
        try archive(b,to:dir.child("History.rewind"))
        let p=Process(),pipe=Pipe()
        p.executableURL=URL(fileURLWithPath:"/usr/bin/hdiutil")
        p.arguments=["create","-quiet","-fs","APFS","-volname","Rewind Archive","-format","UDZO","-srcfolder",dir.path,"-encryption","AES-256","-stdinpass",dest.path]
        p.standardInput=pipe;p.standardOutput=FileHandle.nullDevice;p.standardError=FileHandle.nullDevice
        try p.run()
        try pipe.fileHandleForWriting.write(contentsOf:Data(password.utf8))
        try pipe.fileHandleForWriting.close()
        p.waitUntilExit()
        guard p.terminationStatus==0,dest.exists else {throw Problem(L("加密归档失败","Unable to create encrypted archive"))}
    }
}

extension History {
    // Reconstruct the latest export under a fresh folder, and compare all
    // recorded file hashes before deleting only the disposable drill.
    func drill(_ b:Book)throws->Int {
        guard !b.frames.isEmpty else {throw Problem("No history")}
        let folder=home.child("tmp").child(UUID().uuidString)
        guard folder.path==folder.resolvingSymlinksInPath().path else {throw Problem("Invalid test location")}
        try folder.folder()
        defer {try? fm.removeItem(at:folder)}
        let backup=folder.child("Drill.rewind")
        try archive(b,to:backup)
        let copy=try Chronicle.recover(backup,into:folder)
        let recovered=History(copy.child("Vault"))
        let restored=try recovered.book(copy.child("Project"))
        let expected=try snapshotFiles(b,b.frames.count-1)
        guard restored.frames.count==b.frames.count,restored.frames.last?.files==expected,
              try recovered.audit(restored).bad.isEmpty else {throw Problem("Recovery mismatch")}
        for (file,hash) in expected {
            guard try digest(Data(contentsOf:copy.child("Project").child(file)))==hash else {throw Problem("File mismatch")}
        }
        return expected.count
    }
}
