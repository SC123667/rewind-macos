import Foundation
func testEleven()throws {
    let dir=testRoot.child(UUID().uuidString)
    defer {try? fm.removeItem(at:dir)}
    let v=History(dir.child("Data")),b=try v.sample()
    try withExtendedLifetime(VaultLease(v)) {}
    let rollbacks=v.home.child(".Upgrades")
    let copies=try fm.contentsOfDirectory(at:rollbacks,includingPropertiesForKeys:nil)
    check(copies.count==1,"automatic upgrade creates one rollback folder")
    let preflightHistory=History(copies[0]),saved=try preflightHistory.book(v.demo)
    check(saved.frames.map(\.id)==b.frames.map(\.id),"upgrade preserves frame IDs")
    check(try preflightHistory.audit(saved).bad.isEmpty,"upgrade keeps objects independently readable")
    try withExtendedLifetime(VaultLease(v)) {}
    check(try fm.contentsOfDirectory(atPath:rollbacks.path).count==1,"reopen skips duplicate upgrade copy")
    let future=History(dir.child("Future"))
    try future.ready()
    try Data("1.10.0".utf8).write(to:future.home.child(".writer-version"))
    blocked("prevent writer opening newer vault"){_=try VaultLease(future)}
    let book=Studio(v).example(b)
    let run=RegressionRun(),p=try v.proposal(book,3,.undo,"")
    let answer=try run.verify(v,p,Checks.palette,repeats:2)
    check(!answer.before.passed && answer.after.passed,"fresh before and after copies repair theme and keep later title")
    check(try v.scan(b.root,full:true).0==p.current,"verification never applied undo")
    let q=try v.proposal(book,5,.undo,"")
    let result=try run.verify(v,q,Checks.demo)
    check(!result.before.passed && result.after.passed,"verify regression candidate against current version")
    blocked("no empty selection test"){_=try run.verify(v,v.selection(q,files:[],chunks:[:]),"true")}
    blocked("dependency error with exit 1 is inconclusive"){_=try run.probe(v,b,2,"echo 'Module not found' >&2; exit 1")}
    check(try run.probe(v,b,2,"yes foo | head -c 200000; true"),"large output drained")
    try v.saveRecipe(b.root,Checks.demo)
    check(try v.recipe(b.root)==Checks.demo,"local recipe roundtrip")
    try v.saveRecipe(b.root,"")
    check(!v.recipeURL(b.root).exists,"forget local recipe")
    let old=try v.store(Data(("func doWork() {}\n"+String(repeating:" ",count:260)).utf8)),caller=try v.store(Data("doWork()".utf8))
    let risk=try v.risks(["Test.swift":old,"App.swift":caller],["App.swift":caller],inspectReferences:true)
    check(risk.contains{$0.path=="App.swift" && $0.title.contains("doWork")},"reference caution after declaration removal")
    check(risk.filter{$0.path=="Test.swift"}.count==2,"deleted test and content reduction")
    let adjacent=Patch(before:linesOfData(Data("blue\nmanual\n".utf8)),after:linesOfData(Data("red\nprior\n".utf8)),edits:[EditRange(old:0..<2,new:0..<2)])
    let tokens=[EditEvidence.token(Data("red\n".utf8),Data("blue\n".utf8))]
    let split=adjacent.separating(tokens)
    let ids=EditEvidence.matching(split,tokens)
    check(ids==[0] && split.applying(ids)==Data("red\nmanual\n".utf8),"adjacent manual edit survives line selection")
    check(EditEvidence.matching(split,tokens+tokens).isEmpty,"ambiguous duplicate block never suggested")
    let found=try v.quickFind("project:Aurora client:codex file:Palette.swift",book,[])
    check(found.first?.frame==b.frames[3].id,"command palette combines project client and file")
    check(try v.quickFind("code:refreshInterval",book,[]).first?.frame==b.frames[5].id,"command palette code index")
    try v.resetSearchIndex(b.root)
    check(try !v.quickFind("code:refreshInterval",book,[]).isEmpty,"rebuild search without changing history")
    var settings=RecorderSettings(discover:true)
    check(settings.needsIntake(b.root,recorded:false) && !settings.allowsPrompt(b.root),"newly discovered project held for review")
    settings.reviewNew=false
    check(!settings.needsIntake(b.root,recorded:false) && !settings.allowsPrompt(b.root),"automatic capture omits prompts")
    settings.promptConsent=[b.root]
    check(settings.allowsPrompt(b.root),"prompt recording requires project consent")
    settings.privateRoots=[b.root]
    check(!settings.allowsPrompt(b.root),"private overrides consent")
    let oldArchive=dir.child("First.rewind"),again=dir.child("Next.rewind")
    try v.archive(b,to:oldArchive)
    try v.archive(b,to:again,reusing:oldArchive)
    try fm.removeItem(at:oldArchive)
    check(try Chronicle.read(again){_,_,_,_ in}==6,"incremental archive independent of prior copy")
    if ProcessInfo.processInfo.environment["REWIND_DISK_TEST"]=="1" {
        let dmg=dir.child("Archive.dmg"),password=UUID().uuidString
        try v.sealedArchive(b,dmg,password)
        let mountInfo=Pipe()
        let p=Process(),pipe=Pipe()
        p.executableURL=URL(fileURLWithPath:"/usr/bin/hdiutil")
        p.arguments=["attach","-plist","-readonly","-nobrowse","-noautoopen","-stdinpass",dmg.path]
        p.standardInput=pipe;p.standardOutput=mountInfo
        try p.run()
        try pipe.fileHandleForWriting.write(contentsOf:Data(password.utf8))
        try pipe.fileHandleForWriting.close()
        let output=mountInfo.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus==0 else {throw Problem("Cannot mount encrypted archive")}
        guard let details=try PropertyListSerialization.propertyList(from:output,format:nil) as? [String:Any],
              let devices=details["system-entities"] as? [[String:Any]],
              let point=devices.compactMap({$0["mount-point"] as? String}).first else {throw Problem("Missing mount point")}
        let mount=URL(fileURLWithPath:point)
        defer {_=try? v.tool("/usr/bin/hdiutil",["detach",mount.path])}
        check(try Chronicle.read(mount.child("History.rewind")){_,_,_,_ in}==6,"encrypted archive mounts and verifies")
    }
    let folder=v.recoveryFolder(b.root)
    try folder.folder()
    var interrupted=Recovery(root:b.root,before:[:],after:[:],modes:[:])
    for f in ["Palette.swift","Forecast.swift"] {
        interrupted.before[f]=p.current[f];interrupted.after[f]=b.frames[2].files[f]
    }
    try JSONEncoder().encode(interrupted).write(to:folder.child("latest.json"))
    try v.blob(interrupted.after["Forecast.swift"]!).write(to:v.demo.child("Forecast.swift"))
    let resume=try v.reverse(b,v.scan(b.root,full:true).0,resume:true)
    check(resume.paths==["Palette.swift"],"resume skips completed file")
    let completed=try v.apply(resume,b)
    let rollback=try v.proposal(completed,0,.redo,"")
    check(rollback.result==p.current,"rollback after resume includes already written files")
    _=try v.apply(rollback,completed)
    try Data("changed".utf8).write(to:v.demo.child("Forecast.swift"))
    blocked("verification rejects stale plan"){_=try run.verify(v,p,"true")}
}
