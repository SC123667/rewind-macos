import Foundation
private typealias Record=[String:Any]
private func line(_ row:Record) throws ->Data {
    var data=try JSONSerialization.data(withJSONObject:row)
    data.append(10)
    return data
}
private func append(_ url:URL,_ row:Record) throws {
    let h=try FileHandle(forWritingTo:url);defer{try? h.close()}
    try h.seekToEnd();try h.write(contentsOf:line(row))
}
func testCodex() throws {
    let temp=testRoot.child(UUID().uuidString)
    let vault=History(temp)
    defer{try? fm.removeItem(at:temp)}
    let b=try vault.sample()
    let dir=temp.child("logs")
    try dir.folder()
    let log=dir.child("rollout-studio.jsonl")
    let other=dir.child("rollout-other.jsonl")
    func meta(_ path:String)->Record {["type":"session_meta","payload":["cwd":path,"source":"cli","originator":"codex_cli_rs","id":"thread"]]}
    func event(_ t:String,_ id:String)->Record {["type":"event_msg","payload":["type":t,"turn_id":id]]}
    let prompt:Record=["type":"response_item","payload":["type":"message","role":"user","content":[["type":"input_text","text":"调整刷新间隔\n保留城市列表"]]]]
    try line(meta(b.root)).write(to:log)
    try line(meta(temp.path)).write(to:other)
    try append(log,event("task_started","old"))
    try append(log,prompt)
    var watcher=CodexLog(folder:dir)
    try watcher.reset(b.root)
    check(try watcher.poll().isEmpty,"no historical prompt ingestion")
    try append(other,event("task_started","x"))
    try append(other,prompt)
    check(try watcher.poll().isEmpty,"unrelated directory ignored")
    try append(log,event("task_started","now"))
    try append(log,["type":"turn_context","payload":["turn_id":"now","cwd":b.root]])
    try append(log,prompt)
    try append(log,["type":"event_msg","payload":["type":"user_message","message":"调整刷新间隔\n保留城市列表"]])
    let first=try vault.process(watcher.poll(),in:b)
    check(first.frames.count==7 && first.frames.last!.files==b.frames.last!.files,"pre-edit snapshot")
    check(first.frames.last?.turn?.prompt=="调整刷新间隔\n保留城市列表","multiline prompt and duplicate suppression")
    let f=vault.demo.child("Forecast.swift")
    try Data("let value=10".utf8).write(to:f)
    let middle=try vault.capture(first)
    try Data("let value=12".utf8).write(to:f)
    try append(log,event("task_complete","now"))
    let end=try vault.process(watcher.poll(),in:middle)
    check(end.parent(8)==6 && end.frames.last?.touched==["Forecast.swift"],"turn spans intermediate snapshot")
    let restored=try vault.proposal(end,8,.undo,"")
    check(restored.result==b.frames.last!.files,"undo complete turn")
    check(try vault.book(vault.demo).frames.last?.turn?.prompt==end.frames.last?.turn?.prompt,"original instruction persists")
    check(try watcher.poll().isEmpty,"no replay on next poll")
    try Data("let value=18".utf8).write(to:f)
    let delayed=try vault.process([TurnEvent(id:"late",phase:"start"),TurnEvent(id:"late",phase:"end")],in:end)
    check(delayed.parent(10)==8 && delayed.frames.last?.turn?.origin.contains("延迟")==true,"late event falls back to preceding checkpoint")
    let multi=try vault.process([TurnEvent(id:"a",phase:"start"),TurnEvent(id:"b",phase:"start"),TurnEvent(id:"b",phase:"abort"),TurnEvent(id:"a",phase:"end")],in:delayed)
    check(multi.frames.suffix(2).allSatisfy{$0.turn?.overlap==true} && multi.frames[13].turn?.state=="已中断","overlap and interrupted turns")
    let bridge=Bridge(vault:vault)
    try bridge.arm(b.root)
    let bad=try line(["cwd":temp.path,"hook_event_name":"Stop","turn_id":"c","session_id":"t"])
    check(try !bridge.submit(bad,timeout:0.1),"reject wrong hook directory")
    var latest=multi
    for name in ["UserPromptSubmit","Stop"] {
        let payload=try line(["cwd":b.root,"hook_event_name":name,"turn_id":"c","session_id":"t","prompt":"同步任务"])
        let done=DispatchSemaphore(value:0)
        DispatchQueue.global().async {
            if (try? bridge.submit(payload,timeout:4))==true {done.signal()}
        }
        var queue=[(URL,TurnEvent)]()
        for _ in 0..<100 {
            queue=try bridge.pending(b.root)
            if !queue.isEmpty {break}
            usleep(15000)
        }
        latest=try vault.process(queue.map{$0.1},in:latest)
        bridge.approve(queue)
        check(done.wait(timeout:.now()+2) == .success,"hook confirms "+name+" after persistence")
        if name=="UserPromptSubmit" {try Data("let value=33".utf8).write(to:f)}
    }
    check(latest.frames.last?.turn?.origin=="同步 Hook" && latest.frames.last?.touched==["Forecast.swift"],"hook snapshots cover exact interval")
    let dangling=try vault.process([TurnEvent(id:"rejected",phase:"start",direct:true,sessionKey:"one")],in:latest)
    let retry=try vault.process([TurnEvent(id:"retry",phase:"start",direct:true,sessionKey:"one")],in:dangling)
    check(retry.frames.last?.turn?.overlap==false && retry.frames.dropLast().last?.turn?.state=="监听中断","retry closes rejected request")
    let concurrent=try vault.process([TurnEvent(id:"other",phase:"start",direct:true,sessionKey:"two")],in:retry)
    let closed=try vault.process([TurnEvent(id:"exit",phase:"close",direct:true,sessionKey:"one")],in:concurrent)
    check(closed.frames.last?.turn?.state=="记录中" && closed.frames.dropLast().last?.turn?.state=="监听中断","session end respects unrelated active session")
    let parsed=ChangeLine.parse("@@ -10,3 +20,4 @@\n same\n-old\n+new\n+extra\n end\n")
    let pairs=PairLine.align(parsed)
    check(pairs.count==5 && pairs[2].left?.old=="11" && pairs[2].right?.new=="21","parallel hunk line numbers")
    check(pairs[3].left==nil && pairs[3].right?.new=="22" && pairs[4].left?.old=="12","unequal hunk alignment")
    let only=try vault.scan(fm.currentDirectoryPath,full:true).0
    check(only.keys.contains("Sources/History.swift") && !only.keys.contains(where:{$0.hasPrefix("Vault/") || $0.hasPrefix("Backups/") || $0.hasPrefix("dist/")}),"self project excludes history and backups")
    bridge.disarm()
    check(try !bridge.submit(bad,timeout:0.1),"paused bridge fails open")
}

func testDesktop() throws {
    let tmp=testRoot.child(UUID().uuidString)
    let projects=Paths.current.user.child("Rewind-Tests-"+UUID().uuidString)
    let vault=History(tmp)
    let logs=tmp.child("logs"), a=projects.child("Alpha"), b=projects.child("Beta"), c=projects.child("Off")
    defer {try? fm.removeItem(at:tmp);try? fm.removeItem(at:projects)}
    for dir in [logs,a,b,c] {try dir.folder()}
    let x=a.child("same.swift"), y=b.child("same.swift")
    try Data("first A".utf8).write(to:x);try Data("first B".utf8).write(to:y)
    var off=Book(root:c.path);off.tracking = .off;try vault.persist(off)
    var hook=try vault.select(a);hook.tracking = .hook;try vault.persist(hook)
    let pref=try Data(contentsOf:vault.prefs)
    func event(_ t:String,_ id:String)->Record {["type":"event_msg","payload":["type":t,"turn_id":id]]}
    func input(_ value:String)->Record {["type":"response_item","payload":["type":"message","role":"user","content":[["type":"input_text","text":value]]]]}
    func make(_ name:String,_ project:URL,_ origin:String="Codex Desktop",_ source:String="user")throws ->URL {
        let f=logs.child("rollout-"+name+".jsonl")
        try line(["type":"session_meta","payload":["cwd":project.path,"source":"vscode","originator":origin,"thread_source":source,"id":name]]).write(to:f)
        return f
    }
    let alpha=try make("one",a),beta=try make("two",a),blocked=try make("off",c)
    let sub=try make("sub",b,"Codex Desktop","subagent"),cli=try make("cli",b,"codex_cli_rs")
    let missing=try make("missing",projects.child("Missing"))
    try append(alpha,event("task_started","old"));try append(alpha,input("should not import"))
    try append(alpha,event("task_complete","old"))
    try append(beta,event("task_started","live"))
    try append(beta,["type":"turn_context","payload":["cwd":b.path]])
    try append(beta,input("Beta live"))
    var scoped=CodexLog(folder:logs)
    check(try scoped.projects(selected:a.path).isEmpty,"default mode cannot follow a task into a different folder")
    var desktop=DesktopRecorder(log:CodexLog(folder:logs,discover:true))
    let joined=try desktop.poll(vault,selected:nil)
    check(joined.count==1 && joined[b.path]?.frames.last?.turn?.origin.contains("中途")==true,"attach only to unfinished desktop task, use turn cwd")
    check(try vault.book(a).frames.count==1,"completed historical tasks skipped")
    for f in [alpha,blocked,sub,cli,missing] {
        try append(f,event("task_started","next"));try append(f,input("Alpha new"))
    }
    let first=try desktop.poll(vault,selected:nil)
    check(first.count==1 && first[a.path]?.frames.last?.turn?.prompt=="Alpha new","automatic discovery even with dedicated Hook and no selection")
    check(desktop.running==Set([a.path,b.path]) && desktop.errors.count==1,"two projects active despite inaccessible third project")
    check(try vault.book(c).frames.isEmpty && vault.book(b).frames.count==1,"opt out, unrelated CLI and subagent excluded")
    try Data("new A".utf8).write(to:x);try Data("new B".utf8).write(to:y)
    try append(alpha,event("task_complete","next"));try append(beta,event("turn_aborted","live"))
    let completed=try desktop.poll(vault,selected:b.path)
    let af=completed[a.path]!.frames.last!,bf=completed[b.path]!.frames.last!
    check(af.turn?.state=="已结束" && bf.turn?.state=="已中断" && desktop.running.isEmpty,"desktop completion and interruption separated")
    check(try vault.blob(af.files["same.swift"]!)==Data("new A".utf8) && vault.blob(bf.files["same.swift"]!)==Data("new B".utf8),"identically named files in distinct projects isolated")
    check(try Data(contentsOf:vault.prefs)==pref,"background work never switches selection")
    _=try desktop.poll(vault,selected:nil)
    check(try desktop.poll(vault,selected:nil).isEmpty,"no duplicate desktop turns")
    try append(alpha,event("task_started","next2"))
    let partial=try line(input("partial input"))
    let writer=try FileHandle(forWritingTo:alpha)
    try writer.seekToEnd();try writer.write(contentsOf:partial.dropLast())
    check(try desktop.poll(vault,selected:nil).isEmpty,"wait for complete log line")
    try writer.write(contentsOf:Data([10]));try writer.close()
    check(try desktop.poll(vault,selected:nil)[a.path]?.frames.last?.turn?.prompt=="partial input","finish split input")
    try desktop.pause(vault)
    try append(alpha,event("task_started","during pause"));try append(alpha,input("ignored"))
    check(try desktop.poll(vault,selected:nil).isEmpty && vault.book(a).frames.last?.turn?.state=="监听中断","global pause avoids backlog")
    check(!Paths.current.permitsDiscovery(Paths.current.user.path) && !Paths.current.permitsDiscovery(Paths.current.user.child("Documents").path) && !Paths.current.permitsDiscovery(Paths.current.sessions.path) && !Paths.current.permitsDiscovery(Paths.current.vault.path) && !Paths.current.permitsDiscovery("/Volumes/Example"),"broad, private and recursive roots excluded")
}
