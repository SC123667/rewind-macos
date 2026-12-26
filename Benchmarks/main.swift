import Foundation

func timed<T>(_ label:String,_ action:() throws->T) rethrows ->T {
    let start=ProcessInfo.processInfo.systemUptime
    let result=try action()
    print(label,String(format:"%.2f ms",(ProcessInfo.processInfo.systemUptime-start)*1000))
    return result
}
func bench()throws {
    let temp=URL(fileURLWithPath:ProcessInfo.processInfo.environment["REWIND_WORK_DIR"]!).child(UUID().uuidString)
    defer {try? fm.removeItem(at:temp)}
    let v=History(temp.child("Vault")),root=temp.child("Project")
    try root.folder()
    for n in 0..<10000 {try Data("let item = \(n)\n".utf8).write(to:root.child("Item\(n).swift"))}
    var book=try timed("Initial 10,000 small UTF-8 files"){try v.select(root)}
    guard book.frames.first?.files.count==10000 else {throw Problem("Scan incomplete")}
    var samples=[Double]()
    for n in 0..<20 {
        let file="Item\(n).swift"
        try Data("let item = \(n+1)\n".utf8).write(to:root.child(file))
        let t=ProcessInfo.processInfo.systemUptime
        book=try v.capture(book,events:[file])
        samples.append((ProcessInfo.processInfo.systemUptime-t)*1000)
    }
    samples.sort()
    print(String(format:"Single-file event, 20 samples, median %.2f ms, p95 %.2f ms",samples[10],samples[18]))
    try timed("Full validation scan"){_=try v.scan(root.path,full:true)}
    let short=temp.child("Sequence")
    try short.folder()
    let keys=try (0..<100).map{try v.store(Data("let interval = \($0)\n".utf8))}
    var synthetic=Book(root:short.path)
    for i in 0..<10000 {
        synthetic.frames.append(Frame(id:"\(i)",date:Date(),title:"Revision \(i)",files:["App.swift":keys[i%100]],touched:["App.swift"],skipped:0,kind:"自动"))
    }
    try timed("Insert 10,000 synthetic frames, one path, 100 distinct contents"){_=try v.persist(synthetic)}
    let fresh=History(v.home)
    let saved=try timed("Reopen 10,000 frames in a fresh History"){try fresh.book(short)}
    guard saved.frames.count==10000 else {throw Problem("Missing frames")}
    for label in ["First content search","Indexed search"] {
        let results=try timed(label){try fresh.search(saved,"interval = 99",0...9999)}
        guard results.count==199 else {throw Problem("Unexpected search results")}
    }
}
do {try bench()} catch {print(error);exit(1)}

func stress()throws {
    let tmp=URL(fileURLWithPath:ProcessInfo.processInfo.environment["REWIND_WORK_DIR"]!).child(UUID().uuidString)
    defer {try? fm.removeItem(at:tmp)}
    let v=History(tmp.child("Vault"))
    try v.ready()
    let values=try (0..<200).map{try v.store(Data("let refreshInterval = \($0)\n".utf8))}
    let root=tmp.child("Mixed");try root.folder()
    var base=Tree()
    for n in 0..<10000 {
        let name="Source\(n).swift"
        let bytes=Data(("struct Object\(n) {\n"+String(repeating:"    // Example row\n",count:60)+"}\n").utf8)
        base[name]=try v.store(bytes)
        try bytes.write(to:root.child(name))
    }
    var mixed=Book(root:root.path)
    mixed.frames=[Frame(id:"0",date:Date(),title:"Base",files:base,touched:Array(base.keys),skipped:0,kind:"起点")]
    try v.persist(mixed)
    // Seed the SQLite delta format directly. Time reopen and actual incremental operations separately.
    let db=try Database(v.database(root.path))
    let encoder=JSONEncoder()
    try db.transaction {
        for n in 1..<10000 {
            let name="Source\(n%43).swift"
            let frame=Frame(id:String(n),date:Date(),title:"Save",files:[:],touched:[name],skipped:0,kind:"自动")
            let delta=Delta(put:[name:values[n%200]])
            try db.sql("INSERT INTO frames VALUES(?,?,?)",[String(n),String(decoding:try encoder.encode(frame),as:UTF8.self),String(decoding:try encoder.encode(delta),as:UTF8.self)])
        }
        try db.sql("UPDATE project SET revision='mixed'")
    }
    let reader=History(v.home)
    var b=try timed("Mixed 10k paths x 10k seeded history reopen"){try reader.book(root)}
    guard b.frames.count==10000,b.frames.last?.files.count==10000 else {throw Problem("Mixed reopen failed")}
    for n in 0..<43 {
        let f="Source\(n).swift"
        try reader.blob(b.frames.last!.key(f)!).write(to:root.child(f))
    }
    try timed("Mixed first search"){_=try reader.search(b,"refreshInterval",0...9999)}
    try timed("Mixed indexed search"){_=try reader.search(b,"refreshInterval",0...9999)}
    var times=[Double]()
    for n in 0..<20 {
        let name="Source50.swift"
        try Data("let change = \(n)\n".utf8).write(to:root.child(name))
        let before=ProcessInfo.processInfo.systemUptime
        b=try reader.capture(b,events:[name])
        times.append((ProcessInfo.processInfo.systemUptime-before)*1000)
    }
    guard try reader.scan(root.path,full:true).0==b.frames.last!.files else {throw Problem("Mixed mismatch")}
    print(String(format:"Mixed event p95 %.2f ms, full tree verified",times.sorted()[18]))
    for limit in (CommandLine.arguments.contains("--million") ? [50000,100000,1000000]:[50000,100000]) {
    let label=limit==50000 ? "50,000":(limit==100000 ? "100,000":"1,000,000")
    let folder=tmp.child("History-"+String(limit))
    try folder.folder()
    var history=Book(root:folder.path)
    for n in 0..<limit {history.frames.append(Frame(id:String(n),date:Date(),title:"Edit",files:["Notes.swift":values[n%200]],touched:["Notes.swift"],skipped:0,kind:"自动"))}
    try v.persist(history)
    let fresh=History(v.home)
    let many=try timed(label+" frames single path reopen"){try fresh.book(folder)}
    guard many.frames.count==limit else {throw Problem("Incomplete history")}
    try timed(label+" frames single path search"){_=try fresh.search(many,"refreshInterval = 97",0...(limit-1))}
    }
}
if CommandLine.arguments.contains("--stress") {
    do {try stress()} catch {print(error);exit(1)}
}
