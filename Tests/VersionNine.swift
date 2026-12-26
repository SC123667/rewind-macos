import Foundation

func testNine()throws {
    let root=testRoot.child(UUID().uuidString)
    defer {try? fm.removeItem(at:root)}
    let project=root.child("Example Repo"),folder=root.child("救援"),vault=root.child("Vault")
    try project.folder();try folder.folder()
    let h=History(vault)
    let a=project.child("A.swift"),b=project.child("B.py")
    try Data("let value = 1\n".utf8).write(to:a)
    try Data("password = 'exampleOnly'\n".utf8).write(to:b)
    let input=try h.inventory(project.path)
    check(input.risks==["B.py"] && !vault.child("Objects").exists && !h.recorded(project.path),"intake checks before recording")
    let initial=try h.select(project)
    let functions=root.child("Symbols")
    try functions.folder()
    let code=functions.child("Func.swift")
    try Data("func paint() {\n    draw(1)\n}\n".utf8).write(to:code)
    let first=try h.select(functions)
    try Data("func paint() {\n    draw(2)\n}\n".utf8).write(to:code)
    let latest=try h.capture(first)
    check(try h.search(latest,"paint",1...1,functions:true).first?.after.contains("draw(2)")==true,"function body edits with unchanged declaration")
    check(functionRows("def paint():\n    pass\ndef erase():\n    pass","paint").count==2,"Python block stops at next declaration")
    if ProcessInfo.processInfo.environment["REWIND_DISK_TEST"]=="1" {
        let encrypted=root.child("Empty.sparsebundle")
        try VaultDisk.create(encrypted,password:UUID().uuidString,remember:false)
        check(encrypted.child("Info.plist").exists,"macOS encrypted sparse bundle without Keychain")
    }
    var inFlight=try h.process([TurnEvent(id:"nine",phase:"start",prompt:"fixture prompt",direct:true)],in:initial)
    try Data("let value = 2\n".utf8).write(to:a)
    inFlight=try h.process([TurnEvent(id:"nine",phase:"files",prompt:"A.swift")],in:inFlight)
    try Data("ordinary save\n".utf8).write(to:b)
    let finished=try h.process([TurnEvent(id:"nine",phase:"end")],in:inFlight)
    let review=try h.proposal(finished,2,.undo,"")
    check(review.suggested.isEmpty && review.caution["A.swift"] != nil && review.caution["B.py"] != nil,"path evidence alone cannot authorize content in a mixed task")
    let changes=try h.search(finished,"value\\s*=\\s*2",0...2,regex:true,source:"Codex",pathFilter:".swift")
    check(changes.count==1 && changes.first?.path=="A.swift","regex plus file and source filters")
    blocked("bad regular expression rejected"){_=try h.search(finished,"(",0...2,regex:true)}
    let audit=try h.audit(finished)
    check(audit.files.contains("B.py"),"historic secret warning survives subsequent edit")
    let redacted=try h.redact(project.path,turn:"nine")
    check(redacted.frames.allSatisfy{($0.turn?.prompt ?? "").isEmpty} && !redacted.frames.last!.title.contains("fixture"),"erase a task prompt and title")
    let gone=try h.redact(project.path,file:"B.py")
    check(try gone.frames.allSatisfy{$0.key("B.py")==nil} && h.scan(project.path).0["B.py"]==nil && b.exists,"remove file history without removing original")
    let second=root.child("New home/Vault")
    try h.moveCopy(to:second)
    check(try History(second).book(project).frames.count==3 && h.database(project.path).exists,"copy vault preserves source and SQLite timeline")
    blocked("no overwriting vault migration"){try h.moveCopy(to:second)}
    let saved=try h.book(project)
    let moved=root.child("Moved")
    try fm.moveItem(at:project,to:moved)
    let recovered=try h.rescue(saved,2,into:folder)
    check(try String(contentsOf:recovered.child("A.swift"),encoding:.utf8)=="let value = 2\n" && !project.exists,"rescue works with original root missing")
    let relinked=try h.linkHistory(saved,to:moved)
    check(relinked.root==moved.path && relinked.frames.count==3 && relinked.mode == .off,"relink copies history and leaves hooks off")
    let key=saved.frames[2].key("A.swift")!
    let old=try Data(contentsOf:h.object(key))
    try Data("broken".utf8).write(to:h.object(key))
    blocked("damaged blob cannot produce a partial rescue"){_=try h.rescue(saved,2,into:folder)}
    try old.write(to:h.object(key))
    let git=root.child("work")
    try git.folder()
    func run(_ args:[String])throws {
        let result=try h.tool("/usr/bin/git",["-C",git.path,"-c","user.name=Rewind","-c","user.email=test@example.invalid"]+args)
        guard result.0==0 else {throw Problem("git fixture failed")}
    }
    try run(["init","-q"])
    let file=git.child("Main.swift")
    try Data("first\n".utf8).write(to:file)
    try run(["add","."]);try run(["commit","-qm","first"])
    let start=try h.select(git)
    guard let point=start.frames[0].git else {throw Problem("Cannot identify git fixture")}
    try Data("staged\n".utf8).write(to:file);try run(["add","."])
    try Data("unstaged\n".utf8).write(to:file)
    let changed=try h.capture(start)
    let status=try h.gitReview(git.path)
    check(status.staged.contains("Main.swift") && status.unstaged.contains("Main.swift"),"read-only index and working tree inspector")
    check(try h.commitDiff(changed,1,"Main.swift",point.commit).plus==1,"commit to snapshot diff")
    let work=try h.rescue(start,0,into:folder,worktree:true)
    check(try h.gitPoint(work.path)?.identity != point.identity && String(contentsOf:work.child("Main.swift"),encoding:.utf8)=="first\n" && String(contentsOf:file,encoding:.utf8)=="unstaged\n","detached trial preserves live edits")
    let prior=try h.proposal(changed,1,.undo,"")
    try run(["commit","-qm","second"])
    blocked("same branch new commit invalidates old preview"){_=try h.apply(prior,changed)}
    let boundary=try h.capture(changed)
    check(boundary.frames.count==3 && boundary.frames.last?.git?.commit != point.commit,"commit-only boundary")
    let bridge=Bridge(vault:h)
    var prefs=try h.settings()
    prefs.pinned=[git.path];prefs.privateRoots=[git.path]
    try h.saveSettings(prefs)
    try bridge.arm(moved.path)
    _=try bridge.pending(git.path,clients:[.codex],background:true)
    let event=try JSONSerialization.data(withJSONObject:["cwd":git.path,"session_id":"isolated","turn_id":"one","hook_event_name":"UserPromptSubmit","prompt":"do not store"])
    let done=DispatchSemaphore(value:0)
    DispatchQueue.global().async {if (try? bridge.submit(event,timeout:3))==true {done.signal()}}
    var pending=[(URL,TurnEvent)]()
    for _ in 0..<100 {
        pending=try bridge.pending(git.path,clients:[.codex],background:true)
        if !pending.isEmpty {break}
        usleep(15000)
    }
    check(try bridge.pending(moved.path).isEmpty && pending.count==1 && pending.first?.1.prompt=="","pinned hooks isolated and per-folder privacy applied")
    bridge.approve(pending)
    check(done.wait(timeout:.now()+3) == .success,"pinned hook acknowledged")
    bridge.disarm()
}
