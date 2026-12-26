import AppKit
import SwiftUI
import UserNotifications

let args=CommandLine.arguments
let rendering=args.contains("--render")
if args.dropFirst().first=="--print-vault" {print(Paths.current.vault.path);exit(0)}
// Only explicit development modes need a checkout or create previews.
let work=URL(fileURLWithPath:ProcessInfo.processInfo.environment["REWIND_WORK_DIR"] ?? fm.temporaryDirectory.path)
if args.dropFirst().first != "--cli",let client=CodingClient.allCases.first(where:{args.contains($0.flag)}) {
    let input=FileHandle.standardInput.readDataToEndOfFile()
    let saved=(try? Bridge(vault:History()).submit(input,client:client,timeout:client == .cursor ? 4:10)) ?? false
    if client == .cursor {
        let request=try? JSONSerialization.jsonObject(with:input) as? [String:Any]
        let reply=request?["hook_event_name"] as? String=="beforeSubmitPrompt" ? #"{"continue":true}"#:"{}"
        print(reply)
    } else if !saved {FileHandle.standardError.write(Data("Rewind: no synchronous checkpoint confirmed.\n".utf8))}
    exit(0)
}
if args.dropFirst().first=="--cli" {
    do {try RewindCommand.run(Array(args.dropFirst(2)),History());exit(0)}
    catch {FileHandle.standardError.write(Data((error.localizedDescription+"\n").utf8));exit(2)}
}
let app=NSApplication.shared
func imageData(_ rep:NSBitmapImageRep,_ destination:URL) throws {
    guard let data=rep.representation(using:.png,properties:[:]) else {throw Problem("无法生成预览")}
    try data.write(to:destination)
}
func render<V:View>(_ view:V,_ w:Int,_ h:Int,_ name:String,_ dark:Bool=false) throws {
    let size=NSSize(width:w,height:h)
    let host=NSHostingView(rootView:view.environment(\.colorScheme,dark ? .dark:.light).frame(width:CGFloat(w),height:CGFloat(h)))
    let win=NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
    win.appearance=NSAppearance(named:dark ? .darkAqua:.aqua)
    win.isReleasedWhenClosed=false
    win.contentView=host
    host.frame=NSRect(origin:.zero,size:size)
    host.layoutSubtreeIfNeeded()
    RunLoop.main.run(until:Date().addingTimeInterval(0.22))
    host.displayIfNeeded()
    guard let rep=host.bitmapImageRepForCachingDisplay(in:host.bounds) else {throw Problem("无法渲染")}
    host.cacheDisplay(in:host.bounds,to:rep)
    try work.child("Preview").folder()
    try imageData(rep,work.child("Preview/"+name+".png"))
    win.close()
}
func icon() throws {
    let dir=work.child("Rewind.iconset")
    try dir.folder()
    for sz in [16,32,128,256,512] {
        for scale in [1,2] {
            let n=sz*scale
            let bmp=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bmp)!
            let t=CGFloat(n)/1024
            NSGraphicsContext.current!.cgContext.scaleBy(x:t,y:t)
            let box=NSBezierPath(roundedRect:NSRect(x:92,y:92,width:840,height:840),xRadius:190,yRadius:190)
            NSGradient(starting:NSColor(Color(0x216356)),ending:NSColor(Color(0x082327)))!.draw(in:box,angle:-80)
            for j in 0...2 {
                let p=NSBezierPath()
                let x=CGFloat(275+180*j)
                p.move(to:NSPoint(x:x+142,y:695));p.line(to:NSPoint(x:x-44,y:512));p.line(to:NSPoint(x:x+142,y:329))
                p.lineCapStyle = .round;p.lineJoinStyle = .round;p.lineWidth=76
                NSColor([lime,Color(0x8be3bc),Color(0x4d998b)][j]).setStroke();p.stroke()
            }
            NSColor(orange).setFill(); NSBezierPath(ovalIn:NSRect(x:717,y:692,width:77,height:77)).fill()
            NSGraphicsContext.restoreGraphicsState()
            let suf=scale==2 ? "@2x":""
            try imageData(bmp,dir.child("icon_\(sz)x\(sz)\(suf).png"))
        }
    }
}
final class Delegate:NSObject,NSApplicationDelegate {
    var window:NSWindow!
    var lease:VaultLease?
    var status:StatusController?
    let smoke=args.contains("--test-menu")
    lazy var model=Studio(smoke ? History(work.child("smoke-"+UUID().uuidString)):History())
    func applicationDidFinishLaunching(_ notification:Notification) {
        if rendering {
            do {
                try icon()
                let h=History(work.child("render-"+UUID().uuidString))
                defer {try? fm.removeItem(at:h.home)}
                let s=Studio(h), b=try h.sample()
                Language.current = .zh
                try s.fixture(b,3)
                try render(Welcome(m:s).frame(height:490).background(paper),474,490,"Welcome")
                s.details=true;s.showTimeline=false
                try render(Workspace(m:s,live:false),1260,740,"TaskDetail")
                s.details=false;s.showTimeline=true;s.lesson=true
                try render(Workspace(m:s,live:false),1100,740,"Lesson")
                s.lesson=false
                let keepPlan=try h.forwardPlan(s.book,3)
                try render(PreviewSheet(plan:keepPlan,m:s,showParts:true),860,530,"Keep")
                s.rangeStart=2;s.rangeEnd=5
                try render(Workbench(m:s,tab:.compare),848,508,"Compare")
                try render(Workbench(m:s,tab:.search,search:"refreshInterval"),848,508,"Search")
                try render(Workspace(m:s,live:false),1130,765,"Rewind")
                try render(Workspace(m:s,live:false),880,530,"Compact")
                s.narrow=false;s.sidebar=true;s.sideBySide=true
                try render(QuickPanel(m:s),582,434,"Quick")
                try render(Connection(m:s,client:nil).frame(width:510,height:455).background(Color(nsColor:.windowBackgroundColor)),510,455,"Privacy")
                try render(Workspace(m:s,live:false),1130,765,"Dark",true)
                s.expanded=true
                try render(Workspace(m:s,live:false),1100,710,"Prompt")
                try render(Station(m:s,area:.rescue),846,510,"Rescue")
                try render(Station(m:s,area:.trial),846,510,"Trial")
                s.travel=s.index
                try render(Travel(m:s),1100,710,"Travel")
                try render(Travel(m:s),1100,710,"TravelDark",true)
                s.travel=nil
                try render(FindRegression(m:s),680,518,"Regression")
                var checks=[String]()
                let probe=RegressionRun()
                let hit=try probe.locate(2...5){i in
                    let ok=try probe.probe(h,b,i,"grep -q 'refreshInterval = 180' Forecast.swift")
                    checks.insert("#"+String(i+1)+(ok ? "   ✓  ":"   ×  ")+s.frames[i].displayTitle,at:0)
                    return ok
                }
                guard hit==5 else {throw Problem("Bad demo boundary")}
                try render(FindRegression(m:s,example:checks,hit:hit),680,518,"Located")
                try render(Station(m:s,area:.updates),846,510,"Updates")
                print("Regression demo retested #5 and #6")
                try render(Station(m:s,area:.privacy),846,510,"PrivacyCenter")
                s.expanded=false;s.sideBySide=false
                try render(Workspace(m:s,live:false),1100,710,"Unified")
                s.sideBySide=true
                let proposal=try h.proposal(s.book,3,.undo,"")
                try render(PreviewSheet(plan:proposal,m:s),836,506,"Restore")
                let proof=try RegressionRun().verify(h,proposal,Checks.palette)
                guard proof.after.passed && !proof.before.passed else {throw Problem("Bad verification demo")}
                try render(VerifyView(m:s,plan:proposal,files:proposal.suggested,chunks:[:],sample:proof),614,512,"Verified")
                print("Verified theme undo in two fresh copies")
                let hunks=PreviewSheet(plan:proposal,m:s,showParts:true)
                try render(hunks,836,506,"Hunks")
                s.tracing=true;s.attribution=try h.trace(s.book,3,"Palette.swift")
                try render(Workspace(m:s,live:false),1100,710,"Trace")
                s.tracing=false
                s.report=h.diagnose(b,logs:h.home)
                try render(HealthPane(m:s),600,610,"Health")
                try render(Connection(m:s).frame(width:510,height:490).background(paper),510,490,"Codex")
                Language.current = .en
                try s.fixture(b,3)
                s.expanded=true
                try render(Workbench(m:s,tab:.compare),848,508,"CompareEN")
                try render(Workbench(m:s,tab:.search),848,508,"FindEN")
                try render(Workbench(m:s,tab:.search,search:"refreshInterval"),848,508,"SearchEN")
                try render(Workspace(m:s,live:false),1100,710,"English")
                s.details=true;s.showTimeline=false
                try render(Workspace(m:s,live:false),1260,740,"TaskDetailEN")
                s.details=false;s.showTimeline=true
                try render(PreviewSheet(plan:try h.forwardPlan(s.book,3),m:s,showParts:true),860,530,"KeepEN")
                s.travel=s.index
                try render(Travel(m:s),1100,710,"TravelEN")
                try render(FindRegression(m:s),680,518,"RegressionEN")
                let rows=checks.map{$0.replacingOccurrences(of:"提高预报刷新频率",with:b.frames[5].displayTitle).replacingOccurrences(of:"调整夜间配色",with:b.frames[3].displayTitle).replacingOccurrences(of:"设置预报刷新间隔",with:b.frames[2].displayTitle).replacingOccurrences(of:"更新窗口标题",with:b.frames[4].displayTitle)}
                try render(FindRegression(m:s,example:rows,hit:hit),680,518,"LocatedEN")
                s.travel=nil
                try render(Station(m:s,area:.rescue),846,510,"RescueEN")
                try render(Station(m:s,area:.trial),846,510,"TrialEN")
                try s.fixture(b,4)
                try render(Workspace(m:s,live:false),1100,710,"TitleEN")
                try s.fixture(b,5)
                try render(Workspace(m:s,live:false),1100,710,"RefreshEN")
                try s.fixture(b,3)
                try render(Workspace(m:s,live:false),880,530,"CompactEN")
                s.narrow=false;s.sidebar=true;s.sideBySide=true
                try render(QuickPanel(m:s),582,434,"QuickEN")
                try render(Connection(m:s,client:nil).frame(width:510,height:470).background(paper),510,470,"PrivacyEN")
                try render(PreviewSheet(plan:proposal,m:s),836,506,"RestoreEN")
                try render(PreviewSheet(plan:proposal,m:s,showParts:true),836,506,"HunksEN")
                let englishProof=try RegressionRun().verify(h,proposal,Checks.palette)
                try render(VerifyView(m:s,plan:proposal,files:proposal.suggested,chunks:[:],sample:englishProof),614,512,"VerifiedEN")
                try Data("enum Palette { static let sky = Color.cyan }\n".utf8).write(to:h.demo.child("Palette.swift"))
                let conflict=try h.proposal(b,3,.undo,"")
                try render(PreviewSheet(plan:conflict,m:s),836,506,"Conflict")
                try h.blob(proposal.current["Palette.swift"]!).write(to:h.demo.child("Palette.swift"))
                let copy=try h.export(proposal,b)
                let applied=try h.apply(proposal,b)
                try s.fixture(applied,applied.frames.count-1)
                try render(Workspace(m:s,live:false),1100,710,"AppliedEN")
                try render(Workbench(m:s,tab:.backups),848,508,"Backups")
                s.rangeStart=0;s.rangeEnd=applied.frames.count-1
                try render(Workbench(m:s,tab:.compare),848,508,"KeptEN")
                let undo=try h.proposal(applied,3,.redo,"")
                let original=try h.apply(undo,applied)
                guard original.frames.last?.files==b.frames.last?.files else {throw Problem("Round trip failed")}
                try s.fixture(original,original.frames.count-1)
                try render(Workspace(m:s,live:false),1100,710,"RestoredEN")
                if args.contains("--large-history") {
                    let many=Studio(h)
                    var history=Book(root:h.demo.path)
                    let now=Date()
                    for i in 0..<10000 {
                        let key=b.frames[3+i%2].key("Palette.swift")!
                        history.frames.append(Frame(id:String(i),date:now.addingTimeInterval(Double(i-9999)*60),title:"Revision "+String(i+1),files:["Palette.swift":key],touched:["Palette.swift"],skipped:0,kind:"自动"))
                    }
                    try many.fixture(history,9999)
                    many.pick(5000)
                    try render(Workspace(m:many,live:false),1100,710,"LargeHistory")
                    guard many.index==5000,many.diff.plus>0 else {throw Problem("Large history failed")}
                    print("Rendered 10,000 frames and jumped to #5001")
                }
                try s.fixture(b,3)
                try fm.moveItem(at:h.demo,to:h.home.child("Offline"))
                try render(Station(m:s,area:.rescue),846,510,"OfflineEN")
                let saved=try h.rescue(b,3,into:h.home)
                guard try Data(contentsOf:saved.child("Palette.swift"))==h.blob(b.frames[3].key("Palette.swift")!) else {throw Problem("Missing rescue")}
                try render(Station(m:s,area:.rescue,output:saved),846,510,"RecoveredEN")
                print("rendered, tested export",copy.lastPathComponent)
                exit(0)
            } catch {print(error);exit(1)}
        }
        Language.load(model.vault)
        model.language=Language.current
        setupMenus()
        NotificationCenter.default.addObserver(self,selector:#selector(setupMenus),name:Notification.Name("RewindLanguage"),object:nil)
        if !smoke {
            do {lease=try VaultLease(model.vault)}
            catch {
                if !args.contains("--background-test"){NSAlert(error:error).runModal()}
                exit(2)
            }
        }
        if !smoke {
            model.leaseCheck={[weak self] in
                guard let self else {return false}
                return self.lease?.active(self.model.vault.home)==true
            }
            model.notifyIssue={[weak self] _ in
                guard self?.model.settings.notices==true,!args.contains("--background-test"),Bundle.main.bundleIdentifier != nil else {return}
                let content=UNMutableNotificationContent()
                content.title="Rewind"
                content.body=L("记录需要检查。请打开菜单栏查看详情。","Recording needs attention. Check the menu bar.")
                UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:"recording",content:content,trigger:nil))
            }
            for event in [NSWorkspace.didWakeNotification,NSWorkspace.didMountNotification,NSWorkspace.didUnmountNotification] {
                NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(wake),name:event,object:nil)
            }
        }
        setupWindow()
    }
    @objc func wake(){
        if lease?.active(model.vault.home) != true {
            guard model.vault.home.child(".recorder.lock").exists,let replacement=try? VaultLease(model.vault) else {return}
            lease=replacement
        }
        model.reconnect()
    }
    @objc func setupMenus() {
        let bar=NSMenu()
        func menu(_ s:String)->NSMenu{
            let item=bar.addItem(withTitle:s,action:nil,keyEquivalent:"")
            let submenu=NSMenu(title:s);item.submenu=submenu;return submenu
        }
        let main=menu("Rewind")
        main.addItem(withTitle:tr("关于 Rewind"),action:#selector(NSApplication.orderFrontStandardAboutPanel(_:)),keyEquivalent:"")
        main.addItem(.separator())
        main.addItem(withTitle:tr("隐藏 Rewind"),action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        main.addItem(withTitle:tr("退出 Rewind"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit=menu(tr("编辑"))
        for (name,act,key) in [(tr("剪切"),"cut:","x"),(tr("复制"),"copy:","c"),(tr("粘贴"),"paste:","v"),(tr("全选"),"selectAll:","a")] {
            edit.addItem(withTitle:name,action:Selector(act),keyEquivalent:key)
        }
        let windows=menu(tr("窗口"))
        windows.addItem(withTitle:tr("最小化"),action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        windows.addItem(withTitle:tr("关闭"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        app.mainMenu=bar
    }
    func setupWindow() {
        let screen=NSScreen.main?.visibleFrame.size ?? NSSize(width:1200,height:850)
        let rect=NSRect(x:0,y:0,width:min(1100,screen.width-36),height:min(710,screen.height-60))
        window=NSWindow(contentRect:rect,styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        window.title="Rewind";window.titleVisibility = .hidden;window.titlebarAppearsTransparent=true
        window.backgroundColor=NSColor(paper);window.isRestorable=false
        window.isReleasedWhenClosed=false
        window.contentView=NSHostingView(rootView:Workspace(m:model).ignoresSafeArea(.container,edges:.top))
        window.contentMinSize=NSSize(width:880,height:530)
        window.setContentSize(rect.size)
        window.center()
        if !smoke && !args.contains("--background-test") {
            window.makeKeyAndOrderFront(nil)
            app.activate(ignoringOtherApps:true)
        }
        status=StatusController(model,window)
        if smoke {
            do {
                let b=try model.vault.sample()
                model.load(b,initial:true)
                model.startClock()
                model.reconcile=false;model.lastScan=Date()
                window.orderBack(nil);window.performClose(nil)
                guard !window.isVisible,status?.item.button != nil else {exit(4)}
                try Data("let refreshInterval = 15\n".utf8).write(to:model.vault.demo.child("Forecast.swift"),options:.atomic)
                DispatchQueue.main.asyncAfter(deadline:.now()+10) {
                    let ok=self.model.watcher.active && self.model.frames.count==7 && !self.window.isVisible
                    self.window.orderBack(nil)
                    let reopened=self.window.isVisible
                    print("menu present · recorded with closed window",ok,"reopened",reopened)
                    self.model.signal?.invalidate();self.model.watcher.stop()
                    try? fm.removeItem(at:self.model.vault.home)
                    exit(ok && reopened ? 0:5)
                }
            } catch {print(error);exit(2)}
        } else {
            model.welcome = !model.vault.prefs.exists
            model.switchTo();model.startClock()
            if Distribution.shared.enabled && !args.contains("--background-test") {Distribution.shared.configure(model.settings)}
            else if model.settings.automaticUpdates==true,let repo=Distribution.repository ?? model.settings.releaseRepo, !args.contains("--background-test") {
                Task {if let result=try? await Updates.latest(repo) {self.model.updateMessage=result.0}}
            }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {false}
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        status?.show();return true
    }
    func applicationWillTerminate(_ n:Notification) {
        model.signal?.invalidate();model.watcher.stop();model.extraWatchers.values.forEach{$0.stop()}
        model.worker.sync {model.bridge.disarm()}
    }
}
let delegate=Delegate()

app.setActivationPolicy(rendering || args.contains("--test-menu") || args.contains("--background-test") ? .accessory:.regular)
app.delegate=delegate
app.run()
