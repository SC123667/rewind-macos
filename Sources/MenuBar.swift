import AppKit

final class StatusController:NSObject,NSMenuDelegate {
    let model:Studio
    let window:NSWindow
    let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
    init(_ m:Studio,_ w:NSWindow) {
        model=m;window=w
        super.init()
        item.button?.image=NSImage(systemSymbolName:"clock.arrow.circlepath",accessibilityDescription:"Rewind")
        item.button?.toolTip=tr("Rewind · 代码时光机")
        let menu=NSMenu()
        menu.delegate=self;item.menu=menu
    }
    func menuNeedsUpdate(_ menu:NSMenu) {
        menu.removeAllItems()
        func entry(_ label:String,_ sel:Selector?=nil,_ key:String="") {
            let it=menu.addItem(withTitle:label,action:sel,keyEquivalent:key)
            it.target=self
        }
        entry("Rewind  ·  "+model.project)
        if !model.incident.isEmpty {entry("⚠  "+model.incident)}
        if let frame=model.frames.last {
            entry(L("最近快照  ","Last snapshot  ")+frame.date.formatted(date:.abbreviated,time:.standard))
            entry(L("今日记录  ","Today  ")+String(model.frames.suffix(100000).filter{Calendar.current.isDateInToday($0.date)}.count))
        }
        let pins=model.settings.protectedRoots
        if !pins.isEmpty {
            entry(L("固定项目 · ","Pinned · ")+String(pins.count))
            for p in pins.sorted() {
                let name=(p as NSString).lastPathComponent
                let state=model.paused ? tr("已暂停"):p==model.book.root ? tr(model.status):model.projectState[p] ?? "…"
                let it=menu.addItem(withTitle:name+"  ·  "+state,action:#selector(openProject(_:)),keyEquivalent:"")
                it.representedObject=p;it.target=self
            }
        }
        if !model.updateMessage.isEmpty {entry(model.updateMessage)}
        entry(model.paused ? tr("已暂停"):model.isDemo ? tr("示例项目"):tr(model.linkStatus))
        entry(tr("Codex 日志 · ")+tr(model.desktopStatus))
        if model.book.cursorEnabled==true {entry(model.paused ? tr("Cursor · 暂停"):tr("Cursor · 已启用"))}
        for root in model.backgroundRoots {
            let it=menu.addItem(withTitle:tr("记录中 · ")+(root as NSString).lastPathComponent,action:#selector(openProject(_:)),keyEquivalent:"")
            it.representedObject=root;it.toolTip=root;it.target=self
        }
        entry(tr(model.status))
        menu.addItem(.separator())
        entry(tr("显示主窗口"),#selector(show))
        entry(tr("打开项目…"),#selector(choose),"o")
        if !model.book.root.isEmpty {
            entry(model.paused ? tr("继续全部记录"):tr("暂停全部记录"),#selector(toggle))
            entry(L("时间旅行","Time Travel"),#selector(travel))
            entry(L("预览撤销最近任务","Review last task"),#selector(undoTask))
            entry(tr("保存快照"),#selector(snap),"s")
            entry(model.book.recording==nil ? tr("记录一轮…"):tr("结束本轮"),#selector(mark))
            entry(tr("打开快照目录"),#selector(reveal))
        }
        menu.addItem(.separator())
        entry(tr("退出 Rewind"),#selector(quit),"q")
    }
    @objc func show() {
        NSApp.activate(ignoringOtherApps:true)
        if window.isMiniaturized {window.deminiaturize(nil)}
        window.makeKeyAndOrderFront(nil)
    }
    @objc func openProject(_ sender:NSMenuItem) {
        guard let root=sender.representedObject as? String else{return}
        show();model.switchTo(URL(fileURLWithPath:root))
    }
    @objc func choose() {show();model.choose()}
    @objc func toggle() {model.configure(nil,pause:!model.paused)}
    @objc func travel(){show();model.travel=model.index}
    @objc func undoTask(){
        show()
        if let i=model.frames.lastIndex(where:{$0.turn != nil && $0.kind != "任务起点" && $0.turn?.state != "记录中"}) {
            model.pick(i);model.tryRestore(.undo)
        } else {model.error=L("没有已完成任务","No completed task")}
    }
    @objc func snap() {model.tick(tr("菜单栏快照"),manual:true)}
    @objc func mark() {if model.book.recording==nil {show();model.sessionName=true} else {model.session("")}}
    @objc func reveal() {NSWorkspace.shared.open(model.vault.home)}
    @objc func quit() {NSApp.terminate(nil)}
}
