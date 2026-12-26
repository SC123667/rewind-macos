import SwiftUI
import AppKit

enum Panel:String,CaseIterable,Identifiable {
    case compare,search,backups,storage
    var id:String {rawValue}
    var title:String {
        switch self {
        case .compare:return L("区间对比","Compare")
        case .search:return L("查找变更","Find change")
        case .backups:return L("恢复历史","Backups")
        case .storage:return L("存储与隐私","Storage")
        }
    }
}

extension Studio {
    func showPanel(_ tab:Panel) {
        guard !busy,!frames.isEmpty else {return}
        rangeStart=max(0,anchor ?? (tab == .search ? 0:max(0,index-1)))
        rangeEnd=index>rangeStart ? index:frames.count
        panel=tab
    }
    func favorite(_ i:Int) {
        guard !busy,frames.indices.contains(i) else {return}
        let root=book.root,id=frames[i].id
        busy=true
        worker.async {
            do {
                var b=try self.vault.book(URL(fileURLWithPath:root))
                if let j=b.frames.firstIndex(where:{$0.id==id}) {b.frames[j].starred=b.frames[j].starred != true}
                let result=try self.vault.persist(b)
                DispatchQueue.main.async {self.book=self.example(result);self.busy=false}
            } catch {self.fail(error)}
        }
    }
    func afterPanel(){
        if let next=queued {queued=nil;plan=next}
    }
}

extension Studio {
    func inspectFolder(_ url:URL){
        guard !busy else {return}
        let path=url.resolvingSymlinksInPath().standardizedFileURL
        if recent.contains(path.path) {switchTo(path);return}
        busy=true
        worker.async {
            do {
                let report=try self.vault.inventory(path.path)
                DispatchQueue.main.async {self.busy=false;self.intake=report}
            } catch {self.fail(error)}
        }
    }
    func accept(_ input:Intake,_ save:Bool,_ background:Bool,_ exclude:Set<String>){
        var options=settings
        var priv=Set(options.privateRoots ?? []),pins=Set(options.pinned ?? [])
        if !save {priv.insert(input.path)} else {priv.remove(input.path)}
        if background {pins.insert(input.path)}
        var allowed=Set(options.promptConsent ?? [])
        if save {allowed.insert(input.path)} else {allowed.remove(input.path)}
        options.promptConsent=allowed.sorted()
        options.privateRoots=priv.sorted();options.pinned=pins.sorted()
        var blocks=options.blockedFiles ?? [:];blocks[input.path]=exclude.sorted();options.blockedFiles=blocks
        do {
            try vault.saveSettings(options);settings=options;intake=nil
            switchTo(URL(fileURLWithPath:input.path))
        } catch {self.error=error.localizedDescription}
    }
}
