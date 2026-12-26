import Foundation
import Darwin

enum TrackMode:String,Codable,CaseIterable {
    case log="只读监听", hook="同步 Hook", off="关闭"
}
struct TurnInfo:Codable,Equatable {
    var id:String
    var prompt:String
    var since:Date
    var origin:String
    var baseline:String
    var state:String
    var overlap=false
    var sessionKey:String?
    var client:CodingClient?
    var promptHidden:Bool?
    var reported:[String]?
    var evidence:[String:[String]]?
    var clientName:String {(client ?? .codex).rawValue}
    var short:String {
        let text=prompt.split(whereSeparator:{$0.isNewline}).first?.trimmingCharacters(in:.whitespaces) ?? ""
        return text.isEmpty ? clientName+" 任务" : String(text.prefix(76))
    }
}
extension Frame {
    var headline:String {
        guard let t=turn,t.id != "example" else {return title}
        return kind=="任务起点" ? "开始 · "+t.short : t.short
    }
}
struct TurnEvent:Codable {
    var id:String
    var phase:String
    var prompt:String=""
    var date:Date=Date()
    var direct=false
    var sessionKey:String?
    var desktop:Bool?
    var joined:Bool?
    var evidence:[String:[String]]?
    var client:CodingClient?
    static func key(_ session:String,_ turn:String)->String { digest(Data((session+"/"+turn).utf8)) }
}
extension History {
    // An observed turn may span ordinary checkpoints. Keep the comparison parent explicit.
    func process(_ events:[TurnEvent],in b:Book) throws ->Book {
        if events.isEmpty {return b}
        let privacy=try settings()
        guard !privacy.excludes(b.root) else {return b}
        var book=b
        for var e in events {
            if e.phase != "files" && !privacy.allowsPrompt(b.root) {e.prompt=""}
            if e.phase=="start",book.frames.contains(where:{$0.turn?.id==e.id}) {continue}
            // A model rejection can leave a UserPromptSubmit without a Stop.
            // Finish only the affected session, never another concurrent one.
            if let key=e.sessionKey,e.phase=="close" || e.phase=="start" {
                for i in book.frames.indices {
                    guard let old=book.frames[i].turn,old.state=="记录中",old.sessionKey==key,
                          e.phase=="close" || old.id != e.id else {continue}
                    book.frames[i].turn?.state="监听中断"
                }
            }
            if e.phase=="close" {continue}
            let found=book.frames.lastIndex(where:{$0.turn?.id==e.id})
            if e.phase=="files" {
                if let i=found,book.frames[i].turn?.state=="记录中" {
                    let rules=try CaptureRules(b.root,privacy)
                    let prior=book.frames[i].turn?.reported ?? []
                    let paths=e.prompt.components(separatedBy:"\u{0}").filter{rules.permitsExport($0)}
                    book.frames[i].turn?.reported=Array(Set(prior+paths).prefix(1024))
                    var proofs=book.frames[i].turn?.evidence ?? [:]
                    for f in paths.prefix(1024) {
                        if let tokens=e.evidence?[f],!tokens.isEmpty {
                            let next=(proofs[f] ?? [])+tokens
                            proofs[f]=next.count<=256 ? next:[]
                        }
                    }
                    book.frames[i].turn?.evidence=proofs
                }
                continue
            }
            if e.phase=="prompt" {
                if let i=found,book.frames[i].turn?.state=="记录中",book.frames[i].turn?.promptHidden != true,!e.prompt.isEmpty {
                    var text=book.frames[i].turn?.prompt ?? ""
                    if text != e.prompt && !text.hasSuffix("\n\n"+e.prompt) {text += (text.isEmpty ? "":"\n\n")+e.prompt}
                    book.frames[i].turn?.prompt=String(text.prefix(65536))
                }
                continue
            }
            let starting=e.phase=="start"
            if !starting && (found==nil || book.frames[found!].turn?.state != "记录中"){continue}
            let (tree,skips)=try scan(book.root,full:true)
            let frameID=UUID().uuidString
            var turn:TurnInfo
            let previous=book.frames.last?.files ?? [:]
            var reference=previous
            var parent:String?
            var title="任务开始"
            if starting {
                // Hook is synchronous. In log mode fall back to the last known pre-turn image
                // when edits are already visible, and identify that uncertainty in the UI.
                let prior=book.frames.last(where:{$0.date<=e.date}) ?? book.frames.first
                let fallback = !e.direct && prior != nil && prior?.files != tree
                let baseline = fallback ? prior!.id : frameID
                var origin=e.direct ? (e.client == .cursor ? "Cursor Hook":"同步 Hook"):(e.desktop==true ? "Codex 桌面端":"日志监听")
                if fallback {origin += " · 日志延迟，使用上一快照"}
                else if e.joined==true {origin += " · 中途接入"}
                var overlap=false
                for j in book.frames.indices where book.frames[j].turn?.state=="记录中" {
                    book.frames[j].turn?.overlap=true;overlap=true
                }
                turn=TurnInfo(id:e.id,prompt:String(e.prompt.prefix(65536)),since:e.date,origin:origin,baseline:baseline,state:"记录中",overlap:overlap,sessionKey:e.sessionKey,client:e.client,promptHidden:!privacy.allowsPrompt(b.root))
            } else {
                let i=found!
                turn=book.frames[i].turn!
                book.frames[i].turn?.state="起点"
                turn.state=e.phase=="end" ? "已结束":"已中断"
                guard let src=book.frames.first(where:{$0.id==turn.baseline}) else {throw Problem("找不到任务起点")}
                parent=src.id;reference=src.files
                title=turn.short
            }
            var frame=Frame(id:frameID,date:Date(),title:title,files:tree,touched:changed(reference,tree),skipped:skips,kind:starting ? "任务起点":turn.clientName)
            frame.startID=parent;frame.turn=turn;frame.branch=branch(book.root);frame.git=gitPoint(book.root)
            book.frames.append(frame)
        }
        return try persist(book)
    }
    func closeInterrupted(_ original:Book,client:CodingClient?=nil) throws ->Book {
        var b=original
        for i in b.frames.indices where b.frames[i].turn?.state=="记录中" {
            if let client, (b.frames[i].turn?.client ?? .codex) != client {continue}
            b.frames[i].turn?.state="监听中断"
        }
        try persist(b)
        return b
    }
}

private typealias Obj=[String:Any]
private func pathKey(_ path:String)->String {
    URL(fileURLWithPath:path).standardizedFileURL.resolvingSymlinksInPath().path
}
// A session is routed only after its real user input, so turn_context can
// override an outdated session cwd before we touch any project.
private struct Cursor {
    var inode:UInt64
    var offset:UInt64
    let session:String
    let directory:String
    let desktop:Bool
    var pending:TurnEvent?
    var root=""
    var active:String?
    var skipping=false

    mutating func parse(_ row:Obj, selected:String?, discover:Bool, additional:Set<String>=[], into batches:inout [String:[TurnEvent]]) {
        guard let p=row["payload"] as? Obj else{return}
        let group=row["type"] as? String, t=p["type"] as? String
        if group=="event_msg" && (t=="task_started" || t=="turn_started") {
            guard let id=p["turn_id"] as? String else{return}
            if let key=active {batches[root,default:[]].append(TurnEvent(id:key,phase:"abort"))}
            active=nil
            root=directory
            let timestamp=(p["started_at"] as? NSNumber)?.doubleValue
            let when=timestamp.map{Date(timeIntervalSince1970:$0>1e12 ? $0/1000:$0)} ?? Date()
            if CodingClient.excluded(p) {pending=nil;return}
            pending=TurnEvent(id:TurnEvent.key(session,id),phase:"start",date:when,sessionKey:digest(Data(session.utf8)),desktop:desktop)
            return
        }
        guard let key=active ?? pending?.id else{return}
        if let id=p["turn_id"] as? String, TurnEvent.key(session,id) != key {return}
        if group=="turn_context" && CodingClient.excluded(p) {
            if active != nil {batches[root,default:[]].append(TurnEvent(id:key,phase:"abort"))}
            pending=nil;active=nil;return
        }
        if group=="turn_context",let cwd=p["cwd"] as? String {
            let path=cwd.hasPrefix("/") ? pathKey(cwd):""
            if active != nil && root != path {
                batches[root,default:[]].append(TurnEvent(id:key,phase:"abort"))
                active=nil
            }
            root=path
            return
        }
        if group=="event_msg",let t=t,["task_complete","turn_complete","turn_aborted","task_aborted"].contains(t) {
            if active != nil {
                batches[root,default:[]].append(TurnEvent(id:key,phase:t.hasSuffix("complete") ? "end":"abort"))
            }
            active=nil;pending=nil
            return
        }
        if active != nil,group=="event_msg",t=="patch_apply_end",p["success"] as? Bool==true,let changes=p["changes"] as? Obj {
            var evidence=[String:[String]]()
            let names=changes.keys.compactMap {raw -> String? in
                let path=raw.hasPrefix(root+"/") ? String(raw.dropFirst(root.count+1)):raw
                if let value=changes[raw] as? Obj,let diff=value["unified_diff"] as? String {
                    evidence[path]=EditEvidence.blocks(diff)
                }
                return validPath(path) && !path.contains("\u{0}") ? path:nil
            }
            batches[root,default:[]].append(TurnEvent(id:key,phase:"files",prompt:names.joined(separator:"\u{0}"),evidence:evidence))
            return
        }
        var text=""
        if group=="response_item",t=="message",p["role"] as? String=="user",let parts=p["content"] as? [Obj] {
            text=parts.compactMap{ $0["type"] as? String=="input_text" ? $0["text"] as? String:nil }.filter { s in
                !["<environment_context>","<permissions instructions>","<turn_aborted>","<subagent_notification>","# AGENTS.md instructions","<INSTRUCTIONS>"].contains(where:s.hasPrefix)
            }.joined(separator:"\n")
        } else if group=="event_msg", t=="user_message" {text=p["message"] as? String ?? ""}
        guard !text.isEmpty else{return}
        if var start=pending {
            pending=nil
            guard root==selected || additional.contains(root) || (desktop && discover && Paths.current.permitsDiscovery(root)) else{return}
            active=key
            start.prompt=String(text.prefix(65536))
            batches[root,default:[]].append(start)
        } else if active != nil {
            batches[root,default:[]].append(TurnEvent(id:key,phase:"prompt",prompt:String(text.prefix(65536))))
        }
    }
}

struct CodexLog {
    let folder:URL
    private var cursors=[URL:Cursor]()
    private var discovery=Date.distantPast
    private var candidates=Set<URL>()
    private var sizes=[URL:UInt64]()
    private var initialized=false
    var additional=Set<String>()
    private var selected:String?
    private let limit=16*1024*1024
    let discover:Bool
    init(folder:URL=Paths.current.sessions, discover:Bool=false) {
        self.folder=folder;self.discover=discover
    }
    mutating func reset(_ path:String) throws {
        self=CodexLog(folder:folder,discover:discover)
        selected=path
        _=try projects(selected:path,join:false)
    }
    mutating func poll() throws ->[TurnEvent] {
        guard let root=selected else{return []}
        return try projects(selected:root)[root] ?? []
    }
    // Older threads can resume in any dated folder. Stat known paths without
    // opening idle logs. Periodically discover new folders across midnight.
    mutating func projects(selected:String?,join:Bool=true) throws ->[String:[TurnEvent]] {
        let now=Date()
        guard !folder.resolvingSymlinksInPath().pathComponents.contains(where:{$0.lowercased()==".claude"}),fm.isReadableFile(atPath:folder.path) else {throw Problem("无法读取 Codex 会话目录")}
        func isLog(_ url:URL)->Bool {url.lastPathComponent.hasPrefix("rollout-") && url.pathExtension=="jsonl"}
        if now.timeIntervalSince(discovery)>20 {
            guard let it=fm.enumerator(at:folder,includingPropertiesForKeys:nil,options:[.skipsHiddenFiles]) else {throw Problem("无法读取 Codex 会话目录")}
            for case let file as URL in it where isLog(file) {candidates.insert(file)}
            discovery=now
        } else {
            let cal=Calendar.current
            let today=folder.child(String(format:"%04d/%02d/%02d",cal.component(.year,from:now),cal.component(.month,from:now),cal.component(.day,from:now)))
            for f in (try? fm.contentsOfDirectory(at:today,includingPropertiesForKeys:nil)) ?? [] where isLog(f) {candidates.insert(f)}
        }
        var output=[String:[TurnEvent]]()
        for url in candidates.sorted(by:{$0.path<$1.path}) {
            var st=stat()
            guard lstat(url.path,&st)==0,(st.st_mode&S_IFMT)==S_IFREG else {
                candidates.remove(url);sizes[url]=nil;cursors[url]=nil;continue
            }
            let size=UInt64(st.st_size)
            let previous=sizes[url]
            if !initialized {
                sizes[url]=size
                if !join || now.timeIntervalSince1970-Double(st.st_mtimespec.tv_sec)>180 {continue}
            } else if previous==size, cursors[url]?.inode==nil || cursors[url]?.inode==st.st_ino {continue}
            guard let h=try? FileHandle(forReadingFrom:url) else {continue}
            defer {try? h.close()}
            do {
                var existing=cursors[url]
                if existing?.inode != st.st_ino || (existing?.offset ?? 0)>size {existing=nil}
                if existing==nil {
                    guard let first=try h.read(upToCount:1048576),let nl=first.firstIndex(of:10),
                          let row=try? JSONSerialization.jsonObject(with:first[..<nl]) as? Obj,
                          row["type"] as? String=="session_meta",let p=row["payload"] as? Obj,
                          let cwd=p["cwd"] as? String,cwd.hasPrefix("/"),let session=(p["id"] ?? p["session_id"]) as? String,
                          !CodingClient.excluded(p),!(p["source"] is Obj),p["agent_role"]==nil,p["agent_id"]==nil else {sizes[url]=size;continue}
                    let desktop=p["originator"] as? String=="Codex Desktop" && p["source"] as? String=="vscode" && (p["thread_source"] as? String ?? "user")=="user"
                    let cli=["codex_cli_rs","codex_exec","codex_cli"].contains(p["originator"] as? String ?? "") &&
                        ["cli","exec"].contains(p["source"] as? String ?? "") && (p["thread_source"] as? String ?? "user")=="user"
                    let path=pathKey(cwd)
                    guard (desktop && (discover || additional.contains(path) || path==selected)) || (initialized && (path==selected || additional.contains(path)) && cli) else {sizes[url]=size;continue}
                    let start=UInt64(nl+1)
                    let offset = initialized ? max(start,min(previous ?? start,size)):max(start,size>UInt64(limit) ? size-UInt64(limit):0)
                    existing=Cursor(inode:st.st_ino,offset:offset,session:session,directory:path,desktop:desktop)
                }
                guard var c=existing else {continue}
                try h.seek(toOffset:c.offset)
                let data=try h.read(upToCount:limit) ?? Data()
                var batch=[String:[TurnEvent]]()
                if let last=data.lastIndex(of:10) {
                    let begin=c.skipping ? data.firstIndex(of:10)!+1:0
                    c.skipping=false
                    if begin<=last {
                        let lines=data[begin...last].split(separator:10)
                        // Starting up only needs the last task boundary, never
                        // materialize old user instructions or tool output.
                        var offset=lines.startIndex
                        if !initialized {
                            offset=lines.endIndex
                            for i in lines.indices.reversed() {
                                let prefix=String(decoding:lines[i].prefix(512),as:UTF8.self)
                                guard prefix.contains("event_msg"),
                                      let row=try? JSONSerialization.jsonObject(with:lines[i]) as? Obj,
                                      row["type"] as? String=="event_msg",let p=row["payload"] as? Obj,
                                      let type=p["type"] as? String else {continue}
                                if ["task_started","turn_started"].contains(type) {offset=i;break}
                                if ["task_complete","turn_complete","task_aborted","turn_aborted"].contains(type) {break}
                            }
                        }
                        for line in lines[offset...] {
                            let prefix=String(decoding:line.prefix(400),as:UTF8.self)
                            guard prefix.contains("event_msg") || prefix.contains("turn_context") || prefix.contains("response_item"),
                                  let row=try? JSONSerialization.jsonObject(with:line) as? Obj else {continue}
                            c.parse(row,selected:selected,discover:discover,additional:additional,into:&batch)
                        }
                    }
                    c.offset += UInt64(last+1)
                } else if data.count==limit {c.offset += UInt64(limit);c.skipping=true}
                cursors[url]=c
                sizes[url]=data.count==limit ? c.offset:size
                for (root,var events) in batch {
                    if !initialized {
                        // Never replay a completed turn on launch.
                        events=events.filter{$0.id==c.active}
                    }
                    guard !events.isEmpty else{continue}
                    for i in events.indices where events[i].phase=="start" {
                        if !initialized || events.contains(where:{$0.id==events[i].id && ["abort","end"].contains($0.phase)}) {
                            events[i].joined=true
                        }
                    }
                    output[root,default:[]]+=events
                }
            } catch {continue} // A rotated or locked session cannot block others.
        }
        initialized=true
        return output
    }
}

// One writer for all roots, including the selected book and synchronous hooks.
struct DesktopRecorder {
    var log=CodexLog()
    var awaiting=Set<String>()
    var running=Set<String>()
    var errors=[String:String]()
    var retry=[String:[TurnEvent]]()
    var attempts=[String:Int]()
    var initialized=false
    var join=true

    mutating func pause(_ vault:History) throws {
        for path in running {
            let b=try vault.book(URL(fileURLWithPath:path))
            _=try vault.closeInterrupted(b,client:.codex)
        }
        self=DesktopRecorder(log:CodexLog(folder:log.folder,discover:log.discover),join:false)
    }
    mutating func poll(_ vault:History,selected:String?) throws ->[String:Book] {
        try vault.ready()
        let privacy=try vault.settings()
        log.additional=privacy.protectedRoots
        let fresh=try log.projects(selected:selected,join:join).filter{!privacy.excludes($0.key) && !(privacy.muted ?? []).contains($0.key)}
        awaiting=awaiting.filter{privacy.needsIntake($0,recorded:vault.recorded($0)) && !privacy.excludes($0)}
        for (root,events) in fresh {
            if root != selected && privacy.needsIntake(root,recorded:vault.recorded(root)) {
                if awaiting.count<100 {awaiting.insert(root)}
                continue
            }
            retry[root,default:[]]+=events
        }
        var updated=[String:Book]()
        if !initialized {
            // Recover after a quit or crash without truncating a live turn.
            for root in try vault.roots() {
                var b=try vault.book(URL(fileURLWithPath:root))
                let live=Set((fresh[b.root] ?? []).map{$0.id})
                var changed=false
                for i in b.frames.indices where b.frames[i].turn?.state=="记录中" {
                    if let id=b.frames[i].turn?.id,!live.contains(id),b.frames[i].turn?.origin != "同步 Hook",b.frames[i].turn?.client != .cursor {
                        b.frames[i].turn?.state="监听中断";changed=true
                    }
                }
                if changed {try vault.persist(b);updated[b.root]=b}
            }
            initialized=true
        }
        for root in retry.keys.sorted() {
            if privacy.excludes(root) || (privacy.muted ?? []).contains(root) {
                retry[root]=nil;attempts[root]=nil;errors[root]=nil;running.remove(root);continue
            }
            guard let events=retry[root] else{continue}
            do {
                let b=try vault.book(URL(fileURLWithPath:root))
                guard b.mode != .off else {
                    retry[root]=nil;errors[root]=nil;attempts[root]=nil;running.remove(root);continue
                }
                let result=try vault.process(events,in:b)
                if result.frames.contains(where:{$0.turn?.state=="记录中" && $0.turn?.client != .cursor}) {running.insert(root)}
                else {running.remove(root)}
                updated[root]=result
                retry[root]=nil;attempts[root]=nil;errors[root]=nil
            } catch {
                errors[root]=(root as NSString).lastPathComponent+" · "+error.localizedDescription
                attempts[root,default:0]+=1
                if attempts[root,default:0]>=3 {retry[root]=nil;attempts[root]=nil}
            }
        }
        return updated
    }
}

extension History {
    // Only close hooks that did not have continuous coverage.
    func closeStaleHooks(_ original:Book) throws ->Book {
        var result=original, changed=false
        for i in result.frames.indices {
            guard let task=result.frames[i].turn,task.state=="记录中",
                  task.origin=="同步 Hook" || task.client == .cursor else {continue}
            result.frames[i].turn?.state="监听中断"
            changed=true
        }
        if changed {try persist(result)}
        return result
    }
}
