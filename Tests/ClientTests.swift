import Foundation

func testClients() throws {
    let temp=testRoot.child(UUID().uuidString)
    defer {try? fm.removeItem(at:temp)}
    let vault=History(temp)
    var b=try vault.sample()
    let root=b.root, bridge=Bridge(vault:vault)
    typealias Payload=[String:Any]
    func input(_ name:String="beforeSubmitPrompt",_ generation:String="same",_ status:String="completed")->Payload {
        ["hook_event_name":name,"conversation_id":"one","generation_id":generation,"workspace_roots":[root],
         "cursor_version":"2.0","model":"gpt-5","prompt":"Refactor the demo","status":status]
    }
    func cursor(_ p:Payload)->TurnEvent? {CodingClient.cursor.event(p,root:root)}
    let codex:Payload=["hook_event_name":"UserPromptSubmit","session_id":"one","turn_id":"same","cwd":root,"prompt":"Other task"]
    let start=cursor(input())!, other=CodingClient.codex.event(codex,root:root)!
    check(start.id != other.id && start.sessionKey != other.sessionKey,"client namespaces prevent matching ID collisions")
    check(CodingClient.codex.event(input(),root:root)==nil && cursor(codex)==nil,"hook clients cannot impersonate each other by event name")
    check(b.hooks.isEmpty,"no new hooks enabled by default")
    b.cursorEnabled=true;b.tracking = .off;try vault.persist(b)
    check(try vault.book(vault.demo).hooks==[.cursor],"Cursor preference independent of Codex")
    b.tracking = .hook
    check(b.hooks==[.cursor,.codex],"both clients can be enabled")
    let config=try bridge.template(executable:temp.child("Moved App's binary"),client:.cursor)
    let json=try JSONSerialization.jsonObject(with:Data(config.utf8)) as! Payload
    let hooks=json["hooks"] as! [String:[[String:Any]]]
    check(json["version"] as? Int==1 && Set(hooks.keys)==["beforeSubmitPrompt","stop","sessionEnd"] &&
          hooks.values.allSatisfy{($0.first?["command"] as? String)?.hasSuffix("--cursor-hook")==true},"Cursor version 1 command template")
    for (name,value) in [("model","Claude-4"),("model_id","vendor/sonnet-4"),("provider","Anthropic"),("model","Haiku"),("model","Opus")] {
        var event=input();event[name]=value
        var c=codex;c[name]=value
        check(cursor(event)==nil && CodingClient.codex.event(c,root:root)==nil,"unsupported metadata excluded for both clients: "+value)
    }
    var rejected=codex;rejected["transcript_path"]=temp.child(".claude/projects/example.jsonl").path
    check(CodingClient.codex.event(rejected,root:root)==nil,"foreign transcript rejected even with a turn ID")
    var hidden=input();hidden["model"]="Auto"
    check(cursor(hidden)==nil,"automatic routing cannot start a Cursor turn")
    hidden["model"]=nil
    check(cursor(hidden)==nil,"unspecified models cannot start a Cursor turn")
    var wrong=input();wrong["workspace_roots"]=[root,temp.path]
    check(cursor(wrong)==nil && CodingClient.cursor.event(input(),root:temp.path)==nil,"multiple roots and unrelated directories rejected")
    check(cursor(input("afterAgentThought"))==nil && cursor(input("stop","same","unknown"))==nil && cursor(input("beforeSubmitPrompt",""))==nil,"irrelevant and malformed payloads rejected")
    try bridge.arm(root,clients:[.codex])
    check(try !bridge.submit(JSONSerialization.data(withJSONObject:input()),client:.cursor,timeout:0.1),"disabled Cursor bridge cannot enqueue a request")
    bridge.disarm()
    let first=try vault.process([other,start,start],in:b)
    check(first.frames.count==b.frames.count+2 && first.frames.last?.turn?.overlap==true,"overlap marked and duplicate start ignored")
    try Data("let temp = 2".utf8).write(to:vault.demo.child("Forecast.swift"))
    let end=try vault.process([cursor(input("stop"))!,cursor(input("stop"))!],in:first)
    check(end.frames.count==first.frames.count+1 && end.frames.last?.kind=="Cursor" && end.frames.last?.turn?.state=="已结束" && end.frames.last?.touched==["Forecast.swift"],"Cursor stop records the task delta exactly once")
    check(end.frames[b.frames.count].turn?.state=="记录中" && end.frames.last?.turn?.prompt=="Refactor the demo","simultaneous Codex turn remains active and prompts are independent")
    let undo=try vault.proposal(end,end.frames.count-1,.undo,"")
    check(undo.result==b.frames.last?.files,"undo the Cursor interval")
    let failed=try vault.process([cursor(input("beforeSubmitPrompt","fail"))!,cursor(input("stop","fail","error"))!],in:end)
    check(failed.frames.last?.turn?.state=="已中断","Cursor error is not a successful completion")
    let interrupted=try vault.process([cursor(input("beforeSubmitPrompt","cancel"))!,cursor(input("stop","cancel","aborted"))!],in:failed)
    check(interrupted.frames.last?.turn?.state=="已中断","Cursor cancellation")
    let closed=try vault.process([cursor(input("beforeSubmitPrompt","unfinished"))!,cursor(input("sessionEnd",""))!],in:interrupted)
    check(closed.frames.last?.turn?.state=="监听中断" && closed.frames[b.frames.count].turn?.state=="记录中","sessionEnd closes only the correct client")
    let logs=temp.child("logs");try logs.folder()
    var monitor=CodexLog(folder:logs)
    let origins=["other","claude-code","codex_cli_rs","codex_cli_rs"]
    for i in origins.indices {try Data().write(to:logs.child("rollout-\(i).jsonl"))}
    try monitor.reset(root)
    for (i,origin) in origins.enumerated() {
        let payloads:[Payload]=[
            ["type":"session_meta","payload":["id":"session-\(i)","cwd":root,"source":"cli","originator":origin]],
            ["type":"event_msg","payload":["type":"task_started","turn_id":"001"]],
            ["type":"turn_context","payload":["model":i==2 ? "claude-opus":"gpt-5","cwd":root]],
            ["type":"event_msg","payload":["type":"user_message","message":"input-\(i)"]]
        ]
        let data=try payloads.reduce(into:Data()) {d,p in d.append(try JSONSerialization.data(withJSONObject:p));d.append(10)}
        try data.write(to:logs.child("rollout-\(i).jsonl"))
    }
    let accepted=try monitor.poll()
    check(accepted.count==1 && accepted.first?.prompt=="input-3","only recognized Codex CLI with allowed model is associated")
}
