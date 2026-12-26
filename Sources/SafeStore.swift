import Foundation
import Security

struct Audit {
    var files=Set<String>()
    var bad=Set<String>()
    var size:Int64=0
    var checked=0
}
extension History {
    func audit(_ b:Book,all:Bool=true)throws->Audit {
        var report=Audit(),flags=[String:Bool]()
        let selected=all ? b.frames.suffix(b.frames.count):b.frames.suffix(1)
        for frame in selected {
            let paths=all ? frame.touched:Array(frame.files.keys)
            for path in paths {
                guard let key=frame.key(path) else {continue}
                if flags[key]==nil {
                    do {
                        let data=try blob(key)
                        report.size+=Int64(data.count);report.checked+=1
                        flags[key]=possibleSecret(String(decoding:data,as:UTF8.self))
                    } catch {report.bad.insert(path);continue}
                }
                if flags[key]==true {report.files.insert(path)}
            }
        }
        return report
    }
    func redact(_ root:String,file:String?=nil,turn:String?=nil)throws->Book {
        var b=try book(URL(fileURLWithPath:root))
        guard (file != nil) != (turn != nil),try lastRecovery(root)?.pending != true,b.recording==nil,!b.frames.contains(where:{$0.turn?.state=="记录中"}) else {throw Problem(L("请先结束任务和恢复操作","Finish recording and recovery first"))}
        if let file {
            guard validPath(file) else {throw Problem("非法的文件路径")}
            var options=try settings(),map=options.blockedFiles ?? [:]
            map[root]=Set((map[root] ?? [])+[file]).sorted()
            options.blockedFiles=map
            try saveSettings(options)
        }
        func scrub(_ b:inout Book) {
            for i in b.frames.indices {
                if let file {
                    if b.frames[i].key(file) != nil {b.frames[i].files[file]=nil}
                    b.frames[i].touched.removeAll{$0==file}
                    b.frames[i].turn?.evidence?[file]=nil
                    b.frames[i].turn?.reported?.removeAll{$0==file}
                }
                if let turn,b.frames[i].turn?.id==turn {
                    b.frames[i].turn?.prompt=""
                    b.frames[i].turn?.promptHidden=true
                    b.frames[i].title="Task"
                }
            }
        }
        if index(root).exists {
            var legacy=try JSONDecoder().decode(Book.self,from:Data(contentsOf:index(root)))
            guard legacy.root==root else {throw Problem("无效的快照索引")}
            scrub(&legacy)
            try JSONEncoder().encode(legacy).write(to:index(root),options:.atomic)
        }
        scrub(&b)
        let result=try persist(b,rebuild:true)
        if let file {
            let dir=recoveryFolder(root)
            if dir.exists {
                for path in try fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil) where path.pathExtension=="json" {
                    var r=try JSONDecoder().decode(Recovery.self,from:Data(contentsOf:path))
                    guard r.root==root,path.path==path.resolvingSymlinksInPath().path else {throw Problem("非法的文件路径")}
                    r.before[file]=nil;r.after[file]=nil;r.modes[file]=nil
                    try JSONEncoder().encode(r).write(to:path,options:.atomic)
                }
            }
            try collect()
        }
        try Database(database(root)).sql("VACUUM")
        return result
    }
    func moveCopy(to target:URL)throws {
        let src=home.path,dst=target.standardizedFileURL
        guard !dst.exists,dst.path==dst.resolvingSymlinksInPath().path,!dst.path.hasPrefix(src+"/"),dst.path != src else {throw Problem(L("请选择空白且独立的位置","Choose a separate empty location"))}
        try dst.deletingLastPathComponent().folder()
        let tmp=dst.deletingLastPathComponent().child(".copy-"+UUID().uuidString)
        try tmp.folder()
        defer {if tmp.exists {try? fm.removeItem(at:tmp)}}
        let names=try fm.contentsOfDirectory(at:home,includingPropertiesForKeys:nil)
        for item in names where !["Bridge","tmp","Recovered","Trials","Requests",".recorder.lock"].contains(item.lastPathComponent) {
            guard item.path==item.resolvingSymlinksInPath().path else {throw Problem("非法的文件路径")}
            try fm.copyItem(at:item,to:tmp.child(item.lastPathComponent))
        }
        let other=History(tmp)
        for root in try roots() where root != demo.path {
            let path=URL(fileURLWithPath:root)
            let a=try book(path),b=try other.book(path)
            guard a.frames.map(\.id)==b.frames.map(\.id),try other.audit(b).bad.isEmpty else {throw Problem("写入校验失败")}
        }
        // The sample project is recreated at the new absolute address.
        for path in [tmp.child("Aurora"),tmp.child(database(demo.path).lastPathComponent),tmp.child(index(demo.path).lastPathComponent)] where path.exists {try fm.removeItem(at:path)}
        if let data=try? Data(contentsOf:other.prefs),(try? JSONDecoder().decode(String.self,from:data))==demo.path {try fm.removeItem(at:other.prefs)}
        try fm.moveItem(at:tmp,to:dst)
    }
    func linkHistory(_ b:Book,to new:URL)throws->Book {
        let path=new.standardizedFileURL.resolvingSymlinksInPath()
        guard !recorded(path.path),path.exists,!b.frames.isEmpty else {throw Problem(L("目标已有历史或不可用","Target unavailable or has history"))}
        let tree=try scan(path.path,full:true,inspect:true).0
        let saved=b.frames.last!.files
        let common=tree.filter{saved[$0.key]==$0.value}
        let boilerplate=Set(["license","license.md","readme","readme.md","package.json","makefile","dockerfile","package-lock.json","tsconfig.json"])
        let distinctive=common.keys.contains{!boilerplate.contains(($0 as NSString).lastPathComponent.lowercased()) && common[$0] != digest(Data())}
        guard distinctive,common.count>=min(2,saved.count),common.count*2>=max(saved.count,tree.count) else {throw Problem(L("项目指纹不匹配，请用救援副本","Insufficient matching project files. Use Rescue instead."))}
        var copy=b;copy.root=path.path;copy.tracking = .off;copy.cursorEnabled=false;copy.recording=nil
        for i in copy.frames.indices where copy.frames[i].turn?.state=="记录中" {copy.frames[i].turn?.state="监听中断"}
        return try persist(copy)
    }
}

// The encrypted volume is managed by macOS. Never send passphrases via argv.
enum VaultDisk {
    static func create(_ url:URL,password:String,remember:Bool)throws {
        guard password.count>=12,!password.utf8.contains(0),!url.exists,url.pathExtension=="sparsebundle" else {throw Problem(L("请使用至少 12 位口令和新镜像","Use a new image and a passphrase of 12 or more characters"))}
        let p=Process(),pipe=Pipe()
        p.executableURL=URL(fileURLWithPath:"/usr/bin/hdiutil")
        p.arguments=["create","-quiet","-type","SPARSEBUNDLE","-fs","APFS","-size","32g","-volname","Rewind-"+String(UUID().uuidString.prefix(7)),"-encryption","AES-256","-stdinpass",url.path]
        p.standardInput=pipe;p.standardOutput=FileHandle.nullDevice;p.standardError=FileHandle.nullDevice
        try p.run()
        try pipe.fileHandleForWriting.write(contentsOf:Data(password.utf8))
        try pipe.fileHandleForWriting.close()
        p.waitUntilExit()
        guard p.terminationStatus==0,url.exists else {throw Problem(L("创建加密磁盘失败","Encrypted disk creation failed"))}
        if remember {
            let attrs:[CFString:Any]=[kSecClass:kSecClassGenericPassword,kSecAttrService:"org.rewindapp.Rewind.disk",kSecAttrAccount:url.path,kSecAttrLabel:"Rewind · "+url.lastPathComponent,kSecValueData:Data(password.utf8)]
            guard SecItemAdd(attrs as CFDictionary,nil)==errSecSuccess else {throw Problem(L("镜像已创建，钥匙串未保存。请保留口令。","Image created. Keychain save failed. Keep your passphrase."))}
        }
    }
}
