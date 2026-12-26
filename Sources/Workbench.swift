import SwiftUI
import AppKit

struct Workbench:View {
    @ObservedObject var m:Studio
    @State var tab:Panel
    @State var search=""
    @State var regex=false
    @State var functions=false
    @State var source=""
    @State var pathFilter=""
    @State var maxHits=100
    @State var live:Book?
    @State var grouped=false
    @State var hits=[Finding]()
    @State var backups=[Recovery]()
    @State var reviewed:Recovery?
    @State var stats=Storage()
    @State var pair:Proposal?
    @State var path=""
    @State var diff=Comparison()
    @State var loading=false
    @State var failure=""
    @State var confirmErase=false
    @State var confirmTrim=false
    @State var reclaim=""
    @State var folderNotice=""
    @State var days=0
    @State var budget=0
    @State var ticket=UUID()
    @State var filter=""
    @State var searched=false
    @State var detail=false
    var loadingView:some View {ProgressView().controlSize(.small)}
    var names:[String] {
        guard let p=pair else {return []}
        return changed(p.baseline,p.endpoint)
    }
    func run<T>(_ action:@escaping ()throws->T,_ next:@escaping (T)->Void){
        let token=UUID()
        ticket=token;failure="";loading=true
        let executor = tab == .search ? m.searchQueue:m.worker
        executor.async {
            let result=Result{try action()}
            DispatchQueue.main.async {
                guard ticket==token else {return}
                loading=false
                m.maintenanceBusy=false
                switch result {
                case .success(let value):next(value)
                case .failure(let error):failure=tr(error.localizedDescription)
                }
            }
        }
    }
    func read(_ name:String,_ plan:Proposal) {
        let v=m.vault
        path=name;diff=Comparison()
        run({try v.compare(plan.baseline[name],plan.endpoint[name])}){diff=$0}
    }
    func reload(){
        let b=m.book,v=m.vault,a=m.rangeStart,z=m.rangeEnd
        reviewed=nil;pair=nil;path="";hits=[];searched=false;failure=""
        switch tab {
        case .compare:
            run({try v.interval(b,a,z==b.frames.count ? nil:z)}){p in
                pair=p
                if let name=names.first {read(name,p)}
            }
        case .search:
            guard !search.isEmpty else {ticket=UUID();loading=false;return}
            let query=search,expression=regex,blocks=functions,client=source,filter=pathFilter,limit=maxHits
            run({
                let engine=History(v.home)
                var snapshots=b
                if z==b.frames.count {
                    let files=try engine.scan(b.root,full:true).0
                    snapshots.frames.append(Frame(id:"live",date:Date(),title:L("工作目录","Working tree"),files:files,touched:changed(b.frames.last?.files ?? [:],files),skipped:0,kind:"Live"))
                }
                let results=try engine.search(snapshots,query,a...z,regex:expression,functions:blocks,source:client,pathFilter:filter,limit:limit)
                return (snapshots,results)
            }){live=$0.0;hits=$0.1;searched=true}
        case .backups:run({try v.archives(b.root)}){backups=$0}
        case .storage:
            days=m.settings.retentionDays ?? 0;budget=m.settings.budgetMiB ?? 0
            run({try v.storage(b)}){stats=$0}
        }
    }
    func send(_ plan:Proposal) {m.queued=plan;m.panel=nil}
    func exportPatch(_ p:Proposal) {
        let dialog=NSSavePanel()
        dialog.nameFieldStringValue="Rewind-\(m.rangeStart+1)-\(m.rangeEnd+1).patch"
        guard dialog.runModal() == .OK,let url=dialog.url else {return}
        let vault=m.vault
        run({
            let paths=changed(p.baseline,p.endpoint)
            try reviewExport(vault,Set(paths.compactMap{p.baseline[$0]}+paths.compactMap{p.endpoint[$0]}))
            try vault.gitPatch(p.root,p.baseline,p.endpoint).write(to:url,options:.atomic)
        }){NSWorkspace.shared.activateFileViewerSelecting([url])}
    }
    func select(_ i:Int,_ name:String) {
        m.panel=nil;m.pick(i)
        if m.frame?.touched.contains(name)==true {m.read(name)}
    }
    func rangeControl(_ start:Bool)->some View {
        let current=start ? m.rangeStart:m.rangeEnd
        return HStack(spacing:6) {
            Text(start ? "A":"B").foregroundStyle(Color.accentColor).fontWeight(.semibold)
            Stepper("",value:Binding(get:{current+1},set:{n in
                if start {m.rangeStart=n-1} else {m.rangeEnd=n-1}
                reload()
            }),in:start ? 1...max(1,m.rangeEnd) : (m.rangeStart+2)...(m.frames.count+1)).labelsHidden()
            Menu {
                if !start {Button(L("工作目录","Working tree")){m.rangeEnd=m.frames.count;reload()}}
                ForEach(Array(m.frames.indices.filter{i in (start ? i<m.rangeEnd:i>m.rangeStart) && (abs(i-current)<=25 || i==0 || i==m.frames.count-1 || m.frames[i].starred==true)}.reversed()),id:\.self){i in
                    Button("#\(i+1) · "+m.frames[i].displayTitle) {
                        if start {m.rangeStart=i} else {m.rangeEnd=i}
                        reload()
                    }
                }
            } label:{
                Text(current==m.frames.count ? L("工作目录","Working tree"):"#\(current+1) · "+(m.frames.indices.contains(current) ? m.frames[current].displayTitle:"")).lineLimit(1)
            }.menuStyle(.borderlessButton)
        }.frame(maxWidth:.infinity)
    }
    @State var folded=Set<String>()
    var groups:[String:[String]] {Dictionary(grouping:names,by:{($0 as NSString).deletingLastPathComponent})}
    var comparison:some View {
        HStack(spacing:0) {
            ScrollView {
                LazyVStack(alignment:.leading,spacing:3) {
                    let folders=groups
                    ForEach(folders.keys.sorted(),id:\.self){folder in
                        if !folder.isEmpty {
                            Button {
                                if folded.contains(folder){folded.remove(folder)} else {folded.insert(folder)}
                            } label:{
                                Label(folder,systemImage:folded.contains(folder) ? "folder":"folder.fill").lineLimit(1).truncationMode(.middle)
                            }.buttonStyle(.plain).foregroundStyle(.secondary).padding(6).help(folder)
                        }
                        if !folded.contains(folder) {
                    ForEach(folders[folder] ?? [],id:\.self){f in
                        Button {if let pair {read(f,pair)}} label:{
                            HStack(spacing:8) {
                                let add=pair?.baseline[f]==nil,remove=pair?.endpoint[f]==nil
                                Image(systemName:add ? "plus":remove ? "minus":"doc.text")
                                    .foregroundStyle(add ? Color.green:remove ? .red:.secondary)
                                Text((f as NSString).lastPathComponent).lineLimit(2).truncationMode(.middle)
                                Spacer()
                            }.padding(9).background(path==f ? Color.accentColor.opacity(0.12):.clear,in:RoundedRectangle(cornerRadius:7)).contentShape(Rectangle())
                        }.buttonStyle(.plain).help(f)
                    }
                        }
                    }
                }.padding(9)
            }.frame(width:190)
            Divider()
            if path.isEmpty {Text(loading ? "":L("区间内没有文件变化","No changes in this range")).frame(maxWidth:.infinity,maxHeight:.infinity)}
            else {ParallelChanges(value:diff).id(path)}
        }
    }
    var results:some View {
        VStack(spacing:10){
            HStack {
                TextField(L("输入变量、函数或代码片段","Search a symbol or code fragment"),text:$search).textFieldStyle(.roundedBorder).onSubmit{reload()}
                Button(L("查找","Find")){reload()}.disabled(search.isEmpty)
            }
            HStack {
                Toggle(L("正则","Regex"),isOn:$regex).disabled(functions)
                Toggle(L("函数体","Function"),isOn:$functions).disabled(regex).help(L("按名称查找常见函数定义及函数体的变化","Find edits inside common named function declarations"))
                Toggle(L("按文件分组","Group by file"),isOn:$grouped)
                TextField(L("路径或扩展名","Path or extension"),text:$pathFilter).textFieldStyle(.roundedBorder).onSubmit{reload()}
                Picker("",selection:$source){
                    Text(L("全部来源","All sources")).tag("")
                    Text("Codex").tag("Codex");Text("Cursor").tag("Cursor")
                }.labelsHidden().frame(width:128)
                if searched {Text(L("\(hits.count) 处变化","\(hits.count) changes")).foregroundStyle(.secondary)}
                if hits.count==maxHits {Button(L("更多","More")){maxHits+=100;reload()}}
            }.onChange(of:source){_,_ in reload()}.onChange(of:functions){_,_ in reload()}.onChange(of:regex){_,_ in reload()}
            if hits.isEmpty {
                Text(searched ? L("没有匹配的变更","No matching changes"):L("在所选快照内查找新增、修改和删除的代码。首次查询会建立本地索引。","Find additions, edits and removals. The first query builds a local index.")).foregroundStyle(.secondary)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:6) {
                        ForEach(grouped ? hits.sorted{$0.path==$1.path ? $0.frame>$1.frame:$0.path<$1.path}:hits){item in
                            if let saved=live,saved.frames.indices.contains(item.frame){
                            let frame=saved.frames[item.frame]
                            Button {
                                if frame.id=="live" {m.rangeStart=max(0,saved.frames.count-2);m.rangeEnd=m.frames.count;tab = .compare}
                                else if let index=m.frames.firstIndex(where:{$0.id==frame.id}) {select(index,item.path)}
                            } label:{
                                VStack(alignment:.leading,spacing:7) {
                                    HStack {
                                        Text(frame.displayTitle).fontWeight(.medium).lineLimit(1)
                                        Text(frame.turn?.clientName ?? tr(frame.kind)).foregroundStyle(.secondary)
                                        Spacer()
                                        Text((item.oldPath.map{$0+" → "} ?? "")+item.path).lineLimit(1).foregroundStyle(.secondary)
                                        Text(frame.date.formatted(.dateTime.year().month().day().hour().minute().locale(Language.locale))).foregroundStyle(.secondary)
                                        Image(systemName:"chevron.right").foregroundStyle(.tertiary)
                                    }
                                    Text(verbatim:"− "+item.before).font(mono).foregroundStyle(.red)
                                    Text(verbatim:"+ "+item.after).font(mono).foregroundStyle(.green)
                                }.padding(12).frame(maxWidth:.infinity,alignment:.leading).background(canvas,in:RoundedRectangle(cornerRadius:10)).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }.padding(16)
    }
    func backupExport(_ r:Recovery,_ f:String?=nil) {
        let v=m.vault,b=m.book
        run({
            let copy=try v.backupCopy(b,r,f)
            try reviewExport(v,Set(copy.result.values))
            return try v.export(copy,b)
        }){NSWorkspace.shared.open($0)}
    }
    func diagnosticFile(){
        let dialog=NSSavePanel()
        dialog.nameFieldStringValue="Rewind-report.txt"
        if dialog.runModal() == .OK,let file=dialog.url {
            do {try Data(stats.summary.utf8).write(to:file,options:.atomic)}
            catch {failure=error.localizedDescription}
        }
    }
    var records:some View {
        VStack(spacing:0){
        if let reviewed {
            HStack {
                Button(L("返回恢复历史","Back to backups")){self.reviewed=nil;pair=nil;path=""}
                Text(tr(reviewed.reason ?? "恢复备份")).fontWeight(.medium)
                Spacer()
                Text(L("写入前 → 计划写入内容","Before → planned write")).foregroundStyle(.secondary)
            }.padding(10)
            comparison
        } else {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:12) {
                Text(L("打开备份可选择文件、核对后续编辑，并导出副本或恢复。","Open a backup to select files, review later edits, export or restore.")).foregroundStyle(.secondary)
                ForEach(backups,id:\.id){r in
                    HStack {
                        Image(systemName:"clock.arrow.circlepath").foregroundStyle(Color.accentColor)
                        VStack(alignment:.leading,spacing:4) {
                            Text(r.date.formatted(.dateTime.year().month().day().hour().minute().second().locale(Language.locale))+"   ·   "+Language.fileCount(r.paths.count))
                            if let reason=r.reason {Text(tr(reason)).fontWeight(.medium)}
                            if r.pending {Text(r.failure ?? L("操作未完成，请核对最近备份","Incomplete operation. Check latest backup.")).foregroundStyle(.orange).lineLimit(2)}
                            Text(r.paths.joined(separator:" · ")).lineLimit(1).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(L("查看差异","View diff")){
                            let v=m.vault,b=m.book
                            run({
                                let rules=try CaptureRules(b.root,v.settings())
                                var p=Proposal(current:[:],result:[:],conflicts:[],name:"",diffs:[:])
                                p.baseline=r.before.filter{rules.permitsExport($0.key)}
                                p.endpoint=r.after.filter{rules.permitsExport($0.key)}
                                return p
                            }){p in
                                reviewed=r;pair=p
                                if let first=names.first {read(first,p)}
                            }
                        }
                        Menu(L("提取","Extract")) {
                            Button(L("导出全部备份文件","Export all saved files")){backupExport(r)}
                            Divider()
                            ForEach(r.before.keys.sorted(),id:\.self){f in Button(f){backupExport(r,f)}}
                        }.fixedSize().disabled(r.before.isEmpty)
                        Button(L("检查备份","Review backup")){
                            let v=m.vault,b=m.book
                            run({try v.historical(b,r)},send)
                        }.disabled(r.pending)
                    }.padding(12).background(canvas,in:RoundedRectangle(cornerRadius:10))
                }
                if backups.isEmpty {Text(L("暂无恢复操作","No recovery operations")).foregroundStyle(.secondary)}
            }.padding(18)
        }
        }
        }
    }
    func maintenance(_ erase:Bool) {
        let v=m.vault,root=m.book.root
        m.maintenanceBusy=true
        var options=m.settings
        options.retentionDays=days;options.budgetMiB=budget
        if erase {options.folders=Set(options.folders+[root]).sorted()}
        run({
            let current=try v.book(URL(fileURLWithPath:root))
            guard current.recording==nil,!current.frames.contains(where:{$0.turn?.state=="记录中"}) else {throw Problem("请先结束正在记录的任务。")}
            try v.saveSettings(options)
            if erase {
                try v.erase(root)
                return try v.sample()
            }
            return try v.compact(current,days:options.retentionDays ?? 0,budget:options.budgetMiB ?? 0)
        }){book in
            m.settings=options;m.load(book,initial:true);m.anchor=nil
            if erase {m.recent.removeAll{$0==root};m.panel=nil;m.configure(nil,pause:m.paused,options:options)}
            else {reload()}
        }
    }
    var storage:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                HStack {
                    Text(L("快照库","Vault")).font(.headline)
                    Text(Storage.size(stats.total)).monospacedDigit()
                    Spacer()
                    Button(L("导出匿名诊断","Save safe report")){diagnosticFile()}
                    Button(L("复制匿名诊断","Copy safe report")){
                        NSPasteboard.general.clearContents();NSPasteboard.general.setString(stats.summary,forType:.string)
                    }
                    Button(L("选择存储位置…","Change vault…")){
                        let dialog=NSOpenPanel()
                        dialog.canChooseFiles=false;dialog.canChooseDirectories=true
                        dialog.message=L("下次启动将使用所选目录内的 Rewind Data/Vault。历史不会移动，请重新配置 Hook。","Use Rewind Data/Vault inside this folder next launch. History stays in place. Reconfigure hooks.")
                        if dialog.runModal() == .OK,let folder=dialog.url {
                            do {
                                let next=folder.resolvingSymlinksInPath().child("Rewind Data/Vault")
                                try Paths.setDestination(next)
                                folderNotice=L("重启后使用 ","Restart to use ")+next.path
                            } catch {failure=error.localizedDescription}
                        }
                    }.disabled(ProcessInfo.processInfo.environment["REWIND_HOME"] != nil)
                    Button(L("在访达中打开","Show in Finder")){NSWorkspace.shared.open(m.vault.home)}
                }
                GeometryReader {geo in
                    HStack(spacing:0) {
                        ForEach(Array([stats.objects,stats.index,stats.backups].enumerated()),id:\.offset){i,n in
                            [Color.accentColor,.teal,.orange][i].frame(width:geo.size.width*CGFloat(n)/CGFloat(max(1,stats.total)))
                        }
                    }.clipShape(Capsule())
                }.frame(height:9)
                HStack(spacing:20){
                    Text(L("内容 ","Objects ")+Storage.size(stats.objects)).foregroundStyle(Color.accentColor)
                    Text(L("索引 ","Index ")+Storage.size(stats.index)).foregroundStyle(.teal)
                    Text(L("备份 ","Backups ")+Storage.size(stats.backups)).foregroundStyle(.orange)
                }
                if !folderNotice.isEmpty {Text(folderNotice).foregroundStyle(.secondary)}
                Text(m.vault.home.path).foregroundStyle(.secondary).textSelection(.enabled)
                Divider()
                HStack {
                    Picker(L("自动快照保留","Auto history"),selection:$days){
                        Text(L("不限","Unlimited")).tag(0)
                        ForEach([7,30,90],id:\.self){d in Text(L("\(d) 天","\(d) days")).tag(d)}
                    }
                    Picker(L("项目软上限","Soft budget"),selection:$budget){
                        Text(L("不限","Unlimited")).tag(0)
                        ForEach([256,512,1024,4096],id:\.self){n in Text("\(n) MiB").tag(n)}
                    }
                    Button(L("保存并整理","Save & compact")){
                        let v=m.vault,b=m.book,d=days,cap=budget
                        run({
                            let after=try v.compact(b,days:d,budget:cap,dryRun:true)
                            let lost=b.frames.count-after.frames.count
                            func references(_ book:Book)->Set<String> {
                                var keys=Set<String>()
                                for f in book.frames {
                                    for path in f.touched {if let k=f.key(path){keys.insert(k)}}
                                }
                                return keys
                            }
                            var bytes:Int64=0
                            for key in references(b).subtracting(references(after)){
                                bytes+=Int64(try v.object(key).resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0)
                            }
                            return L("预计删除 \(lost) 帧 · 候选内容 ","\(lost) snapshots · Candidate data ")+Storage.size(bytes)
                        }){reclaim=$0;confirmTrim=true}
                    }
                }
                Text(L("策略适用于本库。仅清理普通自动帧，保留书签、任务边界和手动快照。","Vault-wide policy. Only ordinary automatic snapshots expire. Bookmarks, task boundaries and manual saves are retained.")).foregroundStyle(.secondary)
                Divider()
                DisclosureGroup(isExpanded:$detail){
                    TextField(L("筛选记录文件","Filter tracked paths"),text:$filter)
                    LazyVStack(alignment:.leading) {
                        ForEach(stats.files.filter{filter.isEmpty || $0.localizedCaseInsensitiveContains(filter)},id:\.self){f in
                            Text((stats.risks.contains(f) ? "⚠︎  ":"")+f).textSelection(.enabled).font(mono)
                        }
                    }
                } label:{
                    Text(L("最新快照 · \(stats.files.count) 个文件 · \(stats.risks.count) 个疑似敏感文件","Latest · \(stats.files.count) files · \(stats.risks.count) possible sensitive files"))
                }
                DisclosureGroup(L("本次跳过的路径 · ","Skipped paths · ")+String(stats.excluded.count)) {
                    Text(L("不展开隐藏项和已跳过的文件夹。","Hidden items and contents of skipped folders are omitted.")).foregroundStyle(.secondary)
                    LazyVStack(alignment:.leading) {
                        ForEach(stats.excluded,id:\.self){f in Text(f).textSelection(.enabled).font(mono)}
                    }
                }
                Button(L("删除本项目历史并停止记录…","Erase project history and exclude…"),role:.destructive){confirmErase=true}.disabled(m.isDemo)
            }.padding(20)
        }.alert(L("应用保留策略？","Apply retention policy?"),isPresented:$confirmTrim){
            Button(tr("取消"),role:.cancel){}
            Button(L("保存并整理","Save & compact"),role:.destructive){maintenance(false)}
        } message:{Text(reclaim+"\n"+L("过期的自动快照和无引用内容将永久删除。其他项目在选中后按相同策略整理。","Expired auto snapshots and unused content will be permanently removed. Other projects use this policy when selected."))}
        .alert(L("永久删除项目的历史和恢复备份？","Permanently erase this project's history and backups?"),isPresented:$confirmErase){
            Button(tr("取消"),role:.cancel){}
            Button(L("永久删除","Erase"),role:.destructive){maintenance(true)}
        } message:{Text(m.book.root+"\n"+L("源码、升级备份、试用目录及导出副本保留。已安装的 Hook 需另行解除。","Originals, upgrade copies, trials and exports remain. Disconnect installed hooks separately."))}
    }
    var body:some View {
        VStack(spacing:0){
            HStack {
                Text(m.project).font(.headline).lineLimit(1)
                Spacer()
                Picker("",selection:$tab){ForEach(Panel.allCases){p in Text(p.title).tag(p)}}.pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                if loading {loadingView}
                Button(tr("关闭")){m.panel=nil}.keyboardShortcut(.cancelAction)
            }.padding(16)
            Divider()
            if tab == .compare || tab == .search {
                HStack(spacing:16){
                    rangeControl(true)
                    Image(systemName:"arrow.right").foregroundStyle(.secondary)
                    rangeControl(false)
                }.padding(.horizontal,18).frame(height:44)
                Divider()
            }
            switch tab {
            case .compare:comparison
            case .search:results
            case .backups:records
            case .storage:storage
            }
            if !failure.isEmpty {Text(failure).foregroundStyle(.orange).lineLimit(2).padding(8)}
            if tab == .compare {
                Divider()
                HStack {
                    Text(Language.fileCount(names.count)).foregroundStyle(.secondary)
                    if let pair {
                        let removed=names.filter{pair.endpoint[$0]==nil}.count
                        if removed>0 {Text(L("删除 \(removed)","\(removed) deleted")).foregroundStyle(.orange)}
                        if !pair.later.isEmpty {Text(L("后续编辑 \(pair.later.count)","\(pair.later.count) edited later")).foregroundStyle(.secondary)}
                    }
                    Spacer()
                    Button(L("导出 Git 补丁","Export Git patch")){if let pair {exportPatch(pair)}}.disabled(names.isEmpty)
                    Button(L("选择性撤销…","Review undo…")){if let pair {send(pair)}}.buttonStyle(.borderedProminent).disabled(pair?.paths.isEmpty != false)
                }.padding(14)
            }
        }.frame(width:848,height:508).background(paper).disabled(m.maintenanceBusy)
        .onChange(of:m.frames.count){old,new in if m.rangeEnd==old {m.rangeEnd=new}}
        .onChange(of:tab,initial:true){_,_ in reload()}.interactiveDismissDisabled(loading)
    }
}
