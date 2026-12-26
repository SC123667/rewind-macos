import Foundation

func testPrivacy() throws {
    let tmp=testRoot.child(UUID().uuidString)
    defer {try? fm.removeItem(at:tmp)}
    let root=tmp.child("App"),vault=History(tmp.child("History"))
    let nested=root.child("Private data"),similar=root.child("Private data sample")
    for folder in [root,nested,similar,root.child("Sources/Cache")] {try folder.folder()}
    for name in ["Main.swift","Private data/Key.swift","Private data sample/Public.swift","Sources/Cache/Result.txt","Sources/app.local.json","app.local.json","Sources/Temp.md","api-key.json","service_account.json"] {
        try Data(name.utf8).write(to:root.child(name))
    }
    let rules=root.child(".rewindignore")
    try Data("# Test\nCache/\n/app.local.json\nSources/T?mp.md\n".utf8).write(to:rules)
    let b=try vault.select(root)
    let initial=b.frames.last!.files
    check(initial.count==4 && initial["Sources/app.local.json"] != nil && initial["app.local.json"]==nil,"ignore rules distinguish root and nested files")
    check(initial["Sources/Temp.md"]==nil && initial["Sources/Cache/Result.txt"]==nil,"glob and directory exclusions")
    check(initial["api-key.json"]==nil && initial["service_account.json"]==nil,"sensitive filename variants skipped")
    check(try !vault.object(digest(Data("service_account.json".utf8))).exists,"excluded file bytes never reach the object store")
    var settings=try vault.settings()
    settings.folders=[nested.path]
    settings.savesPrompts=false
    try vault.saveSettings(settings)
    check(try !vault.settings().savesPrompts && vault.settings().excludes(nested.child("More").path),"folder exclusions and prompt preference persist")
    let current=try vault.capture(b)
    check(current.frames.last?.files["Private data/Key.swift"]==nil && current.frames.last?.files["Private data sample/Public.swift"] != nil,"folder matching respects path components")
    let restored=try vault.proposal(current,0,.snapshot,"")
    check(restored.result["Private data/Key.swift"]==nil,"historical recovery respects current exclusions")
    blocked("excluded single-file export blocked"){_=try vault.proposal(current,0,.single,"Private data/Key.swift")}
    let secret="synthetic-private-prompt"
    let start=TurnEvent(id:"session-test",phase:"start",prompt:secret,sessionKey:"s")
    let open=try vault.process([start,TurnEvent(id:start.id,phase:"prompt",prompt:secret)],in:current)
    check(open.frames.last?.turn?.promptHidden==true && open.frames.last?.turn?.prompt=="","log prompt and subsequent messages suppressed")
    let bridge=Bridge(vault:vault)
    try bridge.arm(root.path)
    let payload=try JSONSerialization.data(withJSONObject:["session_id":"two","turn_id":"test","cwd":root.path,"hook_event_name":"UserPromptSubmit","prompt":secret])
    let done=DispatchSemaphore(value:0)
    DispatchQueue.global().async {
        if (try? bridge.submit(payload,timeout:4))==true {done.signal()}
    }
    var queue=[(URL,TurnEvent)]()
    for _ in 0..<100 {
        queue=try bridge.pending(root.path)
        if !queue.isEmpty {break}
        Thread.sleep(forTimeInterval:0.02)
    }
    check(try queue.count==1 && !String(contentsOf:queue[0].0,encoding:.utf8).contains(secret),"synchronous requests sanitized before writing to disk")
    let both=try vault.process(queue.map{$0.1},in:open)
    bridge.approve(queue)
    check(done.wait(timeout:.now()+2) == .success,"prompt suppression preserves acknowledgement")
    let cleaned=try vault.closeStaleHooks(both)
    check(cleaned.frames.last?.turn?.state=="监听中断" && cleaned.frames.dropLast().last?.turn?.state=="记录中","missing hook stop does not close a concurrent log task")
    settings.savesPrompts=true;try vault.saveSettings(settings)
    let finished=try vault.process([TurnEvent(id:start.id,phase:"prompt",prompt:secret),TurnEvent(id:start.id,phase:"end")],in:cleaned)
    check(try !String(decoding:JSONEncoder().encode(History(vault.home).book(root)),as:UTF8.self).contains(secret),"late prompt cannot expose a private turn after preference change")
    let later=try vault.process([TurnEvent(id:"new",phase:"start",sessionKey:"s"),start],in:finished)
    check(later.frames.last?.turn?.state=="记录中","a delayed duplicate does not interrupt the next task")
    settings.folders=[root.path];try vault.saveSettings(settings)
    blocked("excluded project blocks manual scan"){_=try vault.scan(root.path)}
    check(try !bridge.submit(payload,timeout:0.1),"excluded project blocks synchronous request")
    let old=try Data(contentsOf:vault.database(root.path))
    _=try vault.process([TurnEvent(id:"skip",phase:"start",prompt:secret)],in:later)
    check(try Data(contentsOf:vault.database(root.path))==old,"excluded project history untouched")
    bridge.disarm()
    settings.folders=[];try vault.saveSettings(settings)
    try Data("!unsupported".utf8).write(to:rules)
    blocked("invalid rule stops scan"){_=try vault.scan(root.path)}
    try fm.removeItem(at:rules)
    try fm.createSymbolicLink(at:rules,withDestinationURL:root.child("Main.swift"))
    blocked("symlink ignore file refused"){_=try vault.scan(root.path)}
    let legacy=try JSONDecoder().decode(RecorderSettings.self,from:Data(#"{"discover":false}"#.utf8))
    check(legacy.savesPrompts && legacy.folders.isEmpty,"old preferences remain readable")
}
