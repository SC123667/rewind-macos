import Foundation
import SQLite3

// Keep the 0.7 JSON representation at the boundary. In memory, most frames
// share a base map and only carry changes relative to that base.
@propertyWrapper struct Versions:Codable {
    var base:Tree
    var changes=Tree()
    var removed=Set<String>()
    init(wrappedValue:Tree){base=wrappedValue}
    var wrappedValue:Tree {
        get {
            var files=base
            for name in removed {files[name]=nil}
            for (name,key) in changes {files[name]=key}
            return files
        }
        set {self=Versions(wrappedValue:newValue)}
    }
    func key(_ f:String)->String? {removed.contains(f) ? nil:changes[f] ?? base[f]}
    init(from decoder:Decoder) throws {base=try Tree(from:decoder)}
    func encode(to encoder:Encoder) throws {try wrappedValue.encode(to:encoder)}
}
struct Delta:Codable {
    var put=Tree()
    var drop=[String]()
}
private let transient=unsafeBitCast(-1,to:sqlite3_destructor_type.self)
final class Database {
    private let db:OpaquePointer
    init(_ file:URL) throws {
        guard file.resolvingSymlinksInPath().path==file.path else {throw Problem("Invalid index location")}
        var handle:OpaquePointer?
        guard sqlite3_open_v2(file.path,&handle,SQLITE_OPEN_CREATE|SQLITE_OPEN_READWRITE|SQLITE_OPEN_NOFOLLOW,nil)==SQLITE_OK,let handle else {
            if let handle {sqlite3_close(handle)}
            throw Problem(L("历史索引不可用","History index unavailable"))
        }
        db=handle
        sqlite3_busy_timeout(db,2000)
        try sql("PRAGMA temp_store=MEMORY")
        try sql("PRAGMA trusted_schema=OFF")
    }
    deinit {sqlite3_close(db)}
    @discardableResult
    func sql(_ query:String,_ args:[String]=[],_ visit:([String])->Void={_ in}) throws -> Int {
        var s:OpaquePointer?
        func failure()->Problem {Problem("SQLite · "+String(cString:sqlite3_errmsg(db)))}
        guard sqlite3_prepare_v2(db,query,-1,&s,nil)==SQLITE_OK else {throw failure()}
        defer {sqlite3_finalize(s)}
        for (i,arg) in args.enumerated() {
            guard sqlite3_bind_text(s,Int32(i+1),arg,-1,transient)==SQLITE_OK else {throw failure()}
        }
        var n=0
        while true {
            let rc=sqlite3_step(s)
            if rc==SQLITE_DONE {return n}
            guard rc==SQLITE_ROW else {throw failure()}
            visit((0..<sqlite3_column_count(s)).map{String(cString:sqlite3_column_text(s,$0))})
            n+=1
        }
    }
    func one(_ query:String,_ args:[String]=[]) throws ->String? {
        var value:String?
        try sql(query,args){value=$0.first}
        return value
    }
    func transaction(_ body:()throws->Void) throws {
        try sql("BEGIN IMMEDIATE")
        do {try body();try sql("COMMIT")}
        catch {_=try? sql("ROLLBACK");throw error}
    }
    func setup() throws {
        try sql("CREATE TABLE IF NOT EXISTS project (id INTEGER PRIMARY KEY, header TEXT NOT NULL, revision TEXT NOT NULL)")
        try sql("CREATE TABLE IF NOT EXISTS frames (seq INTEGER PRIMARY KEY, meta TEXT NOT NULL, delta TEXT NOT NULL)")
    }
}
private func json<T:Encodable>(_ value:T)throws->String {String(decoding:try JSONEncoder().encode(value),as:UTF8.self)}
private func parse<T:Decodable>(_ type:T.Type,_ s:String)throws->T {try JSONDecoder().decode(type,from:Data(s.utf8))}

extension History {
    func database(_ root:String)->URL {index(root).deletingPathExtension().appendingPathExtension("sqlite")}
    func resetSearchIndex(_ root:String)throws {
        guard database(root).exists else {throw Problem("No local index")}
        let db=try Database(database(root))
        try db.transaction {
            try db.sql("DROP TABLE IF EXISTS contents")
            try db.sql("DROP TABLE IF EXISTS hashes")
        }
        try integrity(root)
    }
    func recorded(_ root:String)->Bool {database(root).exists || index(root).exists}
    func roots() throws -> [String] {
        var roots=Set<String>()
        for file in try fm.contentsOfDirectory(at:home,includingPropertiesForKeys:nil) where file.deletingPathExtension().lastPathComponent.count==64 {
            if file.pathExtension=="sqlite" {
                let db=try Database(file)
                if let header=try db.one("SELECT header FROM project WHERE id=1") {
                    let root=try parse(Book.self,header).root
                    guard database(root).path==file.path else {throw Problem("Invalid project index")}
                    roots.insert(root)
                }
            } else if file.pathExtension=="json",!file.deletingPathExtension().appendingPathExtension("sqlite").exists {
                let root=try JSONDecoder().decode(Book.self,from:Data(contentsOf:file)).root
                guard index(root).path==file.path else {throw Problem("Invalid legacy index")}
                roots.insert(root)
            }
        }
        return roots.sorted()
    }
    func book(_ url:URL) throws ->Book {
        try ready()
        let root=url.resolvingSymlinksInPath().standardizedFileURL.path
        let file=database(root)
        if file.exists {
            let db=try Database(file)
            try db.setup()
            var header="",version=""
            try db.sql("SELECT header,revision FROM project WHERE id=1"){header=$0[0];version=$0[1]}
            if !header.isEmpty {
                if let cache=books[root],cache.0==version {indexCache=cache;return cache.1}
                var b=try parse(Book.self,header)
                guard b.root==root,b.frames.isEmpty else {throw Problem("历史记录与项目不匹配")}
                let decoder=JSONDecoder()
                var failure:Error?
                try db.sql("SELECT seq,meta,delta FROM frames ORDER BY seq"){row in
                    guard failure==nil else {return}
                    do {
                        guard Int(row[0])==b.frames.count else {throw Problem("Invalid frame sequence")}
                        var f=try decoder.decode(Frame.self,from:Data(row[1].utf8))
                        let d=try decoder.decode(Delta.self,from:Data(row[2].utf8))
                        guard d.put.keys.allSatisfy(validPath),d.drop.allSatisfy(validPath) else {throw Problem("非法的文件路径")}
                        if b.frames.isEmpty || b.frames.count%128==0 {
                            var tree=b.frames.last?.files ?? [:]
                            for name in d.drop {tree[name]=nil}
                            for (name,key) in d.put {tree[name]=key}
                            f.files=tree
                        } else {f.share(b.frames.last,d)}
                        b.frames.append(f)
                    } catch {failure=error}
                }
                if let failure {throw failure}
                guard try db.one("SELECT revision FROM project WHERE id=1")==version else {throw Problem("Index changed. Retry.")}
                indexCache=(version,b)
                return b
            }
        }
        guard index(root).exists else {return Book(root:root)}
        let legacy=try JSONDecoder().decode(Book.self,from:Data(contentsOf:index(root)))
        guard legacy.root==root,legacy.frames.allSatisfy({$0.files.keys.allSatisfy(validPath)}) else {throw Problem("历史记录与项目不匹配")}
        try persist(legacy)
        return indexCache!.1
    }
    @discardableResult
    func persist(_ input:Book,rebuild:Bool=false,appendOnly:Bool=false) throws -> Book {
        try ready()
        let db=try Database(database(input.root))
        try db.setup()
        var b=input
        let version=UUID().uuidString
        try db.transaction {
            let previous=try db.one("SELECT revision FROM project WHERE id=1")
            let cached=books[b.root]
            if let previous, cached?.0 != previous {throw Problem(L("历史已更新，请重新打开项目","History changed. Reopen the project."))}
            let old=cached?.1.frames ?? []
            var start=old.count
            if rebuild || previous==nil {
                start=0
                try db.sql("DELETE FROM frames")
                try db.sql("DROP TABLE IF EXISTS contents")
                try db.sql("DROP TABLE IF EXISTS hashes")
            } else {
                guard old.count<=b.frames.count else {throw Problem("History diverged")}
                if appendOnly,old.last?.id != (old.isEmpty ? nil:b.frames[old.count-1].id) {throw Problem("History diverged")}
                for i in 0..<(appendOnly ? 0:old.count) {
                    guard old[i].id==b.frames[i].id else {throw Problem("History diverged")}
                    if old[i].turn != b.frames[i].turn || old[i].starred != b.frames[i].starred {
                        var meta=b.frames[i];meta.files=[:]
                        try db.sql("UPDATE frames SET meta=? WHERE seq=?",[try json(meta),String(i)])
                    }
                }
            }
            for i in start..<b.frames.count {
                let prev=i>0 ? b.frames[i-1]:nil
                let current=b.frames[i].files,prior=prev?.files ?? [:]
                var d=Delta()
                for name in (appendOnly && b.frames[i].startID==nil ? b.frames[i].touched:changed(prior,current)) {
                    if let key=current[name] {d.put[name]=key} else {d.drop.append(name)}
                }
                var meta=b.frames[i];meta.files=[:]
                try db.sql("INSERT INTO frames VALUES(?,?,?)",[String(i),try json(meta),try json(d)])
                if i%128 != 0 {b.frames[i].share(prev,d)}
            }
            var header=b;header.frames=[]
            try db.sql("INSERT OR REPLACE INTO project VALUES(1,?,?)",[try json(header),version])
        }
        indexCache=(version,b)
        return b
    }
}
