import SwiftUI
import AppKit
import ServiceManagement
import UserNotifications

struct ConfirmFolder:View {
    @ObservedObject var m:Studio
    let input:Intake
    @State var save=false
    @State var background=true
    @State var excluded=Set<String>()
    @State var skipped=false
    @State var filter=""
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(L("保护 ","Protect ")+(input.path as NSString).lastPathComponent).font(.title2.weight(.semibold))
            Text(input.path).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
            HStack {
                Picker("",selection:$skipped){
                    Text(L("可记录 ","Eligible ")+String(input.tree.count)).tag(false)
                    Text(L("跳过 ","Skipped ")+String(input.skips.count)).tag(true)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Text(Storage.size(input.size)).foregroundStyle(.secondary)
                if !input.risks.isEmpty {Label(String(input.risks.count),systemImage:"exclamationmark.triangle").foregroundStyle(.orange)}
            }
            TextField(L("筛选文件","Filter files"),text:$filter).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:8){
                    ForEach((skipped ? input.skips:input.tree.keys.sorted()).filter{filter.isEmpty || $0.localizedCaseInsensitiveContains(filter)},id:\.self){f in
                        HStack{
                            if !skipped {
                                Toggle("",isOn:Binding(get:{!excluded.contains(f)},set:{if $0 {excluded.remove(f)} else {excluded.insert(f)}})).labelsHidden()
                            }
                            Text(f).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            if input.risks.contains(f) {Text(L("疑似敏感","Review")).foregroundStyle(.orange)}
                        }
                    }
                }.padding(11)
            }.background(canvas,in:RoundedRectangle(cornerRadius:8))
            Toggle(L("切换项目后继续在后台保护","Keep watching after switching projects"),isOn:$background)
            Toggle(L("保存本项目的任务指令","Save task prompts for this project"),isOn:$save).disabled(!m.settings.savesPrompts)
            Text(L("仅检查已保存文本，疑似敏感文件默认不选。确认后会持续记录范围内的文件，快照库本身不加密。","Saved text only. Suspected secrets start unchecked. Confirming enables ongoing capture. Vault contents are unencrypted unless the volume is encrypted.")).font(.callout).foregroundStyle(.secondary)
            HStack{
                Button(tr("取消")){m.intake=nil;m.setupAfterOpen=false}.keyboardShortcut(.cancelAction)
                Spacer()
                Button(L("开始保护","Start protecting")){m.accept(input,save,background,excluded)}.keyboardShortcut(.defaultAction).disabled(excluded.count>=input.tree.count)
            }
        }.padding(22).frame(width:592,height:512).onAppear{excluded=Set(input.risks)}
    }
}

enum Decision:String,Identifiable {
    case eraseFile,erasePrompt,worktree,trash,run,link,migrate
    var id:String {rawValue}
    var title:String {
        switch self {
        case .eraseFile:return L("清除此路径的历史并停止记录？","Erase this path’s history and exclude it?")
        case .erasePrompt:return L("清除此任务的指令？","Erase this task’s prompt?")
        case .worktree:return L("创建独立 Git 工作树？","Create a detached Git worktree?")
        case .trash:return L("把整个试用目录移到废纸篓？","Move the entire trial to Trash?")
        case .run:return L("在独立目录中运行命令？","Run this command in the copy?")
        case .link:return L("将历史复制关联到所选目录？","Link a copy of history to this folder?")
        case .migrate:return L("复制快照库并在下次启动切换？","Copy the vault and switch on restart?")
        }
    }
}

struct Station:View {
    @ObservedObject var m:Studio
    @State var area:Area
    @State var loading=false
    @State var failure=""
    @State var message=""
    @State var listing=Tree()
    @State var prior=[String:Int]()
    @State var filter=""
    @State var selected=""
    @State var snippet=""
    @State var output:URL?
    @State var identity:String?
    func identifier(_ dir:URL)->String? {
        guard dir.path==dir.resolvingSymlinksInPath().path,
              let a=try? fm.attributesOfItem(atPath:dir.path),a[.type] as? FileAttributeType == .typeDirectory,
              let disk=a[.systemNumber],let file=a[.systemFileNumber] else {return nil}
        return "\(disk):\(file)"
    }
    @State var linked=false
    @State var savedTrials=[TrialInfo]()
    @State var fill=false
    @State var archiveConfirm=false
    @State var destinationArchive:URL?
    @State var baseArchive:URL?
    @State var encrypted=false
    @State var passphrase=""
    @State var inventoryNote=""
    @State var removal=false
    var trialChecklist:String {
        let manifests=["Package.swift":"SwiftPM","package.json":"npm","requirements.txt":"Python","pyproject.toml":"Python","Cargo.toml":"Cargo","Gemfile":"Ruby","go.mod":"Go","Podfile":"CocoaPods"]
        let required=Set(listing.keys.compactMap{manifests[($0 as NSString).lastPathComponent]}).sorted()
        let summary=required.isEmpty ? L("未识别依赖清单，请检查运行环境。","Check dependencies manually. No known manifests found."):L("需准备依赖 ","Prepare dependencies for ")+required.joined(separator:", ")
        let assets=gitAssets>0 ? L("可从 Git 补齐资源。","Git assets available."):L("未找到可补齐的 Git 资源。","No restorable Git assets found.")
        return summary+"  "+assets
    }
    @State var gitAssets=0
    @State var command="swift test"
    @State var decision:Decision?
    @State var destination:URL?
    @State var report:Audit?
    @State var review:GitReview?
    @State var commit=""
    @State var delta:Comparison?
    @State var secret=""
    @State var remember=false
    @State var repo=""
    @State var auto=false
    @State var beta=false
    @State var download=false
    @State var checkLaunch=false
    @State var release:URL?
    @State var hiddenOnly=false
    @State var previewID=UUID()
    @State var ticket=UUID()
    @State var frozen:Book?
    @State var page=0
    var book:Book {frozen ?? m.book}
    var position:Int {min(page,max(0,book.frames.count-1))}
    var version:Frame? {book.frames.indices.contains(position) ? book.frames[position]:nil}
    var paths:[String] { (hiddenOnly ? Array(prior.keys):Array(listing.keys)).filter{filter.isEmpty || $0.localizedCaseInsensitiveContains(filter)}.sorted() }
    func job<T>(_ action:@escaping ()throws->T,_ next:@escaping (T)->Void) {
        let id=UUID()
        ticket=id;loading=true;failure="";message=""
        m.worker.async {
            let value=Result{try action()}
            DispatchQueue.main.async {
                guard ticket==id else {return}
                loading=false;m.maintenanceBusy=false
                switch value {case .success(let v):next(v)
                case .failure(let e):failure=tr(e.localizedDescription)}
            }
        }
    }
    func choose()->URL? {
        let p=NSOpenPanel()
        p.canChooseDirectories=true;p.canChooseFiles=false;p.allowsMultipleSelection=false
        return p.runModal() == .OK ? p.url?.resolvingSymlinksInPath():nil
    }
    func show(_ f:String) {
        let v=m.vault,token=UUID()
        previewID=token;selected=f;snippet=""
        guard let k=listing[f] ?? prior[f].flatMap({book.frames[$0].key(f)}) else {return}
        m.worker.async {
            let data=try? v.blob(k)
            let body=data.map{String(decoding:$0.prefix(32000),as:UTF8.self)+($0.count>32000 ? "\n…":"")} ?? L("内容损坏或缺失","Missing or damaged object")
            DispatchQueue.main.async {if previewID==token {snippet=body}}
        }
    }
    func refresh(){
        failure="";message="";ticket=UUID();report=nil
        let b=book,i=position,v=m.vault
        switch area {
        case .rescue,.trial:
            listing=[:];prior=[:];selected="";snippet="";fill=false;gitAssets=0;inventoryNote=""
            let trialMode=area == .trial
            guard !b.frames.isEmpty else {return}
            job({
                let files=try v.snapshotFiles(b,i),rules=try CaptureRules(b.root,v.settings())
                var removed=[String:Int]()
                for j in 0...i {
                    let frame=b.frames[j]
                    for f in frame.touched where files[f]==nil && frame.key(f) != nil && rules.permitsExport(f) {removed[f]=j}
                }
                let count=trialMode && b.frames[i].git != nil ? (try? v.resources(b,i,to:nil)) ?? 0:0
                let trials=trialMode ? (try? v.trials()) ?? []:[]
                return (files,removed,count,trials)
            }){listing=$0.0;prior=$0.1;gitAssets=$0.2;savedTrials=$0.3;show(paths.contains(m.path) ? m.path:paths.first ?? "")}
        case .projects:
            let roots=Array(Set(m.recent+(m.settings.pinned ?? [])+[m.book.root]))
            m.worker.async {
                var dates=[String:Date]()
                for p in roots.prefix(80) where v.database(p).exists {
                    if let raw=try? Database(v.database(p)).one("SELECT meta FROM frames ORDER BY seq DESC LIMIT 1"),
                       let f=try? JSONDecoder().decode(Frame.self,from:Data(raw.utf8)) {dates[p]=f.date}
                }
                let ready=dates
                DispatchQueue.main.async{m.snapDates=ready}
            }
        case .git:
            review=nil;delta=nil
            job({try v.gitReview(b.root)}){review=$0;commit=$0.point.commit}
        case .updates:
            repo=Distribution.repository ?? m.settings.releaseRepo ?? "";auto=m.settings.automaticUpdates==true;beta=m.settings.allowBeta==true;download=m.settings.downloadUpdates==true
            checkLaunch=SMAppService.mainApp.status == .enabled
        default:break
        }
    }
    func restore(_ parent:URL,_ one:Bool=false,_ worktree:Bool=false) {
        let v=m.vault,b=book,i=one ? prior[selected] ?? position:position,f=selected
        let isTrial=area == .trial,include=fill
        job({
            let files=try v.snapshotFiles(b,i).filter{!one || $0.key==f}
            try reviewExport(v,Set(files.values))
            let folder=try v.rescue(b,i,into:parent,only:one ? [f]:nil,worktree:worktree)
            if isTrial {
                try v.rememberTrial(folder,b,i,worktree)
                if include {_=try v.resources(b,i,to:folder)}
            }
            return folder
        }){url in
            output=url;identity=identifier(url);linked=worktree
            if isTrial {detailsForTrial(url)}
            message=L("已核验并导出  ","Verified copy  ")+url.lastPathComponent
        }
    }
    func update(_ path:String,_ key:WritableKeyPath<RecorderSettings,[String]?>,_ state:Bool){
        var options=m.settings
        var set=Set(options[keyPath:key] ?? [])
        if state {set.insert(path)} else {set.remove(path)}
        if key == \.privateRoots {
            var allowed=Set(options.promptConsent ?? [])
            if state {allowed.remove(path)} else {allowed.insert(path)}
            options.promptConsent=allowed.sorted()
        }
        options[keyPath:key]=set.sorted()
        m.configure(nil,pause:m.paused,options:options)
    }
    func go(_ path:String){
        m.area=nil
        DispatchQueue.main.async {m.switchTo(URL(fileURLWithPath:path))}
    }
    var projects:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14){
                HStack {
                    Text(L("项目保护","Project protection")).font(.title2.weight(.semibold))
                    Spacer()
                    Button(L("添加项目…","Add project…")){m.area=nil;DispatchQueue.main.async{m.choose()}}
                }
                ForEach(m.discovered,id:\.self){p in
                    HStack {
                        Label(p,systemImage:"folder.badge.questionmark").lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button(L("核对新项目…","Review new folder…")){m.area=nil;DispatchQueue.main.async{m.inspectFolder(URL(fileURLWithPath:p))}}
                    }
                }
                Text(L("固定后，切换窗口仍会继续记录。暂停只影响该项目。","Pinned folders stay protected across project switches. Pause applies to one folder.")).foregroundStyle(.secondary)
                ForEach(Array(Set(m.recent + (m.settings.pinned ?? []) + (m.isDemo ? []:[m.book.root]))).sorted(),id:\.self){p in
                    let pin=(m.settings.pinned ?? []).contains(p),off=(m.settings.muted ?? []).contains(p)
                    HStack(spacing:14){
                        Image(systemName:"folder.fill").foregroundStyle(Color.accentColor).font(.title2)
                        VStack(alignment:.leading,spacing:4){
                            Text((p as NSString).lastPathComponent).fontWeight(.medium)
                            if let when=m.snapDates[p] {Text(L("最近快照 ","Last snapshot ")+when.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)}
                            Text(p).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(m.paused || off ? tr("已暂停"):m.settings.excludes(p) ? tr("已排除"):p==m.book.root ? tr(m.status):m.projectState[p] ?? L("未监听","Idle")).font(.caption).lineLimit(1)
                        Tool(pin ? "pin.fill":"pin",L("后台保护","Keep protected")){update(p,\.pinned,!pin)}
                        Tool(off ? "play.circle":"pause.circle",L("切换暂停","Pause or resume")){update(p,\.muted,!off)}
                        Button(L("打开","Open")){go(p)}
                    }.padding(14).background(canvas,in:RoundedRectangle(cornerRadius:11))
                }
                if m.isDemo && m.recent.isEmpty {Text(L("添加第一个文件夹前，你可以先在「救援」中体验找回文件。","Try recovering a file in Rescue before adding your first folder.")).padding(.top,40)}
            }.padding(22)
        }
    }
    var versionBar:some View {
        HStack(spacing:10){
            Image(systemName:area == .trial ? "square.on.square":"lifepreserver").foregroundStyle(Color.accentColor)
            Text(m.project).font(.headline)
            if !URL(fileURLWithPath:book.root).exists {Label(L("原目录离线","Original offline"),systemImage:"externaldrive.badge.xmark").foregroundStyle(.orange)}
            Spacer()
            if let version {
                Text("#\(position+1) · "+version.displayTitle).lineLimit(1)
                Stepper("",value:$page,in:0...max(0,book.frames.count-1)).labelsHidden()
                Menu {
                    ForEach(Array(book.frames.indices.reversed().filter{abs(position-$0)<30 || $0==0 || $0==book.frames.count-1 || book.frames[$0].starred==true}),id:\.self){i in
                        Button("#\(i+1) · "+book.frames[i].displayTitle){page=i}
                    }
                } label:{Image(systemName:"ellipsis")}.menuIndicator(.hidden).fixedSize()
            }
        }.padding(.horizontal,18).frame(height:44)
    }
    var browser:some View {
        HStack(spacing:0){
            VStack(spacing:8) {
                if area == .rescue {
                    Picker("",selection:$hiddenOnly){
                        Text(L("已记录","Saved")).tag(false)
                        Text(L("已删除","Deleted")).tag(true)
                    }.pickerStyle(.segmented).labelsHidden().onChange(of:hiddenOnly){_,_ in show(paths.contains(m.path) ? m.path:paths.first ?? "")}
                }
                TextField(L("筛选文件","Filter files"),text:$filter).textFieldStyle(.roundedBorder)
                ScrollView{
                    LazyVStack(alignment:.leading,spacing:3){
                        ForEach(paths,id:\.self){f in
                            Button{show(f)} label:{
                                HStack{
                                    Image(systemName:"doc.text").foregroundStyle(.secondary)
                                    Text(f).lineLimit(2).truncationMode(.middle)
                                    Spacer()
                                }.padding(8).background(f==selected ? Color.accentColor.opacity(0.13):.clear,in:RoundedRectangle(cornerRadius:7)).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }.padding(12).frame(width:230)
            Divider()
            VStack(alignment:.leading,spacing:0){
                Text(selected.isEmpty ? L("无匹配记录","No matches"):selected).fontWeight(.medium).lineLimit(1).padding(14)
                Divider()
                ScrollView{
                    Text(verbatim:snippet).font(mono).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).padding(16)
                }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            }.background(canvas)
        }
    }
    func saveArchive(){
        let panel=NSSavePanel()
        panel.nameFieldStringValue=m.project+".rewind"
        guard panel.runModal() == .OK,let dest=panel.url else {return}
        destinationArchive=dest;archiveConfirm=true
    }
    func writeArchive(){
        guard let dest=destinationArchive else {return}
        let v=m.vault,b=book,prior=baseArchive
        job({try v.archive(b,to:dest,reusing:prior)}){_ in
            message=L("已校验归档","Archive verified")
            NSWorkspace.shared.activateFileViewerSelecting([dest])
        }
    }
    func readArchive(){
        let p=NSOpenPanel()
        p.canChooseDirectories=true;p.canChooseFiles=false;p.allowsMultipleSelection=false
        p.message=L("选择 .rewind 归档目录","Choose a .rewind archive folder")
        guard p.runModal() == .OK,let source=p.url,let parent=choose() else {return}
        job({try Chronicle.recover(source,into:parent)}){dir in
            message=L("已重建 Project 和独立 Vault","Rebuilt Project and independent Vault")
            NSWorkspace.shared.open(dir)
        }
    }
    var rescue:some View {
        VStack(alignment:.leading,spacing:0){
            versionBar;Divider()
            HStack {
                Text(L("只提取已记录文本。原目录不可用时，仍可恢复到新目录。","Recover recorded text into a new folder even if the original is offline.")).foregroundStyle(.secondary)
                Spacer()
                Button(L("重建搜索索引","Rebuild search index")){
                    let v=m.vault,b=book
                    job({try v.resetSearchIndex(b.root)}){_ in message=L("索引已清理，下次搜索时重建","Index cleared. Next search rebuilds it.")}
                }.disabled(version==nil)
                Button(L("检查完整性","Verify")){
                    let b=book,i=position,v=m.vault
                    job({var subset=b;subset.frames=[b.frames[i]];return try v.audit(subset,all:false)}){r in
                        message=L("已核验 \(r.checked) 个对象，异常 \(r.bad.count)","Verified \(r.checked) objects · \(r.bad.count) issues")+(r.bad.isEmpty ? "":" · "+r.bad.sorted().prefix(3).joined(separator:", "))
                    }
                }.disabled(version==nil)
            }.padding(.horizontal,18).frame(height:42)
            browser;Divider()
            HStack {
                if let output {Button(L("在访达中查看","Show in Finder")){NSWorkspace.shared.open(output)}}
                else {Text(Language.fileCount(paths.count)).foregroundStyle(.secondary)}
                Spacer()
                Menu(L("归档","Archive")){
                    Button(L("独立归档…","New archive…")){baseArchive=nil;saveArchive()}
                    Button(L("复用已有归档…","Reuse prior archive…")){
                        if let old=choose(),old.pathExtension=="rewind"{baseArchive=old;saveArchive()}
                    }
                    Button(L("加密磁盘映像…","Encrypted disk image…")){passphrase="";encrypted=true}
                }.fixedSize().disabled(version==nil)
                .sheet(isPresented:$encrypted){
                    VStack(alignment:.leading,spacing:15){
                        Text(L("加密历史归档","Encrypted archive")).font(.title2.bold())
                        Text(L("保存为 AES-256 磁盘映像。请妥善保管口令，恢复前在访达中挂载。","Save an AES-256 disk image. Keep the passphrase safe. Mount in Finder before recovery."))
                        SecureField(L("至少 12 个字符","12 characters or more"),text:$passphrase)
                        HStack{
                            Button(tr("取消")){passphrase="";encrypted=false}
                            Spacer()
                            Button(L("选择位置…","Choose destination…")){
                                let p=NSSavePanel()
                                p.nameFieldStringValue=m.project+"-History.dmg"
                                guard p.runModal() == .OK,let dir=p.url else {return}
                                let secret=passphrase,v=m.vault,b=book
                                passphrase="";encrypted=false
                                job({try v.sealedArchive(b,dir,secret)}){_ in message=L("已创建加密归档","Encrypted archive created");NSWorkspace.shared.activateFileViewerSelecting([dir])}
                            }.disabled(passphrase.count<12)
                        }
                    }.padding(24).frame(width:420)
                }
                Button(L("从归档恢复…","Open archive…")){readArchive()}
                Button(L("重新关联…","Relink…")){if let url=choose(){destination=url;decision = .link}}.disabled(m.isDemo)
                Button(L("提取所选…","Extract file…")){if let url=choose(){restore(url,true)}}.disabled(selected.isEmpty || !paths.contains(selected))
                Button(L("恢复到新目录…","Recover copy…")){if let url=choose(){restore(url)}}.buttonStyle(.borderedProminent).disabled(listing.isEmpty || hiddenOnly)
            }.padding(15)
        }
    }
    func launch(_ url:URL,_ id:String) {
        guard let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:id) else {failure=L("未安装此应用","Application unavailable");return}
        NSWorkspace.shared.open([url],withApplicationAt:app,configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil)
    }
    func detailsForTrial(_ dir:URL){
        let v=m.vault
        m.worker.async{
            let note=(try? v.trials().first(where:{$0.path==dir.path})?.details()) ?? ""
            DispatchQueue.main.async{if output==dir {inventoryNote=note}}
        }
    }
    func merge(_ dir:URL){
        let b=book,v=m.vault
        job({
            guard let item=try v.trials().first(where:{$0.path==dir.path && $0.valid}) else {throw Problem("Trial unavailable")}
            return try v.mergeTrial(item,b)
        }){m.queued=$0;m.area=nil}
    }
    var trial:some View {
        VStack(alignment:.leading,spacing:0) {
            versionBar;Divider()
            Text(L("默认仅复制文本。可选资源取自 Git 提交，依赖需自行准备。命令使用当前用户权限。","Saved text by default. Optional assets come from Git. Prepare dependencies separately. Commands run with your privileges.")).foregroundStyle(.secondary).padding(14)
            if let output {
                VStack(alignment:.leading,spacing:15) {
                    HStack{
                        Text(output.path).lineLimit(2).textSelection(.enabled)
                        Spacer()
                        Button(L("返回列表","All copies")){self.output=nil;refresh()}
                        Button(L("预览合并…","Review merge…")){merge(output)}.buttonStyle(.borderedProminent)
                    }
                    HStack{
                        Button("Finder"){NSWorkspace.shared.open(output)}
                        Button("Cursor"){launch(output,"com.todesktop.230313mzl4w4u92")}.disabled(NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.todesktop.230313mzl4w4u92")==nil)
                        Button("Xcode"){launch(output,"com.apple.dt.Xcode")}.disabled(NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.dt.Xcode")==nil)
                        Button(L("终端","Terminal")){launch(output,"com.apple.Terminal")}
                        Spacer()
                        if !linked {Button(L("移到废纸篓…","Move to Trash…")){decision = .trash}}
                    }
                    Divider()
                    if !inventoryNote.isEmpty {Text(inventoryNote).font(.callout).foregroundStyle(.secondary)}
                    Text(L("请先审阅项目脚本。命令可访问副本以外的位置。","Review the scripts first. Commands can access files outside this copy.")).foregroundStyle(.orange)
                    HStack{
                        TextField(L("命令","Command"),text:$command).textFieldStyle(.roundedBorder)
                        Button(L("在终端中运行…","Run in Terminal…")){decision = .run}.disabled(command.isEmpty)
                    }
                    if linked {Text(L("工作树共享 Git 元数据。使用 git worktree remove 清理。","Shared Git metadata. Use git worktree remove for cleanup."))}
                }.padding(20).background(canvas,in:RoundedRectangle(cornerRadius:12)).padding(18)
                Spacer()
            } else {
                browser;Divider()
                Text(trialChecklist).font(.callout).foregroundStyle(.secondary).padding(.horizontal,16).padding(.top,8)
                HStack{
                    Menu(L("试用副本","Trial copies")){
                        ForEach(savedTrials.filter{$0.root==book.root}){item in
                            let url=URL(fileURLWithPath:item.path)
                            Button(url.lastPathComponent+(item.linked ? " · Git":"")){
                                guard item.valid else {failure=L("副本已移动或不可用","Copy moved or unavailable");return}
                                linked=item.linked;identity=item.identity;output=url;detailsForTrial(url)
                            }
                        }
                    }.fixedSize().disabled(!savedTrials.contains{$0.root==book.root})
                    Text(Language.fileCount(listing.count)+" · "+L("跳过 ","Skipped ")+String(version?.skipped ?? 0)).foregroundStyle(.secondary)
                    if gitAssets>0 {Toggle(L("补齐 \(gitAssets) 个资源","Add \(gitAssets) assets"),isOn:$fill)}
                    Button(L("创建 Git 工作树…","Create Git worktree…")){if let url=choose(){destination=url;decision = .worktree}}.disabled(version?.git==nil)
                    Spacer()
                    Button(L("选择位置并创建副本…","Create trial copy…")){if let url=choose(){restore(url)}}.buttonStyle(.borderedProminent).disabled(listing.isEmpty)
                }.padding(16)
            }
        }
    }
    var git:some View {
        VStack(alignment:.leading,spacing:12){
            if let review {
                Text((version?.branch ?? "HEAD")+"   ·   "+String(review.point.commit.prefix(12))).font(.headline)
                HStack(alignment:.top){
                    ForEach(0..<2,id:\.self){i in
                        VStack(alignment:.leading,spacing:6){
                            Text(i==0 ? L("暂存区","Staged"):L("未暂存 · 已跟踪","Unstaged · Tracked")).foregroundStyle(.secondary)
                            ScrollView{Text(verbatim:(i==0 ? review.staged:review.unstaged).isEmpty ? "—":(i==0 ? review.staged:review.unstaged)).font(mono).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}
                        }.padding(12).background(canvas,in:RoundedRectangle(cornerRadius:9))
                    }
                }.frame(height:102)
                HStack{
                    Picker(L("提交","Commit"),selection:$commit){
                        ForEach(review.commits,id:\.self){line in Text(String(line.prefix(10))+" "+line.dropFirst(review.point.commit.count+1)).tag(String(line.prefix(review.point.commit.count)))}
                    }
                    Text(m.path).lineLimit(1)
                    Button(L("与快照比较","Compare to snapshot")){
                        let b=book,i=position,f=m.path,sha=commit,v=m.vault
                        job({try v.commitDiff(b,i,f,sha)}){delta=$0}
                    }.disabled(m.path.isEmpty)
                }
                if let delta {ParallelChanges(value:delta)} else {Spacer()}
            } else {Spacer()}
        }.padding(18)
    }
    var privacy:some View {
        ScrollView{
            VStack(alignment:.leading,spacing:14) {
                Text(L("记录范围","Capture policy")).font(.headline)
                Toggle(L("保存本项目指令","Keep prompts for this folder"),isOn:Binding(get:{m.settings.allowsPrompt(book.root)},set:{update(book.root,\.privateRoots,!$0)})).disabled(!m.settings.savesPrompts || m.isDemo)
                HStack{
                    Button(L("检查历史敏感内容","Scan historical text")){
                        let v=m.vault,b=book
                        job({try v.audit(b)}){report=$0}
                    }
                    Button(L("删除本轮指令…","Erase prompt…")){decision = .erasePrompt}.disabled(m.isDemo || version?.turn==nil)
                    Button(L("删除所选路径历史…","Forget file…")){decision = .eraseFile}.disabled(m.isDemo || m.path.isEmpty)
                    Text(m.path).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                }
                if let r=report {
                    Text(L("检查 \(r.checked) 个对象 · 疑似敏感 \(r.files.count) · 损坏 \(r.bad.count)","Checked \(r.checked) objects · \(r.files.count) flagged · \(r.bad.count) damaged"))
                    ForEach(r.files.union(r.bad).sorted(),id:\.self){p in Text(p).textSelection(.enabled).foregroundStyle(.orange)}
                }
                Text(L("扫描结果仅供核对。删除历史不会删除源码、导出副本或其他项目共享的内容。","Review findings. Erasure leaves source files, exports and objects used by other projects intact.")).foregroundStyle(.secondary)
                Divider()
                Text(L("加密磁盘与迁移","Encrypted disk and migration")).font(.headline)
                Text(L("可新建 macOS 加密稀疏磁盘镜像。挂载后选择该卷复制快照库。退出 Rewind 后请推出磁盘，启动前先解锁。原库原样保留。","Create an encrypted macOS sparse bundle. Mount it and choose the volume for migration. Eject after quitting and unlock before launch. The old vault stays in place.")).foregroundStyle(.secondary)
                HStack{
                    SecureField(L("新口令，至少 12 位","New passphrase, 12+ characters"),text:$secret).textFieldStyle(.roundedBorder)
                    if Bundle.main.object(forInfoDictionaryKey:"RewindPortable") as? Bool != true {
                        Toggle(L("在钥匙串保留副本","Save in Keychain"),isOn:$remember)
                    }
                    Button(L("创建镜像…","Create image…")){
                        let p=NSSavePanel();p.nameFieldStringValue="Rewind.sparsebundle"
                        if p.runModal() == .OK,let url=p.url {
                            let password=secret,save=remember;secret=""
                            job({try VaultDisk.create(url,password:password,remember:save)}){_ in NSWorkspace.shared.activateFileViewerSelecting([url]);message=L("请打开镜像后迁移，妥善保留口令","Mount the image before migrating. Keep the passphrase safe.")}
                        }
                    }.disabled(secret.count<12)
                }
                Text(m.vault.home.path).textSelection(.enabled).foregroundStyle(.secondary)
                HStack {
                    Button(m.paused ? L("继续记录","Resume"):L("暂停全部记录","Pause all")){m.configure(nil,pause:!m.paused)}
                    Button(L("复制并切换快照库…","Copy and switch vault…")){if let url=choose(){destination=url.child("Rewind Data/Vault");decision = .migrate}}.disabled(!m.paused || ProcessInfo.processInfo.environment["REWIND_HOME"] != nil)
                    Text(L("迁移前请暂停，关闭其他实例","Pause and close other instances first")).foregroundStyle(.secondary)
                }
            }.padding(22)
        }
    }
    var updates:some View {
        VStack(alignment:.leading,spacing:16){
            Text("Rewind 1.2.0").font(.title.weight(.semibold))
            Text(L("撤销前验证、风险提示、快捷搜索和加密归档。","Verify undo, review risks, search with ⌘K and encrypt archives."))
            Toggle(L("记录异常时通知我","Notify me about recording problems"),isOn:Binding(get:{m.settings.notices==true},set:{on in
                if !on {var o=m.settings;o.notices=false;m.configure(nil,pause:m.paused,options:o);return}
                Task{
                    do {
                        let allowed=try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert])
                        if allowed {var o=m.settings;o.notices=true;m.configure(nil,pause:m.paused,options:o)}
                        else {failure=L("请在系统设置允许通知","Enable notifications in System Settings")}
                    } catch {failure=error.localizedDescription}
                }
            }))
            Toggle(L("登录时启动","Start at login"),isOn:Binding(get:{checkLaunch},set:{on in
                do {
                    if on {try SMAppService.mainApp.register()} else {try SMAppService.mainApp.unregister()}
                    checkLaunch=SMAppService.mainApp.status == .enabled
                    if on && !checkLaunch {message=L("请在系统设置中允许登录项","Allow the login item in System Settings")}
                } catch {failure=error.localizedDescription}
            }))
            Divider()
            if Distribution.shared.enabled {
                Text(L("Sparkle 签名更新","Signed updates with Sparkle")).font(.headline)
                Toggle(L("定期检查更新","Check automatically"),isOn:$auto)
                Toggle(L("自动下载更新","Download automatically"),isOn:$download).disabled(!auto)
                Toggle(L("接收测试版本","Include beta versions"),isOn:$beta)
                HStack {
                    Button(L("保存设置","Save settings")){
                        var options=m.settings;options.allowBeta=beta;options.downloadUpdates=download;options.automaticUpdates=auto
                        Distribution.shared.configure(options)
                        m.configure(nil,pause:m.paused,options:options)
                    }
                    Button(L("检查更新…","Check for updates…")){Distribution.shared.check()}
                }
            } else {
            Text(L("从公开 GitHub 仓库检查版本","Check a public GitHub repository")).font(.headline)
            Text(L("默认不联网。开启后会向 GitHub 请求所填仓库的最新正式版本，不发送项目数据。","Offline by default. Requests the latest stable release from GitHub for the repository below. Project data stays local.")).foregroundStyle(.secondary)
            HStack{
                TextField("owner/repository",text:$repo).disabled(Distribution.repository != nil).textFieldStyle(.roundedBorder)
                Button(L("检查版本","Check now")){
                    let slug=repo
                    Task{
                        do {
                            let result=try await Updates.latest(slug)
                            release=result.1;message=result.0
                        } catch {failure=error.localizedDescription}
                    }
                }.disabled(!Updates.valid(repo))
            }
            HStack{
                Toggle(L("启动时自动检查","Check at launch"),isOn:$auto)
                Spacer()
                if let release {Button(L("查看发布页面","View release")){NSWorkspace.shared.open(release)}}
                Button(L("保存设置","Save settings")){
                    var options=m.settings;options.releaseRepo=repo;options.automaticUpdates=auto
                    m.configure(nil,pause:m.paused,options:options)
                }.disabled(auto && !Updates.valid(repo))
            }
            }
            Button(L("卸载与保留数据…","Uninstall and keep history…")){removal=true}
                .sheet(isPresented:$removal) {
                    VStack(alignment:.leading,spacing:16){
                        Text(L("移除 Rewind","Remove Rewind")).font(.title2.bold())
                        Text(L("1. 在每个已连接项目的接入设置中解除 Hook。","1. Disconnect hooks in each connected project."))
                        Text(checkLaunch ? L("2. 返回上一页，关闭登录时启动。","2. Go back and disable Start at login."):L("2. 登录启动已关闭。","2. Login launch is off."))
                        Text(L("3. 退出应用后备份以下目录，或提前导出独立归档。","3. Quit before copying this vault or export archives first."))
                        Text(m.vault.home.path).textSelection(.enabled).font(.callout).foregroundStyle(.secondary)
                        Text(L("4. 只移除 Rewind.app。保留数据目录和试用副本，日后可重新打开。","4. Remove only Rewind.app. Keep the data folder and trial copies for later."))
                        HStack {
                            Button(L("显示快照库","Show vault")){NSWorkspace.shared.activateFileViewerSelecting([m.vault.home])}
                            Spacer()
                            Button(L("返回","Back")){removal=false}.keyboardShortcut(.cancelAction)
                        }
                    }.padding(24).frame(width:462)
                }
            Spacer()
        }.padding(25)
    }
    func confirm(_ action:Decision){
        let v=m.vault,b=book,f=m.path,file=output,folder=destination
        switch action {
        case .eraseFile,.erasePrompt:
            let task=version?.turn?.id
            m.maintenanceBusy=true
            job({try v.redact(b.root,file:action == .eraseFile ? f:nil,turn:action == .erasePrompt ? task:nil)}){result in
                m.settings=(try? v.settings()) ?? m.settings;m.load(result,initial:true);m.area=nil
            }
        case .migrate:
            if let folder {
                job({try v.moveCopy(to:folder);try Paths.setDestination(folder)}){_ in message=L("迁移已校验，请重启并重新配置 Hook","Copy verified. Restart and reconfigure hooks.")}
            }
        case .worktree:if let folder {restore(folder,false,true)}
        case .link:if let folder {job({try v.linkHistory(b,to:folder)}){_ in go(folder.path)}}
        case .trash:
            guard let file,let identity,identity==identifier(file),!linked,file.lastPathComponent.hasPrefix("Rewind-"),file.path==file.resolvingSymlinksInPath().path else {return}
            do {try fm.trashItem(at:file,resultingItemURL:nil);output=nil;message="";refresh()} catch {failure=error.localizedDescription}
        case .run:
            guard let file,let identity,identity==identifier(file),file.exists,file.path==file.resolvingSymlinksInPath().path else {return}
            do {
                let script=file.child(".trial-"+UUID().uuidString+".command")
                let content="#!/bin/zsh\ncd -P -- \"$(dirname \"$0\")\" || exit 1\n"+command+"\n"
                try Data(content.utf8).write(to:script,options:.withoutOverwriting)
                try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:script.path)
                launch(script,"com.apple.Terminal")
            } catch {failure=error.localizedDescription}
        }
    }
    func details(_ action:Decision)->String {
        switch action {
        case .eraseFile:return m.path+"\n"+L("此文件将从本项目的历史、旧索引和恢复备份中移除。升级和导出副本保留。此操作不可撤销。","Remove this file from history, legacy indexes and recovery records. Upgrade copies and exports remain. This cannot be undone.")
        case .erasePrompt:return L("本地历史内的原指令将永久删除。升级副本可能仍包含指令。","Erase this prompt from history. Upgrade copies may retain it.")
        case .run:return (output?.path ?? "")+"\n"+command+"\n"+L("命令以当前用户权限运行，可能修改其他文件。","Runs with your privileges and may modify other files.")
        case .trash:return output?.path ?? ""
        case .worktree:return (destination?.path ?? "")+"\n"+L("修改 Git 工作树登记，不执行 checkout。只写入已记录文本，未覆盖文件会显示为缺失。","Registers a worktree without checkout. Unrecorded files will appear missing.")
        default:return destination?.path ?? ""
        }
    }
    var body:some View {
        VStack(spacing:0){
            HStack{
                Picker("",selection:$area){ForEach(Area.allCases){a in Text(a.label).tag(a)}}.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                if loading {ProgressView().controlSize(.small)}
                Button(tr("关闭")){m.area=nil}.keyboardShortcut(.cancelAction)
            }.padding(16)
            Divider()
            Group {
                switch area {
                case .projects:projects
                case .rescue:rescue
                case .trial:trial
                case .git:git
                case .privacy:privacy
                case .updates:updates
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            if !failure.isEmpty || !message.isEmpty {Text(failure.isEmpty ? message:failure).foregroundStyle(failure.isEmpty ? Color.secondary:.orange).lineLimit(3).padding(10).textSelection(.enabled)}
        }.frame(width:846,height:510).background(paper).disabled(loading || m.busy)
        .interactiveDismissDisabled(loading)
        .onAppear{frozen=m.book;if page==m.index {refresh()} else {page=m.index}}
        .onChange(of:area){_,_ in output=nil;secret="";hiddenOnly=false;refresh()}
        .onChange(of:page){_,_ in output=nil;refresh()}
        .alert(L("导出全部历史文本？","Export all saved text history?"),isPresented:$archiveConfirm){
            Button(tr("取消"),role:.cancel){}
            Button(L("导出归档","Export archive")){writeArchive()}
        } message:{Text(L("归档不加密，可能含历史密钥。保存在可信位置。归档省略指令和原始项目绝对路径。","Unencrypted. Historical text may include secrets. Save privately. Prompts and the original root path are omitted."))}
        .alert(item:$decision){d in Alert(title:Text(d.title),message:Text(details(d)),primaryButton:.default(Text(L("确认","Confirm"))){confirm(d)},secondaryButton:.cancel())}
    }
}
enum Updates {
    static func valid(_ slug:String)->Bool {slug.range(of:"^[a-zA-Z0-9_-]+/[a-zA-Z0-9_-][a-zA-Z0-9_.-]*$",options:.regularExpression) != nil}
    static func latest(_ slug:String) async throws->(String,URL) {
        struct Tag:Decodable {let tag_name:String}
        guard valid(slug),let url=URL(string:"https://api.github.com/repos/"+slug+"/releases/latest"),let page=URL(string:"https://github.com/"+slug+"/releases/latest") else {throw Problem("Invalid repository")}
        let (data,response)=try await URLSession(configuration:.ephemeral).data(from:url)
        guard (response as? HTTPURLResponse)?.statusCode==200 else {throw Problem(L("未找到正式版本","No stable release found"))}
        let tag=try JSONDecoder().decode(Tag.self,from:data).tag_name
        let newer=String(tag.drop(while:{$0=="v"})).compare(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.2.0",options:.numeric) == .orderedDescending
        return ((newer ? L("发现新版 ","Update available "):L("最新发布 ","Latest release "))+tag,page)
    }
}
