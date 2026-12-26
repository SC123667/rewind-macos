import Foundation

func testRecovery() throws {
    let temp=testRoot.child(UUID().uuidString)
    defer {try? fm.removeItem(at:temp)}
    let h=History(temp.child("vault"))
    let demo=try h.sample()
    let plan=try h.proposal(demo,3,.undo,"")
    let undone=try h.apply(plan,demo)
    check(try h.scan(demo.root).0==plan.result,"in-place undo retains independent edits")
    check(try h.lastRecovery(demo.root)?.pending==false,"durable backup after successful write")
    let restart=History(h.home)
    let redo=try restart.proposal(undone,3,.redo,"")
    let back=try restart.apply(redo,undone)
    check(try h.scan(demo.root).0==plan.current,"restore after restart")
    let trace=try h.trace(Studio(h).example(back),4,"Palette.swift")
    check(trace.first(where:{$0.text.contains("mint")})?.frame==3 && trace.first(where:{$0.text.contains("Polar Lights")})?.frame==4,"line attribution preserves later edit")
    let root=temp.child("新建 Project"), file=root.child("A.swift"), added=root.child("B.swift"), deleted=root.child("C.swift")
    try root.folder()
    func write(_ text:String,_ dest:URL) throws {try Data(text.utf8).write(to:dest,options:.atomic)}
    let before="one\r\nkeep\r\ntwo", after="1\r\nkeep\r\n2"
    try write(before,file);try write("gone",deleted)
    let base=try h.select(root)
    try write(after,file);try write("added",added);try fm.removeItem(at:deleted)
    try fm.setAttributes([.posixPermissions:0o755],ofItemAtPath:file.path)
    let updated=try h.capture(base)
    let task=try h.proposal(updated,1,.undo,"")
    let patch=try h.patch(task.current["A.swift"]!,task.result["A.swift"]!)
    check(patch.edits.count==2,"two independently selectable edits")
    let half=try h.selection(task,files:["A.swift"],chunks:["A.swift":[patch.edits[0].id]])
    let copy=try h.export(half,updated)
    check(try Data(contentsOf:copy.child("A.swift"))==Data("one\r\nkeep\r\n2".utf8),"hunk export preserves CRLF and absent final newline")
    blocked("simulate failure after two writes"){_=try h.apply(task,updated){if $0==2 {throw Problem("interrupted")}}}
    check(try h.scan(root.path).0==task.current && h.lastRecovery(root.path)==nil,"multi-file rollback restores deleted and changed paths")
    let failure=try h.archives(root.path).first!
    check(failure.pending && failure.failure=="interrupted","failed recovery remains inspectable")
    let extracted=try h.export(h.backupCopy(updated,failure,"A.swift"),updated)
    check(try Data(contentsOf:extracted.child("A.swift"))==Data(after.utf8) && !extracted.child("B.swift").exists,"extract only one file from a backup")
    let result=try h.apply(half,updated)
    check(try h.scan(root.path).0==half.result && added.exists && !deleted.exists,"apply selected file and hunk only")
    check(fm.isExecutableFile(atPath:file.path),"preserve executable bit")
    blocked("stale in-place write refused"){_=try h.apply(task,result)}
    try write("manual",file)
    blocked("redo refuses to overwrite later user edit"){_=try h.proposal(result,1,.redo,"")}
    let conflict=try h.proposal(result,1,.undo,"")
    check(conflict.conflicts==["A.swift"],"manual edit must be resolved")
    blocked("unresolved conflict refused"){_=try h.apply(conflict,result)}
    let keep=try h.selection(conflict,files:["B.swift","C.swift"],chunks:[:])
    let kept=try h.apply(keep,result)
    check(try Data(contentsOf:file)==Data("manual".utf8) && !added.exists && deleted.exists,"keep conflict, restore other files")
    let reverse=try h.proposal(kept,1,.redo,"")
    let reverted=try h.apply(reverse,kept)
    check(added.exists && !deleted.exists,"reverse file creation and deletion")
    let choice=try h.selection(conflict,files:["A.swift"],chunks:[:])
    _=try h.apply(choice,reverted)
    check(try Data(contentsOf:file)==Data(before.utf8),"explicit conflict replacement")
    try Data([0,1,2]).write(to:deleted)
    let hidden=try h.proposal(updated,1,.undo,"")
    blocked("never overwrite skipped binary"){_=try h.apply(hidden,updated)}
    try fm.removeItem(at:deleted)
    try fm.createSymbolicLink(at:deleted,withDestinationURL:file)
    blocked("never overwrite skipped link"){_=try h.apply(hidden,updated)}
    try fm.removeItem(at:deleted)
    try write("C.swift\n",root.child(".rewindignore"))
    blocked("recheck exclusions for absent destination"){_=try h.apply(hidden,updated)}
    try fm.removeItem(at:root.child(".rewindignore"))
    let latest=try h.book(root)
    let folder=h.recoveryFolder(root.path)
    let interrupted=Recovery(root:root.path,before:["A.swift":try h.store(Data(after.utf8))],after:["A.swift":try h.store(Data(before.utf8))],modes:[:])
    try JSONEncoder().encode(interrupted).write(to:folder.child("latest.json"))
    blocked("interrupted transaction blocks another undo"){_=try h.apply(hidden,latest)}
    let recover=try h.proposal(latest,1,.redo,"")
    _=try h.apply(recover,latest)
    check(try Data(contentsOf:file)==Data(after.utf8),"recover interrupted operation from journal")
    let report=h.diagnose(try h.book(root),logs:temp.child("missing"))
    check(report.broken==0 && report.verified>0 && report.missingLogs && report.changedCount==0,"diagnose latest snapshot and absent logs")
    try write("corrupt",h.object(demo.frames.last!.files["Palette.swift"]!))
    check(h.diagnose(demo,logs:temp).broken==1,"diagnostics detect corrupted content")
}

func testAdvanced() throws {
    let temp=testRoot.child(UUID().uuidString)
    defer {try? fm.removeItem(at:temp)}
    let h=History(temp.child("vault"))
    let b=try h.sample()
    let task=try h.proposal(b,3,.undo,"")
    let patch=try h.patch(task.current["Palette.swift"]!,task.result["Palette.swift"]!)
    check(patch.edits.count==2,"new demo exposes hunk selection")
    let root=temp.child("sample"), a=root.child("A.swift"), z=root.child("Z.swift")
    try root.folder()
    try Data("let a = 1\n".utf8).write(to:a)
    let first=try h.select(root)
    let start=try h.process([TurnEvent(id:"demo",phase:"start",prompt:"Change A",direct:true)],in:first)
    try Data("let a = 2\n".utf8).write(to:a)
    let mid=try h.capture(start)
    blocked("active task cannot be overwritten"){_=try h.apply(h.proposal(mid,2,.undo,""),mid)}
    let finish=try h.process([TurnEvent(id:"demo",phase:"end")],in:mid)
    let traced=try h.trace(finish,3,"A.swift")
    check(traced.first?.frame==3 && traced.first?.uncertain==false,"trace intermediate edit to completed task")
    var mixed=finish
    mixed.frames[3].turn?.overlap=true
    check(try h.trace(mixed,3,"A.swift").first?.uncertain==true,"overlap reported as uncertain")
    try Data("independent".utf8).write(to:z)
    let action=try h.proposal(finish,3,.undo,"")
    check(action.suggested.isEmpty,"unattributed intermediate save requires review")
    let restored=try h.apply(h.selection(action,files:["A.swift"],chunks:[:]),finish)
    check(try String(contentsOf:a,encoding:.utf8).contains("1") && z.exists,"synchronous task undo retains unrecorded independent file")
    check(restored.frames.last?.touched==["A.swift"] && restored.frames.dropLast().last?.files["Z.swift"] != nil,"recovery frame excludes unrelated pre-existing edits")
    try Data("later".utf8).write(to:z)
    let redo=try h.proposal(restored,3,.redo,"")
    _=try h.apply(redo,restored)
    check(try String(contentsOf:z,encoding:.utf8)=="later","backup restore preserves unrelated later edits")
    let multiline=(0..<900).map{String($0)+"\n"}.joined()
    let tail=try h.patch(h.store(Data(multiline.utf8)),h.store(Data((multiline+"tail\n").utf8)))
    check(tail.edits.first?.old.lowerBound==900,"hunk source extends past 600 preview lines")
    let empty=try h.store(Data())
    check(try h.compare(nil,empty).status=="新增" && h.compare(empty,nil).status=="删除","empty file add and delete are valid")
    let limits=Book(root:root.path,frames:Array(repeating:first.frames[0],count:1500))
    try h.persist(limits,rebuild:true)
    check(try h.select(root).frames.count==1501,"history grows beyond 1,500 frames")
    check(try h.proposal(limits,0,.snapshot,"").result==first.frames[0].files,"export preview works at capacity despite newer changes")
    let portable=Paths(user:root,environment:[:],portable:temp)
    check(portable.vault==temp.child("Rewind Data/Vault"),"portable vault relative to app location")
    let m=Studio(h)
    let original=Language.current
    defer {Language.current=original}
    m.changeLanguage(.en);Language.current = .system;Language.load(h)
    check(Language.current == .en && b.frames[3].displayTitle=="Adjust night colors","English choice persists")
    m.changeLanguage(.zh)
    check(tr("修改")=="修改" && b.frames[3].displayTitle=="调整夜间配色","Chinese choice and titles round trip")
}

func testStudioFlow() throws {
    let temp=testRoot.child(UUID().uuidString)
    defer {try? fm.removeItem(at:temp)}
    let h=History(temp), model=Studio(h)
    let demo=try h.sample()
    model.load(demo,initial:true)
    func wait(_ label:String,_ predicate:()->Bool) throws {
        let until=Date().addingTimeInterval(12)
        while !predicate() && model.error==nil && Date()<until {
            RunLoop.main.run(until:Date().addingTimeInterval(0.02))
        }
        if let error=model.error {throw Problem(error)}
        check(predicate(),label)
    }
    model.trace()
    try wait("studio loads line attribution"){!model.attribution.isEmpty}
    model.tryRestore(.undo)
    try wait("studio prepares a review without touching the project"){model.plan != nil && !model.busy}
    let p=model.plan!,f="Palette.swift"
    let edits=try h.patch(p.current[f]!,p.result[f]!).edits
    model.finish(p,[f],[f:[edits[0].id]],write:true)
    try wait("studio writes selected hunk and exposes backup"){model.plan==nil && !model.busy && model.backupAvailable}
    let text=try String(contentsOf:h.demo.child(f),encoding:.utf8)
    check(text.contains("indigo") && text.contains("0.88") && text.contains("Polar Lights"),"partial undo preserves glow and later title")
    model.tryRestore(.redo)
    try wait("studio opens latest backup preview"){model.plan?.mode == .redo && !model.busy}
    model.finish(model.plan!,[f],[:],write:true)
    try wait("studio completes reverse operation"){model.plan==nil && !model.busy}
    check(try h.scan(demo.root).0==p.current,"studio round trip restores exact file tree")
    model.inspect()
    try wait("studio returns health report"){model.report != nil}
    check(model.report?.backup?.pending==false && model.report?.broken==0,"studio displays intact backup state")
}
