import SwiftUI
import AppKit

// Called only for exports requested from the UI, on the history worker.
// Do not include matched text in an alert or list of findings.
func reviewExport(_ vault:History,_ keys:Set<String>)throws {
    var count=0
    for key in keys {
        if possibleSecret(String(decoding:try vault.blob(key),as:UTF8.self)) {count+=1}
    }
    guard count>0 else {return}
    let matches=count
    let accepted=DispatchQueue.main.sync {
        let alert=NSAlert()
        alert.alertStyle = .warning
        alert.messageText=L("导出内容可能含有密钥","Possible secrets in export")
        alert.informativeText=L("发现 \(matches) 份可疑文本。副本不加密，请检查后再分享。","Flagged \(matches) text versions. Copies are unencrypted. Review before sharing.")
        alert.addButton(withTitle:L("取消","Cancel"))
        alert.addButton(withTitle:L("仍然导出","Export anyway"))
        return alert.runModal() == .alertSecondButtonReturn
    }
    if !accepted {throw Problem(L("已取消导出","Export cancelled"))}
}

final class Studio:ObservableObject {
    let vault:History
    let searchQueue=DispatchQueue(label:"studio.rewind.search",qos:.utility)
    let worker=DispatchQueue(label:"studio.rewind.history",qos:.utility)
    @Published var book=Book(root:"")
    @Published var index=0
    @Published var path=""
    @Published var diff=Comparison()
    @Published var plan:Proposal?
    @Published var panel:Panel?
    @Published var anchor:Int?
    @Published var rangeStart=0
    @Published var rangeEnd=1
    @Published var welcome=false
    @Published var clientChoice:CodingClient? = .codex
    @Published var maintenanceBusy=false
    var queued:Proposal?
    var setupAfterOpen=false
    var lastCleanup=Date.distantPast
    @Published var diagnostics=false
    @Published var report:Diagnostics?
    @Published var tracing=false
    @Published var attribution=[TraceLine]()
    @Published var language=Language.current
    @Published var backupAvailable=false
    @Published var busy=false
    @Published var paused=false
    @Published var error:String?
    @Published var status="正在打开快照目录"
    @Published var note=false
    @Published var info=false
    @Published var updateMessage=""
    @Published var projectState=[String:String]()
    @Published var fileNavigator=false
    @Published var area:Area?
    @Published var intake:Intake?
    var extraWatchers=[String:ProjectWatcher]()
    var changedRoots=Set<String>()
    var checked=[String:Date]()
    var lastRearm=Date.distantPast
    var backgroundSetup=Set<String>()
    var activePins:Set<String> {settings.protectedRoots.subtracting([book.root])}
    @Published var recent=[String]()
    @Published var refreshing=false
    @Published var sessionName=false
    @Published var sideBySide=true
    @Published var sidebar=true
    @Published var travel:Int?
    @Published var finder=false
    @Published var details=false
    @Published var showTimeline=true
    @Published var quick=false
    var checkContext:(root:String,frame:String,command:String,repeats:Int,seconds:Int)?
    @Published var assetChecks=false
    @Published var lastCheck:(String,String)?
    @Published var previewFile=false
    var nextLesson:Int?
    @Published var lesson=false
    func extract(){
        guard !busy,index>0 else{return}
        let b=book,i=index
        busy=true
        worker.async {
            do {
                let plan=try self.vault.forwardPlan(b,i)
                DispatchQueue.main.async{self.busy=false;self.plan=plan}
            }catch{self.fail(error)}
        }
    }
    @Published var narrow=false
    @Published var alerts=[ReviewNote]()
    @Published var discovered=[String]()
    @Published var snapDates=[String:Date]()
    var jumpAfterLoad:QuickHit?
    func jump(_ hit:QuickHit){
        if hit.root==book.root,let i=frames.firstIndex(where:{$0.id==hit.frame}) {
            travel=nil;pick(i)
            if !hit.path.isEmpty {read(hit.path)}
        }
    }
    func reviewRisk(_ b:Book,_ i:Int,notify:Bool){
        guard i>0,b.frames.indices.contains(i),b.frames[i].kind != "任务起点" else {alerts=[];return}
        let id=b.frames[i].id,v=vault
        DispatchQueue.global(qos:.utility).async {
            var notes=(try? v.risks(b.frames[b.parent(i)].files,b.frames[i].files)) ?? []
            if b.frames[i].turn?.overlap==true {notes.insert(ReviewNote(title:L("存在重叠任务","Overlapping tasks"),path:""),at:0)}
            let output=notes
            DispatchQueue.main.async{
                if self.frame?.id==id {self.alerts=output}
                if notify && !output.isEmpty && self.book.root==b.root && self.settings.notices==true {
                    self.reportIssue(L("本次修改有待核对项","Changes need review"))
                }
            }
        }
    }
    @Published var scrubbing=false
    @Published var incident=""
    var notifyIssue:((String)->Void)?
    var leaseCheck:(()->Bool)?
    var lastAudit=Date.distantPast
    var incidents=[String:Date]()
    func reportIssue(_ text:String){
        if incident != text {incident=text}
        if Date().timeIntervalSince(incidents[text] ?? .distantPast)>900 {
            incidents[text]=Date();notifyIssue?(text)
        }
    }
    func reconnect(){
        watcher.stop();extraWatchers.values.forEach{$0.stop()};extraWatchers.removeAll()
        checked=[:];lastAudit = .distantPast;lastRearm = .distantPast;reconcile=true
        if !paused {observe()}
    }
    func auditStatus(){
        let b=book,v=vault,exe=Bundle.main.executableURL
        lastAudit=Date()
        worker.async {
            var warnings=[String]()
            do {
                if let free=try v.home.resourceValues(forKeys:[.volumeAvailableCapacityKey]).volumeAvailableCapacity,free<512*1024*1024 {warnings.append(L("快照卷可用空间不足 512 MiB","Vault space below 512 MiB"))}
                if v.database(b.root).exists {
                    try v.integrity(b.root)
                    try v.auditBatch(b)
                    if try !v.audit(b,all:false).bad.isEmpty {warnings.append(L("最新快照有损坏的内容","Damaged snapshot objects"))}
                }
                if let exe,b.root != v.demo.path {
                    for client in b.hooks {
                        if try Bridge(vault:v).edit(b.root,exe,client).changed {warnings.append(client.rawValue+L(" Hook 需要检查"," hook needs attention"))}
                    }
                }
            } catch {warnings.append(error.localizedDescription)}
            let issue=warnings.joined(separator:" · ")
            DispatchQueue.main.async{
                guard self.book.root==b.root else {return}
                if !issue.isEmpty {self.reportIssue(issue)}
                else {self.incident=""}
            }
        }
    }
    let previewQueue=DispatchQueue(label:"rewind.scrub",qos:.userInitiated)
    var previewRequest:DispatchWorkItem?
    @Published var connection=false
    @Published var expanded=false
    @Published var linkStatus="正在检查"
    var activeTurns:Int {frames.filter{$0.turn?.state=="记录中"}.count}
    var excluded:Bool {!isDemo && (settings.excludes(book.root) || (settings.muted ?? []).contains(book.root))}
    var trackMode:TrackMode {isDemo || excluded ? .off:book.mode}
    @Published var desktopStatus="未开启"
    @Published var backgroundRoots=[String]()
    var monitor=DesktopRecorder()
    @Published var settings=RecorderSettings()
    var desktopEnabled:Bool {settings.discover || trackMode != .off || !activePins.isEmpty}
    var hooksActive:Bool {(!isDemo && !excluded && !book.hooks.isEmpty) || !activePins.isEmpty}
    var recordingLabel:String {
        if paused {return "已暂停"}
        if excluded {return "已排除"}
        if activeTurns>0 {return "记录中"}
        if book.cursorEnabled==true {return trackMode == .off ? "Cursor":"Codex + Cursor"}
        return codexLabel
    }
    var codexLabel:String {
        if paused {return "已暂停"}
        if !desktopEnabled {return isDemo ? "设置":"已关闭"}
        if !backgroundRoots.isEmpty {return L("记录 \(backgroundRoots.count) 个项目","\(backgroundRoots.count) projects")}
        return desktopStatus
    }
    var pendingPoll=false
    var bridge:Bridge {Bridge(vault:vault)}
    var lastScan=Date.distantPast
    var lastPoll=Date.distantPast
    var signal:Timer?
    let watcher=ProjectWatcher()
    var dirty=Set<String>()
    var reconcile=false
    func observe() {
        watcher.onChange={[weak self] paths in
            guard let self,!self.paused else {return}
            if let paths {
                let visible=paths.filter{!self.vault.omit.contains(String($0.split(separator:"/").first ?? "").lowercased()) && (self.isDemo || !(self.book.root+"/"+$0).hasPrefix(self.vault.home.path+"/"))}
                self.dirty.formUnion(visible)
            } else {self.reconcile=true}
        }
        watcher.watch(paused || excluded || !URL(fileURLWithPath:book.root).exists ? "":book.root)
        let roots=paused ? Set<String>():activePins
        for key in Array(extraWatchers.keys) where !roots.contains(key) {
            extraWatchers.removeValue(forKey:key)?.stop()
            changedRoots.remove(key);checked[key]=nil;projectState[key]=nil
        }
        for root in roots {
            let path=URL(fileURLWithPath:root)
            if !path.exists || path.resolvingSymlinksInPath().path != root {
                extraWatchers.removeValue(forKey:root)?.stop()
                projectState[root]=L("离线","Offline");reportIssue(L("固定项目离线","Pinned project offline"));continue
            }
            if extraWatchers[root]?.active==true {continue}
            let stream=ProjectWatcher()
            stream.onChange={[weak self] _ in self?.changedRoots.insert(root)}
            extraWatchers[root]=stream;stream.watch(root);changedRoots.insert(root)
        }
        lastRearm=Date()
    }
    var needsScan:Bool {reconcile || !dirty.isEmpty || Date().timeIntervalSince(lastScan)>=(watcher.active ? 60:8)}
    func startClock(){
        signal?.invalidate()
        let timer=Timer(timeInterval:0.20,repeats:true){[weak self] _ in self?.pulse()}
        timer.tolerance=0.03
        RunLoop.main.add(timer,forMode:.common)
        signal=timer;observe()
    }
    var nextService=Date.distantPast
    func processRequests(){
        guard Date()>=nextService else {return}
        nextService=Date().addingTimeInterval(0.65)
        let root=book.root,v=vault
        worker.async {
            do {
                if let saved=try SnapshotTicket.service(v,root) {
                    DispatchQueue.main.async{
                        if self.book.root==root && self.frames.count<=saved.frames.count {self.load(saved)}
                    }
                }
            }catch{DispatchQueue.main.async{self.reportIssue(error.localizedDescription)}}
        }
    }
    func pulse(){
        guard !maintenanceBusy,!busy,!refreshing,!pendingPoll,!book.root.isEmpty,!paused else {return}
        if leaseCheck?()==false {reportIssue(L("快照库已断开，等待原盘","Vault disconnected · Waiting for original volume"));return}
        processRequests()
        if area==nil && panel==nil && Date().timeIntervalSince(lastAudit)>1800 {auditStatus()}
        if Date().timeIntervalSince(lastRearm)>8 {observe()}
        if (desktopEnabled || hooksActive) && Date().timeIntervalSince(lastPoll) >= (!changedRoots.isEmpty ? 0.12:hooksActive ? 0.34:0.95) {
            lastPoll=Date()
            poll()
        } else if needsScan {
            tick()
        }
    }
    // Changing selection only moves the optional synchronous bridge.
    func attach(_ b:Book)->String {
        bridge.disarm()
        if b.root==vault.demo.path {return "示例"}
        guard let privacy=try? vault.settings(),!privacy.excludes(b.root),!(privacy.muted ?? []).contains(b.root) else {return "已排除"}
        if !b.hooks.isEmpty {
            do {
                try bridge.arm(b.root,clients:b.hooks)
                return b.hooks.map{$0.rawValue}.sorted().joined(separator:" + ")+" · 等待 Hook"
            } catch {return error.localizedDescription}
        }
        return b.mode == .off ? "已关闭":"监听中"
    }
    func configure(_ mode:TrackMode?,pause:Bool=false,options:RecorderSettings?=nil,cursor:Bool?=nil){
        guard !busy,!book.root.isEmpty else{return}
        busy=true
        let path=book.root
        let resuming=paused && !pause
        let oldSettings=settings,next=options ?? settings
        let reset=next.discover != settings.discover || next.sessions != settings.sessions || next.folders != settings.folders
        let listen=next.discover || (!isDemo && (mode ?? trackMode) != .off)
        worker.async {
            do {
                if pause || reset {try self.monitor.pause(self.vault)}
                if let options=options {try self.vault.saveSettings(options)}
                if reset {self.monitor=DesktopRecorder(log:CodexLog(folder:next.sessions,discover:next.discover))}
                if resuming && listen && next.sessions.exists {
                    _=try self.monitor.log.projects(selected:nil,join:false)
                }
                var b=try self.vault.book(URL(fileURLWithPath:path))
                if let mode=mode {b.tracking=mode}
                if let cursor {b.cursorEnabled=cursor}
                if pause || mode == .off || next.excludes(path) || (next.muted ?? []).contains(path) {
                    b=try self.vault.closeInterrupted(b,client:pause || next.excludes(path) ? nil:.codex)
                    self.monitor.running.remove(path)
                }
                if cursor==false || (next.muted ?? []).contains(path) {b=try self.vault.closeInterrupted(b,client:.cursor)}
                try self.vault.persist(b)
                if pause || next.muted != oldSettings.muted || next.pinned != oldSettings.pinned {
                    for p in self.backgroundSetup where pause || !next.protectedRoots.contains(p) {
                        if let old=try? self.vault.book(URL(fileURLWithPath:p)) {_=try? self.vault.closeInterrupted(old)}
                    }
                    if pause {self.backgroundSetup=[]}
                }
                self.bridge.disarm()
                let state=pause ? "已暂停":self.attach(b)
                let result=b
                DispatchQueue.main.async {
                    self.settings=next
                    if reset {self.discovered=[]}
                    if reset || pause || mode == .off {self.backgroundRoots=[]}
                    self.desktopStatus=pause ? "已暂停":listen ? "正在连接":"未开启"
                    self.paused=pause;self.linkStatus=state; self.book=self.example(result);self.busy=false
                    self.lastPoll = .distantPast;self.reconcile=true;self.observe()
                }
            } catch {self.fail(error)}
        }
    }
    func poll(){
        pendingPoll=true
        let b=book
        let discover=settings.discover, listen=desktopEnabled, useHooks=hooksActive
        let selected=trackMode == .off ? nil:b.root
        let mainHooks = !excluded && !isDemo && !b.hooks.isEmpty
        let pins=activePins,online=Set(extraWatchers.keys)
        let due=online.filter{changedRoots.contains($0) || Date().timeIntervalSince(checked[$0] ?? .distantPast)>60}
        let checks=Set(due.sorted{(checked[$0] ?? .distantPast)<(checked[$1] ?? .distantPast)}.prefix(4))
        for check in checks {checked[check]=Date();changedRoots.remove(check)}
        worker.async {
            var hookState:String?
            var current:Book?
            if useHooks && mainHooks {
                do {
                    let queue=try self.bridge.pending(b.root,clients:b.hooks)
                    if !queue.isEmpty {
                        let latest=try self.vault.book(URL(fileURLWithPath:b.root))
                        current=try self.vault.process(queue.map{$0.1},in:latest)
                        self.bridge.approve(queue)
                        hookState=(queue.last?.1.client ?? .codex).rawValue+" · Hook 已连接"
                    }
                } catch {hookState=error.localizedDescription}
            }
            var updates=[String:String]()
            self.backgroundSetup.formIntersection(pins.union([b.root]))
            var deferred=Set<String>()
            let deadline=ProcessInfo.processInfo.systemUptime+0.22
            var firstCheck=true
            for root in pins.intersection(online) {
                do {
                    let v=self.vault,dir=URL(fileURLWithPath:root)
                    guard dir.exists,dir.resolvingSymlinksInPath().path==root else {throw Problem("Offline")}
                    let entering = !self.backgroundSetup.contains(root)
                    if entering {
                        _=try v.closeStaleHooks(v.book(dir));self.backgroundSetup.insert(root)
                    }
                    let clients=try v.hookClients(root)
                    if !clients.isEmpty {
                        let queue=try self.bridge.pending(root,clients:clients,background:true)
                        if !queue.isEmpty {
                            _=try v.process(queue.map{$0.1},in:v.book(dir));self.bridge.approve(queue)
                            updates[root]=L("已同步","Synced")
                        }
                    }
                    if checks.contains(root) {
                        if !firstCheck && ProcessInfo.processInfo.systemUptime>deadline {deferred.insert(root);continue}
                        firstCheck=false
                        _=try v.capture(v.book(dir))
                        updates[root]=L("已校验","Checked")+" · "+Date().formatted(date:.omitted,time:.shortened)
                    }
                } catch {updates[root]=error.localizedDescription}
            }
            let reports=updates,retry=deferred
            var status=listen ? (discover ? "多项目监听中":"当前项目"):"未开启"
            var newRoots=[String]()
            if listen {
                do {
                    let changes=try self.monitor.poll(self.vault,selected:selected)
                    if let updated=changes[b.root] {current=updated}
                    newRoots=Array(changes.keys)
                    if let issue=self.monitor.errors.values.sorted().first {status="部分项目未记录 · "+issue}
                } catch {status=b.mode == .hook ? (hookState ?? "等待 Hook"):error.localizedDescription}
            }
            let result=current, message=status, roots=newRoots, hook=hookState
            let active=self.monitor.running.sorted(),pending=self.monitor.awaiting.sorted()
            DispatchQueue.main.async {
                self.pendingPoll=false
                self.changedRoots.formUnion(retry.intersection(self.activePins))
                for (path,note) in reports where self.activePins.contains(path) {self.projectState[path]=note}
                if let hook=hook {self.linkStatus=hook}
                if message.hasPrefix("部分项目") {self.reportIssue(message)}
                for value in reports.values where !value.hasPrefix(L("已校验","Checked")) && value != L("已同步","Synced") {self.reportIssue(value)}
                if self.desktopStatus != message {self.desktopStatus=message}
                if self.discovered != pending {self.discovered=pending}
                if self.backgroundRoots != active {self.backgroundRoots=active}
                if !roots.isEmpty {self.recent=Set(self.recent+roots).sorted()}
                if self.book.root==b.root,let updated=result {self.load(updated)}
                if !self.busy && !self.refreshing && self.needsScan {
                    self.tick()
                }
            }
        }
    }
    private let traceQueue=DispatchQueue(label:"studio.rewind.trace",qos:.utility)
    private var revision=0
    var frames:[Frame] { book.frames }
    var frame:Frame? { frames.indices.contains(index) ? frames[index]:nil }
    var project:String {(book.root as NSString).lastPathComponent}
    var isDemo:Bool { book.root==vault.demo.path }
    init(_ v:History=History()) {
        vault=v
        if let saved=try? v.settings() {
            settings=saved
            monitor=DesktopRecorder(log:CodexLog(folder:saved.sessions,discover:saved.discover))
        }
    }
    func example(_ source:Book)->Book {
        guard source.root==vault.demo.path,source.frames.count>=6,source.frames[3].title=="调整夜间配色" else {return source}
        var b=source
        b.frames[3].turn=TurnInfo(id:"example",prompt:"把夜间主题从靛蓝换成薄荷绿，文字改用黑色，光晕强度调到 0.88。\n只修改 Palette.swift，其他设置保持原样。",since:b.frames[3].date,origin:"演示指令",baseline:b.frames[2].id,state:"示例")
        b.frames[5].turn=TurnInfo(id:"exampleRefresh",prompt:L("把预报刷新时间从 180 秒调成 90 秒。","Refresh the forecast every 90 seconds instead of 180."),since:b.frames[5].date,origin:"演示指令",baseline:b.frames[4].id,state:"示例")
        b.frames[3].turn?.evidence=["Palette.swift":EditEvidence.blocks("@@ -4,4 +4,4 @@\n-    static let sky = Color.indigo\n-    static let text = Color.white\n+    static let sky = Color.mint\n+    static let text = Color.black\n \n-    static let glow = 0.42\n+    static let glow = 0.88\n")]
        b.frames[5].turn?.evidence=["Forecast.swift":EditEvidence.blocks("@@ -1 +1 @@\n-let refreshInterval = 180\n+let refreshInterval = 90\n")]
        return b
    }
    func load(_ b:Book, initial:Bool=false) {
        let switching=b.root != book.root
        if !initial,!switching,let last=b.frames.last,last.id != frames.last?.id,last.turn != nil,last.kind != "任务起点" {reviewRisk(b,b.frames.count-1,notify:true)}
        let follow=initial || (travel==nil && index==frames.count-1)
        book=example(b)
        if switching {checkContext=nil;assetChecks=false;lastCheck=nil;alerts=[];incident="";lastAudit = .distantPast;travel=nil;lastCleanup = .distantPast;anchor=nil;dirty=[];reconcile=true;if signal != nil {observe()}}
        backupAvailable=vault.recoveryFolder(b.root).child("latest.json").exists
        if initial,backupAvailable,(try? vault.lastRecovery(b.root))?.pending==true {
            error=L("上次写入中断。请打开记录诊断，核对后恢复备份。","An interrupted write was found. Open Health to inspect and restore the backup.")
        }
        if initial || follow {
            pick(initial && isDemo && frames.count==6 ? 3 : frames.count-1)
        }
        status="上次检查  "+Date().formatted(date:.omitted,time:.standard)
    }
    func recentList() -> [String] {
        ((try? vault.roots()) ?? []).filter{$0 != vault.demo.path}
    }
    func switchTo(_ root:URL?=nil, sample:Bool=false) {
        guard !busy,plan==nil,panel==nil,area==nil,!finder,!diagnostics else{return}
        busy=true
        if let root,!root.exists,vault.recorded(root.path) {
            worker.async {
                do {
                    let result=try self.vault.book(root)
                    self.bridge.disarm()
                    DispatchQueue.main.async {self.busy=false;self.load(result,initial:true);self.area = .rescue}
                } catch {self.fail(error)}
            }
            return
        }
        let hold=paused
        let previous=book.root,options=settings
        worker.async {
            do {
                let target:Book
                if sample {target=try self.vault.sample()}
                else if let url=root {target=try self.vault.select(url)}
                else {target=try self.vault.start()}
                if options.protectedRoots.isEmpty && !options.discover && previous != target.root && !previous.isEmpty {
                    try self.monitor.pause(self.vault)
                    self.monitor=DesktopRecorder(log:CodexLog(folder:options.sessions))
                }
                if options.protectedRoots.contains(previous) {self.backgroundSetup.insert(previous)}
                if !previous.isEmpty && previous != target.root && !options.protectedRoots.contains(previous) {
                    let old=try self.vault.book(URL(fileURLWithPath:previous))
                    _=try self.vault.closeStaleHooks(old)
                }
                var b=target
                if previous != target.root && !self.backgroundSetup.contains(target.root) {
                    b=try self.vault.closeStaleHooks(b)
                }
                let selectedBook=b
                let state=hold ? "已暂停":self.attach(b)
                let list=self.recentList()
                DispatchQueue.main.async {
                    if options.protectedRoots.isEmpty && !options.discover {self.backgroundRoots=[];self.desktopStatus=state}
                    self.recent=list;self.linkStatus=state; self.load(selectedBook,initial:true);self.busy=false
                    if sample,let scenario=self.nextLesson {
                        self.nextLesson=nil
                        guard self.isDemo,self.frames.count>=6 else{return}
                        self.pick(3);self.lesson=scenario==0
                        if scenario==1 {self.extract()}
                        if scenario==2 {self.area = .rescue}
                    }
                    if let hit=self.jumpAfterLoad {self.jumpAfterLoad=nil;self.jump(hit)}
                    if self.setupAfterOpen {self.setupAfterOpen=false;self.connection=true}
                }
            } catch {self.fail(error)}
        }
    }
    func fail(_ e:Error) {
        DispatchQueue.main.async {self.error=e.localizedDescription;self.busy=false}
    }
    func choose() {
        let p=NSOpenPanel()
        p.canChooseDirectories=true;p.canChooseFiles=false;p.allowsMultipleSelection=false
        p.prompt=L("检查范围","Review scope");p.message=L("先预览可记录的 UTF-8 文本和跳过的文件。新项目确认后开始记录，指令默认不保存。","Review eligible UTF-8 text and skipped files before recording a new project. Saving prompts starts off.")
        if p.runModal() == .OK,let u=p.url {inspectFolder(u)} else {setupAfterOpen=false}
    }
    func tick(_ title:String?=nil, manual:Bool=false) {
        guard !busy,!refreshing,!book.root.isEmpty,plan==nil,!note,!sessionName,(!paused || manual) else{return}
        if excluded {
            status="此项目已排除"
            if manual {error="请先在任务 → 隐私中移除该目录的排除规则。"}
            return
        }
        let source=book
        let fullCheck=manual || reconcile || Date().timeIntervalSince(lastScan)>=60
        let cleanup=panel==nil && !finder && travel==nil && area==nil && plan==nil && Date().timeIntervalSince(lastCleanup)>3600 && ((settings.retentionDays ?? 0)>0 || (settings.budgetMiB ?? 0)>0)
        let options=settings
        if cleanup {lastCleanup=Date()}
        let paths=fullCheck ? Set<String>():dirty
        dirty=[];reconcile=false
        if fullCheck || !watcher.active {lastScan=Date()}
        refreshing=true
        if manual { busy=true }
        worker.async {
            do {
                let latest=try self.vault.book(URL(fileURLWithPath:source.root))
                var saved=try self.vault.capture(latest,title,kind:manual ? "手动":"自动",full:fullCheck,events:paths)
                if cleanup {saved=try self.vault.compact(saved,days:options.retentionDays ?? 0,budget:options.budgetMiB ?? 0)}
                let result=saved
                DispatchQueue.main.async {
                    self.refreshing=false
                    if manual {self.busy=false}
                    guard self.book.root==source.root else{return}
                    if self.frames.count != result.frames.count || self.frames.last?.id != result.frames.last?.id {
                        self.load(result,initial:cleanup)
                        if cleanup {self.anchor=nil}
                        if manual {self.pick(result.frames.count-1)}
                    } else { self.status="上次检查  "+Date().formatted(date:.omitted,time:.standard) }
                }
            } catch {
                DispatchQueue.main.async {
                    self.refreshing=false
                    if manual {self.busy=false}
                    self.status=error.localizedDescription
                    self.reportIssue(self.status)
                    self.lastScan=Date().addingTimeInterval(-53)
                    if manual {self.error=error.localizedDescription}
                }
            }
        }
    }
    func session(_ title:String) {
        guard !busy,!refreshing else{return}
        let source=book
        busy=true
        worker.async {
            do {
                let latest=try self.vault.book(URL(fileURLWithPath:source.root))
                let result=try self.vault.toggleSession(latest,String(title.prefix(80)))
                DispatchQueue.main.async {
                    self.load(result); self.pick(result.frames.count-1); self.busy=false
                }
            } catch {self.fail(error)}
        }
    }
    func pick(_ i:Int) {
        guard frames.indices.contains(i) else{return}
        index=i;expanded=false;alerts=[]
        if !scrubbing && travel==nil && (frame?.turn != nil || (frame?.touched.count ?? 0)>=5) {reviewRisk(book,i,notify:false)}
        read(frames[i].touched.first ?? "")
    }
    func read(_ f:String) {
        tracing=false; attribution=[]
        revision+=1
        let rev=revision
        path=f
        diff=Comparison(status:"读取中")
        guard !f.isEmpty else { diff=Comparison(status:"没有文件变化");return }
        let a=index>0 ? frames[book.parent(index)].files[f] : nil, b=frame?.files[f]
        previewRequest?.cancel()
        let job=DispatchWorkItem { [weak self] in
            guard let self else {return}
            let c:Comparison
            do { c=try self.vault.compare(a,b) } catch {c=Comparison(status:error.localizedDescription)}
            DispatchQueue.main.async { if self.revision==rev { self.diff=c } }
        }
        previewRequest=job
        previewQueue.asyncAfter(deadline:.now()+(scrubbing ? 0.045:0),execute:job)
    }
    func tryRestore(_ mode:Mode) {
        guard !busy else{return}
        busy=true
        let b=book,i=index,p=path
        worker.async {
            do {
                let plan=try self.vault.proposal(b,i,mode,p)
                DispatchQueue.main.async { self.busy=false; self.plan=plan }
            } catch { self.fail(error) }
        }
    }
    func changeLanguage(_ option:Language) {
        do {
            try vault.ready()
            try Data(option.rawValue.utf8).write(to:vault.home.child("language.txt"),options:.atomic)
            Language.current=option;language=option
            NotificationCenter.default.post(name:Notification.Name("RewindLanguage"),object:nil)
        } catch {self.error=error.localizedDescription}
    }
    func inspect() {
        let b=book,folder=settings.sessions
        report=nil;diagnostics=true
        worker.async {
            let result=self.vault.diagnose(b,logs:folder)
            DispatchQueue.main.async {
                if self.book.root==b.root {self.report=result;self.backupAvailable=result.backup != nil}
            }
        }
    }
    func trace() {
        if tracing {revision+=1;tracing=false;return}
        let rev=revision,b=book,i=index,p=path
        tracing=true;attribution=[]
        traceQueue.async {
            do {
                let rows=try self.vault.trace(b,i,p)
                DispatchQueue.main.async {
                    if self.revision==rev {self.attribution=rows;self.tracing = !rows.isEmpty}
                }
            } catch {
                DispatchQueue.main.async {
                    if self.revision==rev {self.tracing=false;self.error=error.localizedDescription}
                }
            }
        }
    }
    func finish(_ proposal:Proposal,_ files:Set<String>,_ chunks:[String:Set<Int>],write:Bool) {
        guard !busy,book.root==proposal.root else {return}
        let b=book
        busy=true
        worker.async {
            do {
                let selected=try self.vault.selection(proposal,files:files,chunks:chunks)
                if write {
                    let result=try self.vault.apply(selected,b)
                    DispatchQueue.main.async {
                        self.plan=nil;self.busy=false
                        self.load(result);self.pick(result.frames.count-1)
                        if result.frames.count==b.frames.count && !proposal.paths.isEmpty {
                            self.status=L("已写入并备份，未追加历史","Applied with backup · History not updated")
                        } else {self.status=L("操作完成","Done")}
                    }
                } else {
                    try reviewExport(self.vault,Set(selected.result.values))
                    let folder=try self.vault.export(selected,b)
                    DispatchQueue.main.async {
                        self.plan=nil;self.busy=false
                        self.status=L("已导出  ","Exported  ")+folder.lastPathComponent
                        NSWorkspace.shared.open(folder)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.plan=nil
                    self.backupAvailable=self.vault.recoveryFolder(b.root).child("latest.json").exists
                }
                self.fail(error)
            }
        }
    }
    func fixture(_ b:Book,_ i:Int) throws {
        linkStatus="示例";book=example(b);index=i;path=frame!.touched.first!
        diff=try vault.compare(i>0 ? b.frames[b.parent(i)].files[path]:nil,b.frames[i].files[path])
        status="示例项目 · 查看真实快照"
    }
}
