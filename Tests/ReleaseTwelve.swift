import Foundation
func testTwelve()throws {
    let dir=testRoot.child(UUID().uuidString)
    defer {try? fm.removeItem(at:dir)}
    let root=dir.child("Fixture 仓库"),v=History(dir.child("Vault"))
    try root.folder()
    let app=root.child("App.swift"),other=root.child("Title.swift")
    func git(_ args:String...)throws->String {
        String(decoding:try v.gitRead(root.path,args),as:UTF8.self)
    }
    _=try git("init","-q")
    let base="let a = 0\n"+String(repeating:"// keep\n",count:12)+"let b = 0\n"
    try Data(base.utf8).write(to:app)
    try Data("let title = 0\n".utf8).write(to:other)
    _=try git("add","App.swift","Title.swift")
    _=try git("-c","user.name=Fixture","-c","user.email=fixture@example.invalid","-c","commit.gpgsign=false","commit","-qm","Initial")
    var b=try v.capture(Book(root:root.path),full:true)
    let task=base.replacingOccurrences(of:"= 0",with:"= 1")
    try Data(task.utf8).write(to:app)
    b=try v.capture(b,full:true)
    try Data((task+"// manual\n").utf8).write(to:app)
    try Data("let title = 2\n".utf8).write(to:other)
    _=try git("add","Title.swift")
    let plan=try v.forwardPlan(b,1)
    let selected=try v.selection(plan,files:["App.swift"],chunks:["App.swift":[0]])
    let forward=try v.keepPatch(selected)
    check(String(decoding:forward,as:UTF8.self).contains("+let a = 1"),"selected forward hunk")
    check(!String(decoding:forward,as:UTF8.self).contains("let b = 1"),"unselected hunk omitted")
    blocked("cannot apply forward plan through undo"){_=try v.apply(selected,b)}
    let original=try v.indexIdentity(root.path)
    let lock=root.child(".git/index.lock")
    try Data("busy".utf8).write(to:lock)
    blocked("do not displace another git writer"){_=try v.publishSelection(selected)}
    check(try Data(contentsOf:lock)==Data("busy".utf8),"foreign lock preserved")
    try fm.removeItem(at:lock)
    check(try v.indexIdentity(root.path)==original,"failed publication keeps original index")
    _=try v.publishSelection(selected)
    check(try git("show",":App.swift")==base.replacingOccurrences(of:"a = 0",with:"a = 1"),"stage one hunk only")
    check(try git("show",":Title.swift")=="let title = 2\n","preserves unrelated staged file")
    check(try Data(contentsOf:app)==Data((task+"// manual\n").utf8),"working tree including manual edit unchanged")
    blocked("stale index rejects replay"){_=try v.publishSelection(selected)}
    let refreshed=try v.forwardPlan(b,1)
    let prior=try v.indexIdentity(root.path)
    blocked("overlap with staged edits stops"){_=try v.publishSelection(refreshed)}
    check(try v.indexIdentity(root.path)==prior,"overlap leaves index byte-identical")
    let branch=try v.publishSelection(refreshed,branchTrial:true)!
    check(try Data(contentsOf:branch.child("App.swift"))==Data(task.utf8),"independent trial branch applies only selected task")
    check(try v.indexIdentity(root.path)==prior,"branch trial preserves active index")
    _=try git("restore","--staged","App.swift")
    let stagedB=base.replacingOccurrences(of:"b = 0",with:"b = 8")
    try Data(stagedB.utf8).write(to:app)
    _=try git("add","App.swift")
    try Data((task+"// manual\n").utf8).write(to:app)
    let partial=try v.selection(v.forwardPlan(b,1),files:["App.swift"],chunks:["App.swift":[0]])
    _=try v.publishSelection(partial)
    check(try git("show",":App.swift")==stagedB.replacingOccurrences(of:"a = 0",with:"a = 1"),"same-file manual staged hunk survives")
    check(try Data(contentsOf:app)==Data((task+"// manual\n").utf8),"same-file working edit survives")
    let x=root.child("Fixture.xcodeproj")
    try x.folder();try Data("// project".utf8).write(to:x.child("project.pbxproj"))
    let scan=try v.scan(root.path,full:true).0
    check(Checks.suggested(scan)=="xcodebuild test","capture Xcode package metadata")
    for (s,total,failed) in [("Executed 10 tests, with 2 failures",10,2),("=== 1 failed, 9 passed in 0.1s ===",10,1),("Tests: 3 failed, 12 passed, 15 total",15,3),("test result: ok. 8 passed; 0 failed",8,0),("--- PASS: TestA (0.00s)",1,0)]{
        check(TestReport.read(s)==TestReport(total:total,failed:failed),"parse \(s)")
    }
    let sample=Studio(v).example(try v.sample()),undo=try v.proposal(sample,3,.undo,"")
    check(try v.drill(sample)==sample.frames.last!.files.count,"drill reconstructs independent history and compares latest files")
    let start=try v.store(Data("func a() {one()}\nfunc b() {two()}\n".utf8))
    let end=try v.store(Data("func a() {three()}\nfunc b() {four()}\n".utf8))
    let split=try v.patch(start,end).separatingDeclarations()
    check(split.edits.count==2 && split.symbol(split.edits[1])=="b","split independent adjacent declarations")
    check(split.applying([1])==Data("func a() {one()}\nfunc b() {four()}\n".utf8),"preserve unselected function exactly")
    let checks=RegressionRun()
    let result=try checks.verify(v,undo,"if grep -q mint Palette.swift; then echo 'Tests: 5 failed, 100 total'; exit 1; else echo 'Tests: 95 passed, 95 total'; fi")
    check(result.after.passed && !result.trusted,"a smaller green suite is inconclusive")
    blocked("empty suite is inconclusive"){_=try checks.probe(v,sample,3,"echo 'no tests ran'")}
    let stamp=v.checkStamp(undo,"private command",1,90,false)
    try v.saveReport(result,stamp)
    check(try !String(contentsOf:v.home.child("Reports/"+stamp+".json"),encoding:.utf8).contains("private command"),"local receipt excludes raw command")
    check(stamp != v.checkStamp(undo,"private command",2,90,false),"report fingerprint includes repeats")
    var pair=undo
    pair.moves=["a":"b","b":"a"]
    check(pair.previewFiles("a")==["a","b"],"rename preview includes both sides")
}
