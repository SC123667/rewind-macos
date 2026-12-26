import Foundation
func testOne()throws {
    let temp=testRoot.child(UUID().uuidString)
    defer {try? fm.removeItem(at:temp)}
    let root=temp.child("User Code"),v=History(temp.child("Vault")),target=temp.child("Output")
    try root.folder();try target.folder()
    let file=root.child("App.swift")
    var b=Book(root:root.path)
    for i in 0..<10 {
        try Data("let n = \(i)\n".utf8).write(to:file)
        b=try v.capture(b,full:true)
    }
    let synthetic=Studio(v).example(try v.sample())
    let undo=try v.proposal(synthetic,3,.undo,"")
    check(undo.matchingEdits["Palette.swift"]?.count==2 && undo.suggested==["Palette.swift"],"both demo edits verified through ordinary evidence rules")
    var mixed=synthetic
    mixed.frames[3].turn?.evidence=["Palette.swift":EditEvidence.blocks("@@ -7 +7 @@\n-    static let glow = 0.42\n+    static let glow = 0.88\n")]
    let selective=try v.proposal(mixed,3,.undo,"")
    check(selective.suggested.isEmpty && selective.matchingEdits["Palette.swift"]?.count==1,"mixed changes require review")
    let choice=try v.selection(selective,files:["Palette.swift"],chunks:selective.matchingEdits)
    let body=String(decoding:try v.blob(choice.result["Palette.swift"]!),as:UTF8.self)
    check(body.contains("Color.mint") && body.contains("0.42") && body.contains("Polar Lights"),"match only the reported edit and retain later work")
    let run=RegressionRun()
    let hit=try run.locate(0...9){i in try run.probe(v,b,i,"test \"$(awk '{print $4}' App.swift)\" -lt 6")}
    check(hit==6,"bisect identifies first failing snapshot with fresh copies")
    check(try String(contentsOf:file,encoding:.utf8)=="let n = 9\n","probe leaves live file intact")
    check(try run.locate(0...9,linear:true){$0 != 2 && $0 != 9}==2,"linear scan finds an intermittent boundary")
    blocked("wrong baseline"){_=try run.locate(0...2){_ in true}}
    var calls=0
    blocked("unstable retest"){_=try run.locate(0...1){_ in calls+=1;return calls==1}}
    blocked("missing runner is inconclusive"){_=try run.probe(v,b,2,"exit 127")}
    blocked("probe timeout"){_=try run.probe(v,b,2,"sleep 4",timeout:0.1)}
    run.cancel()
    blocked("cancelled probe"){_=try run.probe(v,b,2,"true")}
    let lease=try VaultLease(v)
    withExtendedLifetime(lease){blocked("second writer blocked"){_=try VaultLease(v)}}
    let path=temp.child("Demo.rewind")
    try v.archive(b,to:path)
    check(try Chronicle.read(path){_,_,_,_ in}==10,"archive verified")
    let bytes=try String(contentsOf:path.child("history.json"),encoding:.utf8)
    check(!bytes.contains(root.path),"archive omits absolute source location")
    let trial=try v.rescue(b,3,into:target)
    try v.rememberTrial(trial,b,3,false)
    let info=try v.trials()[0]
    check(info.valid,"trial inventory identity")
    try Data("new file".utf8).write(to:trial.child("New.swift"))
    let plan=try v.mergeTrial(info,b)
    check(plan.paths==["New.swift"] && plan.suggested.isEmpty,"merge previews only trial edits with explicit selection")
    try fm.moveItem(at:trial,to:target.child("Elsewhere"))
    blocked("replaced trial cannot merge"){_=try v.mergeTrial(info,b)}
    let other=temp.child("Other"),orig=temp.child("Template")
    for dir in [other,orig] {try dir.folder();try Data("README".utf8).write(to:dir.child("README.md"))}
    let template=try v.select(orig)
    blocked("shared boilerplate alone cannot relink"){_=try v.linkHistory(template,to:other)}
    let git=temp.child("Assets")
    try git.folder()
    for args in [["init","-q"],["add","."],["commit","-qm","bundle"]] {
        try Data([0,123,234]).write(to:git.child("Logo.png"))
        try Data("code".utf8).write(to:git.child("Main.swift"))
        let status=try v.tool("/usr/bin/git",["-C",git.path,"-c","user.name=Test","-c","user.email=test@example.invalid"]+args)
        guard status.0==0 else {throw Problem("git init failed")}
    }
    let version=try v.select(git)
    let dest=try v.rescue(version,0,into:target)
    check(try v.resources(version,0,to:dest)==1 && Data(contentsOf:dest.child("Logo.png"))==Data([0,123,234]),"resource fill reads recorded Git blob")
    try fm.removeItem(at:root)
    try fm.removeItem(at:v.home)
    let restored=try Chronicle.recover(path,into:target)
    let fresh=History(restored.child("Vault"))
    let copy=try fresh.start()
    try fresh.integrity(copy.root)
    check(copy.frames.count==10 && zip(copy.frames,b.frames).allSatisfy{$0.files==$1.files},"rebuild every revision without source or original vault")
    check(try String(contentsOf:restored.child("Project/App.swift"),encoding:.utf8)=="let n = 9\n","archive materializes latest text")
    let object=path.child("Text/"+b.frames[1].key("App.swift")!)
    try Data("wrong".utf8).write(to:object)
    blocked("archive tamper cannot publish recovery"){_=try Chronicle.recover(path,into:target)}
}
