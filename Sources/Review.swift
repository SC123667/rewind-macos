import SwiftUI
import AppKit

struct OriginView:View {
    @ObservedObject var m:Studio
    var body:some View {
        VStack(spacing:0) {
            HStack {
                Text(L("按快照推断，任务期间可能包含手改。问号表示重叠、延迟或历史不足。","Inferred from snapshots. Tasks may include manual edits. ? marks uncertain history."))
                Spacer()
            }.font(.callout).foregroundStyle(.secondary).padding(12).background(paper)
            Divider()
            ScrollView {
                LazyVStack(spacing:0) {
                    ForEach(m.attribution) { line in
                        HStack(alignment:.firstTextBaseline,spacing:10) {
                            if let i=line.frame,m.frames.indices.contains(i) {
                                let f=m.frames[i]
                                Button {let path=m.path;m.pick(i);if f.touched.contains(path) {m.read(path)}} label:{
                                    HStack(spacing:4) {
                                        if line.uncertain {Image(systemName:"questionmark.circle")}
                                        Text(f.turn?.clientName ?? tr(f.kind)).fontWeight(.medium)
                                        Text(f.displayTitle).lineLimit(1).truncationMode(.tail)
                                    }.frame(maxWidth:.infinity,alignment:.leading)
                                }.buttonStyle(.plain).foregroundStyle(f.turn==nil ? Color.secondary:.accentColor)
                                .frame(width:192).help(f.date.formatted()+" · "+f.displayTitle)
                            } else {Text(L("更早的记录 ?","Earlier history ?")).frame(width:192,alignment:.leading)}
                            Text("\(line.id)").frame(width:36,alignment:.trailing).foregroundStyle(.secondary).monospacedDigit()
                            Text(verbatim:line.text.isEmpty ? " ":line.text).font(mono).textSelection(.enabled)
                            Spacer(minLength:0)
                        }.padding(.vertical,6).padding(.horizontal,14)
                        .background(line.frame==m.index ? Color.accentColor.opacity(0.075):.clear)
                    }
                }
            }.overlay {if m.attribution.isEmpty {ProgressView().controlSize(.small)}}
        }
    }
}

struct HealthPane:View {
    @State private var progress=false
    @State private var confirm=false
    @State private var result=""
    func testRecovery(){
        let b=m.book,v=History(m.vault.home)
        progress=true;result=""
        DispatchQueue.global(qos:.utility).async {
            let answer=Result{try v.drill(b)}
            DispatchQueue.main.async {
                progress=false
                switch answer {
                case .success(let n):result=L("演练通过 · 已核对 ","Verified in a fresh recovery · ")+Language.fileCount(n)
                case .failure(let error):result=error.localizedDescription
                }
            }
        }
    }
    @ObservedObject var m:Studio
    func row(_ title:String,_ status:String,_ warn:Bool=false)->some View {
        HStack(alignment:.firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength:14)
            if warn {Image(systemName:"exclamationmark.triangle").foregroundStyle(.orange)}
            Text(status).multilineTextAlignment(.trailing).textSelection(.enabled)
        }.padding(.vertical,4)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(L("项目保护中心","Project protection")).font(.title3.weight(.semibold))
                Spacer()
                Text(m.project).lineLimit(1).foregroundStyle(.secondary)
                Tool("arrow.clockwise",L("重新检查","Check again")){m.inspect()}.disabled(m.report==nil)
            }
            Divider()
            if let r=m.report {
                ScrollView {
                    VStack(alignment:.leading,spacing:4) {
                        row(L("录制状态","Recording"),m.paused ? L("已暂停","Paused"):m.excluded ? L("已排除","Excluded"):tr(m.status),m.paused || m.excluded)
                        row(L("最新快照","Latest snapshot"),m.frames.last?.date.formatted() ?? "—")
                        row(L("快照容量","History"),"\(m.frames.count)")
                        row(L("文件覆盖","Coverage"),L("记录 \(m.frames.last?.files.count ?? 0) · 跳过 \(m.frames.last?.skipped ?? 0) 项","\(m.frames.last?.files.count ?? 0) tracked · \(m.frames.last?.skipped ?? 0) skipped"))
                        row(L("最新快照校验","Latest snapshot integrity"),L("\(r.verified) 个对象正常 · \(r.broken) 个异常","\(r.verified) verified · \(r.broken) damaged"),r.broken>0)
                        if r.broken>0 {Text(L("请保留原项目并从其他备份核对损坏的内容。","Keep your project intact and check other backups.")).foregroundStyle(.orange)}
                        if let n=r.changedCount {row(L("尚未记录的变化","Unrecorded changes"),"\(n)",n>0)}
                        if let issue=r.issue {Text(tr(issue)).foregroundStyle(.orange).textSelection(.enabled)}
                        Divider().padding(.vertical,4)
                        row("SQLite",r.sqliteOK ? L("完整性检查通过","Integrity checked"):L("需要检查","Check required"),!r.sqliteOK)
                        row(L("已中断任务","Interrupted tasks"),String(r.interrupted),r.interrupted>0)
                        if let free=r.free {row(L("卷可用空间","Volume available"),Storage.size(free),free<536870912)}
                        row(L("升级副本 · 同一快照库","Upgrade copies · same vault"),String(r.upgradeCopies))
                        if r.upgradeCopies>0 {Button(L("在访达查看升级副本","Reveal upgrade copies")){NSWorkspace.shared.open(m.vault.home.child(".Upgrades"))}}
                        if !m.incident.isEmpty {Text(m.incident).foregroundStyle(.orange)}
                        row(L("文件监听","File monitor"),m.watcher.active ? "FSEvents":L("定期扫描","Polling"))
                        row("Codex",tr(m.desktopStatus))
                        if m.desktopEnabled && r.missingLogs {
                            Text(L("无法读取会话目录，请在「任务」中重新选择。","Sessions unavailable. Choose a directory in Tasks.")).foregroundStyle(.orange)
                        }
                        row("Hook",m.hooksActive ? tr(m.linkStatus):L("未启用","Off"))
                        row(L("快照目录","Vault"),r.writable ? L("可写","Writable"):L("不可写","Read only"),!r.writable)
                        Text(m.vault.home.path).font(.caption).textSelection(.enabled).foregroundStyle(.secondary)
                        if let b=r.backup {
                            row(L("最近备份","Latest backup"),b.pending ? L("写入中断，请恢复","Interrupted · restore required"):b.date.formatted(),b.pending)
                            Button(L("查看备份目录","Show backups")){NSWorkspace.shared.open(m.vault.recoveryFolder(m.book.root))}
                        }
                    }.padding(.trailing,6)
                }
            } else {ProgressView().frame(maxWidth:.infinity,maxHeight:.infinity)}
            Divider()
            HStack {
                Button(L("恢复演练…","Test restore…")){confirm=true}.disabled(progress || m.frames.isEmpty)
                if progress {ProgressView().controlSize(.small)}
                Button(L("归档","Archives")){m.diagnostics=false;DispatchQueue.main.asyncAfter(deadline:.now()+0.25){m.area = .rescue}}
                Picker(L("语言","Language"),selection:Binding(get:{m.language},set:{m.changeLanguage($0)})){
                    ForEach(Language.allCases,id:\.self){item in Text(item.title).tag(item)}
                }.fixedSize()
                Spacer()
                if m.backupAvailable {Button(L("恢复备份…","Restore backup…")){m.diagnostics=false; m.tryRestore(.redo)}}
                Button(L("完成","Done")){m.diagnostics=false}.keyboardShortcut(.defaultAction)
            }
            if !result.isEmpty {Text(result).font(.callout).textSelection(.enabled)}
        }.padding(22).frame(minWidth:540,idealWidth:600,minHeight:510,idealHeight:610).background(paper)
        .interactiveDismissDisabled(progress)
        .alert(L("在临时目录中演练恢复？","Restore into a temporary folder?"),isPresented:$confirm){
            Button(tr("取消"),role:.cancel){}
            Button(L("开始演练","Run drill")){testRecovery()}
        }message:{Text(L("会在快照库内临时导出明文归档，重建历史、核对文件后清理。需要额外磁盘空间。","Temporarily exports plaintext inside the vault, rebuilds history, verifies files and cleans up. Requires extra disk space."))}
    }
}
