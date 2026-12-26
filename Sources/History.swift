import Foundation
import CryptoKit
import Darwin

let fm = FileManager.default
extension URL {
    func child(_ s:String) -> URL { appendingPathComponent(s) }
    func folder() throws { try fm.createDirectory(at:self,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700]) }
    var exists:Bool { fm.fileExists(atPath:path) }
}
struct Problem: LocalizedError {
    let message:String
    init(_ s:String){message=s}
    var errorDescription:String? { message }
}
typealias Tree = [String:String]
struct Frame: Codable, Identifiable {
    let id:String
    let date:Date
    var title:String
    @Versions var files:Tree
    var touched:[String]
    let skipped:Int
    let kind:String
    var startID:String?
    var turn:TurnInfo?
    var starred:Bool?
    var branch:String?
    var git:GitPoint?
}
struct Book:Codable {
    var root:String
    var frames:[Frame] = []
    var recording:String?
    var label:String?
    var tracking:TrackMode?
    var cursorEnabled:Bool?
    var mode:TrackMode { tracking ?? .log }
    func parent(_ i:Int)->Int {
        if let id=frames[i].startID,let j=frames.firstIndex(where:{$0.id==id}), j<i {return j}
        return i-1
    }
}
struct Comparison {
    var delta:String = ""
    var status:String = ""
    var plus:Int = 0
    var minus:Int = 0
}
struct Proposal: Identifiable {
    let id = UUID()
    var current:Tree
    var result:Tree
    var conflicts:[String]
    var name:String
    var diffs:[String:Comparison]
    var root=""
    var mode:Mode = .undo
    var forward=false
    var indexFingerprint:String?
    var backupID:String?
    var resume=false
    var baseline=Tree(),endpoint=Tree()
    var caution=[String:String](),later=Set<String>(),moves=Tree()
    var preserved=[String:Int]()
    var evidence=[String:[String]]()
    var matchingEdits=[String:Set<Int>]()
    var context:String?
    var git:GitPoint?
    var approved=Set<String>()
    var modes=[String:UInt16]()
    var paths:[String] { diffs.keys.sorted() }
}
func changed(_ x:Tree,_ y:Tree) -> [String] {
    Set(x.keys).union(y.keys).filter { x[$0] != y[$0] }.sorted()
}
private let hexDigits=Array("0123456789abcdef".utf8)
func digest(_ d:Data)->String { String(decoding:SHA256.hash(data:d).flatMap { [hexDigits[Int($0 >> 4)],hexDigits[Int($0 & 15)]] },as:UTF8.self) }
func validPath(_ s:String)->Bool {
    !s.isEmpty && !s.utf8.contains(0) && !s.components(separatedBy:"/").contains { $0.isEmpty || $0 == "." || $0 == ".." }
}
// Access on the single history queue. All generated material lives in the external vault.
final class History {
    var auditPositions=[String:Int]()
    var books=[String:(String,Book)]()
    var indexCache:(String,Book)? {
        didSet {
            if let entry=indexCache {
                if books.count>=12,books[entry.1.root]==nil,let first=books.keys.first {books.removeValue(forKey:first)}
                books[entry.1.root]=entry
            } else {books.removeAll()}
        }
    }
    let home:URL
    var demo:URL { home.child("Aurora") }
    var prefs:URL { home.child("active.json") }
    let allowed = Set("swift m mm h c cpp hpp py pyw rs go mod java kt kts js ts tsx jsx vue svelte astro css scss less sass html htm xml json plist strings xib storyboard entitlements yaml yml toml sh bash zsh fish rb lua php r dart jl scala cs fs sql md rst txt tex bib csv tsv gradle proto graphql ipynb pbxproj xcscheme xcconfig xcworkspacedata resolved".split(separator:" ").map(String.init))
    let omit = Set(["node_modules","target","build","dist","vendor","pods","deriveddata","__pycache__","venv","env","coverage","out","carthage","vault","xcuserdata"])
    var cache:[String:(String,String)] = [:]
    init(_ home:URL = Paths.current.vault) { self.home=home.standardizedFileURL }
    func ready() throws {
        let parts=home.pathComponents
        if parts.count>=2 && parts[1]=="Volumes" {
            guard parts.count>3,URL(fileURLWithPath:"/Volumes").child(parts[2]).exists else {
                throw Problem("快照所在的卷未挂载。")
            }
        }
        guard parts.count>2,home.path != Paths.current.user.path,
              home.resolvingSymlinksInPath().path==home.path else {
            throw Problem("快照目录不可用，请检查 REWIND_HOME。")
        }
        try home.folder()
    }
    func object(_ key:String) throws -> URL {
        guard key.count==64, key.allSatisfy({$0.isHexDigit}) else { throw Problem("无效的快照索引") }
        return home.child("Objects").child(String(key.prefix(2))).child(key)
    }
    func store(_ data:Data) throws ->String {
        let k=digest(data), file=try object(k)
        if !file.exists {
            try file.deletingLastPathComponent().folder()
            try packed(data).write(to:file,options:.atomic)
        }
        return k
    }
    func blob(_ k:String) throws ->Data {
        let data=try unpack(Data(contentsOf:object(k)))
        guard digest(data)==k else {throw Problem("快照内容校验失败，已停止。")}
        return data
    }
    func index(_ root:String) -> URL {home.child(digest(Data(root.utf8))+".json")}
    func scan(_ root:String, full:Bool=false, inspect:Bool=false, skippedPath:((String)->Void)?=nil,review:((String,Data)->Void)?=nil) throws ->(Tree,Int) {
        try ready()
        let url=URL(fileURLWithPath:root)
        guard !url.pathComponents.contains(where:{$0.lowercased()==".claude"}),url.exists, url.resolvingSymlinksInPath().path==root, root != "/", root != home.path,
              !root.hasPrefix(home.path+"/") || root==demo.path else { throw Problem("请选一个独立的源码目录，并确认它仍然可访问。") }
        let rules=try CaptureRules(root,settings())
        var failure:Error?
        let keys:Set<URLResourceKey>=[.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey,.contentModificationDateKey,.isPackageKey]
        guard let it=fm.enumerator(at:url,includingPropertiesForKeys:Array(keys),options:[.skipsHiddenFiles],errorHandler:{_,e in failure=e; return false}) else {throw Problem("无法读取目录")}
        var tree=Tree(), skipped=0, total=0, visited=0
        var fresh=[String:(String,String)]()
        for case let f as URL in it {
            visited += 1
            guard visited<150000 else { throw Problem("目录过大，请选一个较小的源码目录。") }
            let v=try f.resourceValues(forKeys:keys), name=f.lastPathComponent.lowercased()
            let rel=String(f.path.dropFirst(root.count+1))
            guard validPath(rel), f.path.hasPrefix(root+"/") else {throw Problem("无法确认文件位置")}
            if rules.excludes(rel) || v.isSymbolicLink==true {
                if v.isDirectory==true {it.skipDescendants()}
                skippedPath?(rel);skipped+=1;continue
            }
            if v.isDirectory==true {
                if f.path==home.path || name=="backups" || name.hasSuffix(".rewind") || omit.contains(name) || (v.isPackage==true && !name.hasSuffix(".xcodeproj") && !name.hasSuffix(".xcworkspace")) { it.skipDescendants(); skippedPath?(rel);skipped+=1 }
                continue
            }
            let size=v.fileSize ?? 0
            guard v.isRegularFile==true, size<=2*1024*1024, (allowed.contains(f.pathExtension.lowercased()) || ["dockerfile","makefile","license","readme","gemfile","yarn.lock","cargo.lock","podfile.lock","poetry.lock","uv.lock"].contains(name)),
                  !CaptureRules.sensitive(name) else {skippedPath?(rel);skipped+=1; continue}
            total += size
            guard total<=512*1024*1024,tree.count<25000 else {throw Problem("超过 25,000 个文件或 512 MiB。")}
            var st=stat()
            guard lstat(f.path,&st)==0, (st.st_mode & S_IFMT)==S_IFREG, st.st_nlink==1 else {skippedPath?(rel);skipped+=1; continue}
            let sig="\(st.st_ino):\(st.st_mtimespec.tv_sec):\(st.st_mtimespec.tv_nsec):\(st.st_ctimespec.tv_sec):\(st.st_ctimespec.tv_nsec):\(size)"
            let id:String
            if !full,let hit=cache[f.path], hit.0==sig { id=hit.1 }
            else {
                let fd=Darwin.open(f.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK)
                guard fd>=0 else {throw Problem("读取失败，请重试："+rel)}
                let h=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
                defer {try? h.close()}
                var s=stat()
                guard fstat(fd,&s)==0,s.st_ino==st.st_ino,s.st_size==size else {throw Problem("文件正在更新，稍后重试。")}
                let data=try h.read(upToCount:2*1024*1024+1) ?? Data()
                guard data.count==size else {throw Problem("文件正在更新，稍后重试。")}
                guard !data.contains(0),String(data:data,encoding:.utf8) != nil else {skippedPath?(rel);skipped+=1;continue}
                review?(rel,data);id=inspect ? digest(data):try store(data)
            }
            fresh[f.path]=(sig,id); tree[rel]=id
        }
        if let e=failure {throw e}
        if !inspect {cache=fresh}
        return (tree,skipped)
    }
    func capture(_ b:Book,_ title:String?=nil, date:Date=Date(),kind:String="自动",full:Bool=false,events:Set<String>=[]) throws -> Book {
        let (files,skipped)=try (!full ? incremental(b,events):nil) ?? scan(b.root,full:full)
        let ending=(kind=="整轮")
        let start=ending ? b.frames.first(where:{$0.id==b.recording}) : nil
        if ending && start==nil {throw Problem("找不到这一轮的起始版本")}
        let diff=changed(start?.files ?? b.frames.last?.files ?? [:],files)
        if b.frames.isEmpty && files.isEmpty {throw Problem("没有找到可保护的 UTF-8 源码或文本。")}
        let point=gitPoint(b.root)
        if title==nil && diff.isEmpty && point==b.frames.last?.git && branch(b.root)==b.frames.last?.branch {return b}
        let first=diff.first ?? ""
        let action=files[first]==nil ? "删除" : (b.frames.last?.files[first]==nil ? "新增":"修改")
        let fallback=b.frames.isEmpty ? "开始保护" : action+" "+(first as NSString).lastPathComponent+(diff.count>1 ? " 等 \(diff.count) 个文件":"")
        var result=b
        result.frames.append(Frame(id:UUID().uuidString,date:date,title:title ?? fallback,files:files,touched:diff,skipped:skipped,kind:b.frames.isEmpty ? "起点":kind))
        result.frames[result.frames.count-1].branch=branch(b.root)
        result.frames[result.frames.count-1].git=point
        if kind=="开始" {result.recording=result.frames.last?.id;result.label=String((title ?? "任务").dropFirst(5))}
        if let start=start {
            result.frames[result.frames.count-1].startID=start.id
            result.recording=nil;result.label=nil
        }
        return try persist(result,appendOnly:true)
    }
    func toggleSession(_ b:Book, _ label:String) throws ->Book {
        if b.recording != nil {return try capture(b,b.label ?? "本轮任务",kind:"整轮",full:true)}
        let name=label.isEmpty ? "本轮任务" : label
        return try capture(b,"开始 · "+name,kind:"开始",full:true)
    }
    func select(_ root:URL) throws ->Book {
        try ready()
        let prior=try book(root)
        let b=try capture(prior,full:true)
        try JSONEncoder().encode(b.root).write(to:prefs,options:.atomic)
        return b
    }
    func start() throws -> Book {
        try ready()
        if prefs.exists, let path=try? JSONDecoder().decode(String.self,from:Data(contentsOf:prefs)),recorded(path) {
            let b=try book(URL(fileURLWithPath:path))
            if !b.frames.isEmpty {return b}
        }
        return try sample()
    }
    func sample() throws -> Book {
        try ready()
        if !demo.exists && !recorded(demo.path) {
            try demo.folder()
            let file=demo.child("Palette.swift")
            let old="""
            import SwiftUI

            enum Palette {
                static let sky = Color.indigo
                static let text = Color.white

                static let glow = 0.42

                static let title = "Aurora"
                static let padding = 24
            }
            """
            let new=old.replacingOccurrences(of:"Color.indigo",with:"Color.mint").replacingOccurrences(of:"Color.white",with:"Color.black").replacingOccurrences(of:"0.42",with:"0.88")
            var b=Book(root:demo.path)
            func step(_ name:String,_ n:Int) throws {
                b=try capture(b,name,date:Date().addingTimeInterval(Double(n-5)*360),kind:"示例",full:true)
            }
            try Data((old+"\n").utf8).write(to:file)
            try step("建立极光主题",0)
            try Data("let cities = [\"Oslo\", \"Tromsø\"]\n".utf8).write(to:demo.child("Cities.swift"))
            try step("加入城市列表",1)
            try Data("let refreshInterval = 180\n".utf8).write(to:demo.child("Forecast.swift"))
            try step("设置预报刷新间隔",2)
            try Data((new+"\n").utf8).write(to:file)
            try step("调整夜间配色",3)
            try Data((new.replacingOccurrences(of:"Aurora",with:"Polar Lights")+"\n").utf8).write(to:file)
            try step("更新窗口标题",4)
            try Data("let refreshInterval = 90\n".utf8).write(to:demo.child("Forecast.swift"))
            try step("提高预报刷新频率",5)
        }
        return try select(demo)
    }
}

extension Frame {
    func key(_ f:String)->String? {_files.key(f)}
    mutating func share(_ previous:Frame?,_ delta:Delta) {
        guard let previous else {return}
        _files=previous._files
        for path in delta.drop {_files.changes[path]=nil;_files.removed.insert(path)}
        for (path,key) in delta.put {_files.removed.remove(path);_files.changes[path]=key}
    }
}
