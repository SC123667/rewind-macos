import Foundation
import Darwin

enum CodingClient:String,Codable,CaseIterable {
    case codex="Codex", cursor="Cursor"
    var flag:String {self == .codex ? "--codex-hook":"--cursor-hook"}

    // Filter source metadata, never the text of a user's prompt.
    static func excluded(_ payload:[String:Any])->Bool {
        let markers=["claude","anthropic","sonnet","haiku","opus"]
        for key in ["model","model_id","model_provider","provider","originator","client","source","agent_type"] {
            if let value=payload[key] as? String,markers.contains(where:value.lowercased().contains) {return true}
        }
        if let path=payload["transcript_path"] as? String, path.lowercased().contains("/.claude/") {return true}
        return false
    }

    func event(_ p:[String:Any],root:String)->TurnEvent? {
        guard !Self.excluded(p),p["agent_id"] as? String == nil,p["subagent_type"] as? String == nil,
              let name=p["hook_event_name"] as? String else {return nil}
        func matches(_ path:String)->Bool {
            path.hasPrefix("/") && URL(fileURLWithPath:path).standardizedFileURL.resolvingSymlinksInPath().path==root
        }
        let session:String, turn:String, phase:String
        switch self {
        case .codex:
            guard let id=p["session_id"] as? String,!id.isEmpty,
                  let cwd=p["cwd"] as? String,matches(cwd),
                  p["conversation_id"]==nil,p["cursor_version"]==nil,
                  ["UserPromptSubmit","Stop","SessionEnd"].contains(name) else{return nil}
            session=id
            turn=p["turn_id"] as? String ?? ""
            phase=name=="SessionEnd" ? "close":name=="Stop" ? "end":"start"
            if phase=="close" && turn.isEmpty {
                guard let path=p["transcript_path"] as? String,
                      URL(fileURLWithPath:path).lastPathComponent.hasPrefix("rollout-"),path.hasSuffix(".jsonl") else{return nil}
            } else if turn.isEmpty {return nil}
        case .cursor:
            guard let id=p["conversation_id"] as? String,!id.isEmpty,
                  let version=p["cursor_version"] as? String,!version.isEmpty,
                  let roots=p["workspace_roots"] as? [String],roots.count==1,matches(roots[0]) else{return nil}
            session=id
            turn=p["generation_id"] as? String ?? ""
            switch name {
            case "beforeSubmitPrompt":
                // Automatic routing can hide the underlying model. Only attach
                // a new Cursor turn when the client identifies a concrete model.
                let models=["model_id","model"].compactMap{p[$0] as? String}
                    .map{$0.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()}
                guard models.contains(where:{!["","auto","default","unknown","automatic","auto-select"].contains($0)}),
                      let prompt=p["prompt"] as? String,!prompt.isEmpty,!turn.isEmpty else{return nil}
                phase="start"
            case "stop":
                guard let status=p["status"] as? String,["completed","aborted","error"].contains(status),!turn.isEmpty else{return nil}
                phase=status=="completed" ? "end":"abort"
            case "sessionEnd":phase="close"
            default:return nil
            }
        }
        let prompt=phase=="start" ? String((p["prompt"] as? String ?? "").prefix(65536)):""
        // Keep legacy Codex IDs stable, and use a disjoint namespace for Cursor.
        let prefix=self == .cursor ? "cursor:":""
        return TurnEvent(id:prefix+TurnEvent.key(session,turn),phase:phase,prompt:prompt,direct:true,
                         sessionKey:prefix+digest(Data(session.utf8)),client:self)
    }
}

extension Book {
    var hooks:Set<CodingClient> {
        var enabled=Set<CodingClient>()
        if mode == .hook {enabled.insert(.codex)}
        if cursorEnabled==true {enabled.insert(.cursor)}
        return enabled
    }
}

struct Bridge {
    let vault:History
    var inbox:URL {vault.home.child("Bridge")}
    func beat(_ client:CodingClient)->URL {inbox.child(client == .codex ? "active":"cursor-active")}
    func arm(_ root:String,clients:Set<CodingClient>=[.codex]) throws {
        try vault.ready()
        try inbox.folder()
        for client in CodingClient.allCases {
            if clients.contains(client) {try Data(root.utf8).write(to:beat(client),options:.atomic)}
            else {try? fm.removeItem(at:beat(client))}
        }
    }
    func extra(_ path:String,_ client:CodingClient)->URL {inbox.child("pin-"+client.rawValue+"-"+digest(Data(path.utf8)))}
    func disarm() {
        for client in CodingClient.allCases {try? fm.removeItem(at:beat(client))}
        for f in (try? fm.contentsOfDirectory(at:inbox,includingPropertiesForKeys:nil)) ?? [] where f.lastPathComponent.hasPrefix("pin-") && f.lastPathComponent.count<80 && (try? f.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile)==true {try? fm.removeItem(at:f)}
    }
    func submit(_ data:Data,client:CodingClient = .codex,timeout:Double=10) throws ->Bool {
        guard let p=try JSONSerialization.jsonObject(with:data) as? [String:Any] else {return false}
        let raw=client == .codex ? p["cwd"] as? String:(p["workspace_roots"] as? [String])?.first
        guard let raw,raw.hasPrefix("/") else {return false}
        let root=URL(fileURLWithPath:raw).resolvingSymlinksInPath().standardizedFileURL.path
        let main=beat(client)
        let marker=(try? String(contentsOf:main,encoding:.utf8))==root ? main:extra(root,client)
        guard
              let last=try? marker.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,
              abs(last.timeIntervalSinceNow)<6,
              let current=try? String(contentsOf:marker,encoding:.utf8),
              var event=client.event(p,root:current) else{return false}
        let privacy=try vault.settings()
        guard !privacy.excludes(current),!(privacy.muted ?? []).contains(current),marker==main || privacy.protectedRoots.contains(current) else{return false}
        if !privacy.allowsPrompt(current) {event.prompt=""}
        let tag=UUID().uuidString
        let file=inbox.child(tag+".request"),ack=inbox.child(tag+".ack")
        defer {try? fm.removeItem(at:file);try? fm.removeItem(at:ack)}
        try JSONEncoder().encode(Request(root:current,event:event)).write(to:file,options:.atomic)
        let until=ProcessInfo.processInfo.systemUptime+timeout
        while ProcessInfo.processInfo.systemUptime<until {
            if ack.exists {return true}
            usleep(40000)
        }
        return false
    }
    struct Request:Codable {var root:String;var event:TurnEvent}
    func pending(_ root:String,clients:Set<CodingClient>=[.codex],background:Bool=false) throws ->[(URL,TurnEvent)] {
        if background {
            try inbox.folder()
            for c in CodingClient.allCases {
                let f=extra(root,c)
                if clients.contains(c) {try Data(root.utf8).write(to:f,options:.atomic)}
                else if f.exists {try? fm.removeItem(at:f)}
            }
        } else {try arm(root,clients:clients)}
        var pairs=[(URL,TurnEvent)]()
        for f in try fm.contentsOfDirectory(at:inbox,includingPropertiesForKeys:nil) where f.pathExtension=="request" {
            guard let req=try? JSONDecoder().decode(Request.self,from:Data(contentsOf:f)),req.root==root,
                  clients.contains(req.event.client ?? .codex),abs(req.event.date.timeIntervalSinceNow)<10 else {continue}
            pairs.append((f,req.event))
        }
        return pairs.sorted{$0.1.date<$1.1.date}
    }
    func approve(_ pending:[(URL,TurnEvent)]) {
        for (file,_) in pending {
            try? fm.moveItem(at:file,to:file.deletingPathExtension().appendingPathExtension("ack"))
        }
    }

    func template(executable:URL,client:CodingClient = .codex) throws ->String {
        func quote(_ value:String)->String {"'"+value.replacingOccurrences(of:"'",with:"'\\''")+"'"}
        let command="REWIND_HOME="+quote(vault.home.path)+" "+quote(executable.path)+" "+client.flag
        var events=[String:Any]()
        var config=[String:Any]()
        switch client {
        case .codex:
            for event in ["UserPromptSubmit","Stop","SessionEnd"] {
                events[event]=[["hooks":[["type":"command","command":command,"timeout":event=="SessionEnd" ? 3:14]]]]
            }
        case .cursor:
            config["version"]=1
            for event in ["beforeSubmitPrompt","stop","sessionEnd"] {
                events[event]=[["command":command,"timeout":8]]
            }
        }
        config["hooks"]=events
        let data=try JSONSerialization.data(withJSONObject:config,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes])
        return String(decoding:data,as:UTF8.self)
    }
}
