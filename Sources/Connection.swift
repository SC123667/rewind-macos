import SwiftUI
import AppKit

struct Connection:View {
    @ObservedObject var m:Studio
    @State var choice=TrackMode.log
    @State var settings=RecorderSettings()
    @State var client:CodingClient? = .codex
    @State var cursor=false
    @State var copied:CodingClient?
    @State var pending:HookEdit?
    @State var issue=""
    func edit(_ source:CodingClient,_ remove:Bool) {
        guard let app=Bundle.main.executableURL else {return}
        do {pending=try m.bridge.edit(m.book.root,app,source,remove:remove)}
        catch {issue=tr(error.localizedDescription)}
    }
    var changed:Bool {
        settings != m.settings || (!m.isDemo && (choice != m.book.mode || cursor != (m.book.cursorEnabled==true)))
    }
    func pickLogs() {
        let panel=NSOpenPanel()
        panel.canChooseFiles=false;panel.canChooseDirectories=true;panel.showsHiddenFiles=true
        panel.prompt=tr("选择会话目录")
        panel.directoryURL=settings.sessions.deletingLastPathComponent()
        if panel.runModal() == .OK,let url=panel.url {settings.sessionsPath=url.path}
    }
    func copyHook() {
        do {
            guard let client, let app=Bundle.main.executableURL else {throw Problem(tr("找不到 Rewind 程序"))}
            let json=try m.bridge.template(executable:app,client:client)
            NSPasteboard.general.clearContents()
            copied=NSPasteboard.general.setString(json,forType:.string) ? client:nil
        } catch {m.error=error.localizedDescription}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text(tr("任务记录")).font(.title2.weight(.semibold))
                Spacer()
                Picker(tr("来源"),selection:$client) {
                    ForEach(CodingClient.allCases,id:\.self){source in Text(source.rawValue).tag(Optional(source))}
                    Text(tr("隐私")).tag(CodingClient?.none)
                }.labelsHidden().pickerStyle(.segmented).frame(width:260)
            }
            if client == .codex {
                HStack {
                    Image(systemName:"macwindow").foregroundStyle(Color.accentColor)
                    Text(tr("Codex 桌面端")).fontWeight(.medium)
                    Spacer()
                    Text(tr(m.desktopStatus)).foregroundStyle(.secondary).lineLimit(2)
                }
                Toggle(tr("自动记录其他项目"),isOn:$settings.discover).toggleStyle(.switch)
                if settings.discover {
                    Toggle(L("新项目先确认再记录","Review new projects before recording"),isOn:Binding(get:{settings.reviewNew != false},set:{settings.reviewNew=$0}))
                }
                Text(L("默认在「项目」中核对新目录。关闭核对会自动记录符合条件的源码。指令需为每个项目单独开启。","Review new folders in Projects. Turning review off captures eligible source automatically. Enable prompts per project."))
                    .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                HStack {
                    Text(tr("会话目录")).foregroundStyle(.secondary)
                    Text(settings.sessions.path).lineLimit(1).truncationMode(.middle).help(settings.sessions.path)
                    Spacer()
                    Button(tr("选择…"),action:pickLogs)
                    if settings.sessionsPath != nil {Button(tr("默认")){settings.sessionsPath=nil}}
                }
                Divider()
                Text(tr("当前项目")).fontWeight(.medium)
                Text(m.book.root).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                Picker(tr("识别方式"),selection:$choice) {
                    ForEach(TrackMode.allCases,id:\.self){mode in Text(mode == .off ? L("关闭","Off"):tr(mode.rawValue)).tag(mode)}
                }.pickerStyle(.segmented).labelsHidden().disabled(m.isDemo)
                Group {
                    if m.isDemo {
                        Text(tr("Aurora 仅展示示例。打开项目后可设置该项目的记录方式。"))
                    } else if choice == .log {
                        Text(tr("只读监听对应目录的新任务。日志可能延迟，起点有差异时会采用此前快照并标记。"))
                    } else if choice == .hook {
                        Text(tr("将复制的三项配置合并到项目的 .codex/hooks.json，并在 Codex 中审核授权。开始和停止时最多等待 10 秒，未收到确认会放行。桌面端仍可通过日志记录，按任务去重。"))
                    } else {
                        Text(tr("停止关联此项目的 Codex 任务。Cursor、普通文件快照和手动记录使用各自的设置。"))
                    }

                }.fixedSize(horizontal:false,vertical:true)
            } else if client == .cursor {
                Toggle(tr("记录当前项目的 Cursor 任务"),isOn:$cursor).toggleStyle(.switch).disabled(m.isDemo)
                Text(m.isDemo ? tr("请先打开一个真实项目。"):m.book.root)
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Divider()
                VStack(alignment:.leading,spacing:12) {
                    Text(tr("连接 Cursor Agent")).fontWeight(.medium)
                    Text(tr("1. 复制下方配置，合并到项目的 .cursor/hooks.json，保留其他已有命令。"))
                    Text(tr("2. 打开上方开关并应用。让 Rewind 保持选中这个项目，在 Cursor 中提交任务。"))
                    Text(tr("3. 任务结束后，在时间轴查看指令和本轮差异。切换项目会中断跟踪。"))
                    Text(tr("仅支持单目录工作区。请选择明确的模型，自动路由或未标明模型的任务会跳过。")).foregroundStyle(.secondary)
                }.fixedSize(horizontal:false,vertical:true)
            } else {
                PrivacyPane(settings:$settings,current:m.isDemo ? nil:m.book.root)
            }
            if let source=client,!m.isDemo {
                HStack {
                    Button(L("配置 Hook…","Set up hook…")){edit(source,false)}
                    Button(L("解除接入…","Disconnect…")){edit(source,true)}
                    Spacer()
                    Text(tr(m.linkStatus)).lineLimit(1).foregroundStyle(.secondary)
                }
                if !issue.isEmpty {Text(issue).foregroundStyle(.orange)}
            }
            Text(settings.allowsPrompt(m.book.root) ? tr("指令和源码在快照目录明文保存。同期手动编辑也可能计入任务差异。"):tr("新任务只记录时间和源码差异，不保存指令。源码快照仍为明文。"))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                if let client {
                    Button(copied==client ? tr("已复制"):tr("复制 ")+client.rawValue+tr(" Hook 配置"),action:copyHook).help(tr("包含此电脑的程序及存储路径，请勿提交到仓库"))
                }
                Spacer()
                Button(tr("关闭")){m.connection=false}.keyboardShortcut(.cancelAction)
                Button(tr("应用")){m.connection=false;m.configure(m.isDemo ? nil:choice,pause:m.paused,options:settings,cursor:m.isDemo ? nil:cursor)}.buttonStyle(.borderedProminent).disabled(!changed)
            }
        }.padding(22).frame(width:510)
        .sheet(item:$pending){edit in
            HookConfirm(edit:edit,m:m){
                if edit.client == .codex {choice=edit.removing ? .off:.hook} else {cursor = !edit.removing}
                m.connection=false
                m.configure(choice,pause:m.paused,options:settings,cursor:cursor)
            }
        }.onAppear{cursor=m.book.cursorEnabled==true;settings=m.settings;choice=m.isDemo ? .log:m.book.mode}
    }
}
struct PromptStrip:View {
    @ObservedObject var m:Studio
    var turn:TurnInfo
    @Environment(\.accessibilityReduceMotion) var reduced
    var body:some View {
        VStack(alignment:.leading,spacing:8){
            Button {
                withAnimation(reduced ? nil:.spring(response:0.26,dampingFraction:1)){m.expanded.toggle()}
            } label:{
                HStack(spacing:8){
                    Image(systemName:"text.quote").foregroundStyle(Color.accentColor)
                    Text(tr("原始指令")).fontWeight(.medium)
                    Text(!m.expanded && !turn.prompt.isEmpty && turn.promptHidden != true && !m.isDemo ? String(turn.prompt.prefix(120)):tr(turn.origin)).foregroundStyle(.secondary).lineLimit(1)
                    if turn.overlap {Label(tr("任务重叠"),systemImage:"exclamationmark.triangle").foregroundStyle(.orange)}
                    Spacer()
                    Text(tr(turn.state)).foregroundStyle(.secondary)
                    Image(systemName:"chevron.right").font(.caption.bold()).rotationEffect(.degrees(m.expanded ? 90:0))
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if m.expanded {
                ScrollView {
                    Text(verbatim:turn.promptHidden==true ? tr("记录此任务时已关闭指令保存。"):turn.prompt.isEmpty ? tr("未捕获有效用户指令"):turn.id=="exampleRefresh" ? L("把预报刷新时间从 180 秒调成 90 秒。","Refresh the forecast every 90 seconds instead of 180."):turn.id=="example" ? L(turn.prompt,"Change the night theme from indigo to mint, switch to black text and set glow to 0.88.\nOnly edit Palette.swift. Keep other settings intact."):turn.prompt)
                        .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).lineSpacing(3)
                }.frame(height:turn.prompt.count<90 && turn.prompt.filter({$0.isNewline}).count<2 ? 48:90)
                Text(tr("按任务时间范围对比，可能包含其他进程或手动编辑。")).font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.horizontal,22).padding(.vertical,7).background(Color.accentColor.opacity(0.035))
    }
}

struct PrivacyPane:View {
    @Binding var settings:RecorderSettings
    let current:String?
    func add(_ paths:[String]) {
        settings.folders=Set(settings.folders+paths).sorted()
    }
    func selectFolders() {
        let panel=NSOpenPanel()
        panel.canChooseDirectories=true;panel.canChooseFiles=false;panel.allowsMultipleSelection=true
        panel.prompt=tr("排除所选文件夹")
        if panel.runModal() == .OK {add(panel.urls.map{$0.standardizedFileURL.resolvingSymlinksInPath().path})}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Toggle(tr("保存任务指令"),isOn:$settings.savesPrompts).toggleStyle(.switch)
            Text(tr("所有项目共用。设置只影响新记录，不删除已有历史。"))
                .foregroundStyle(.secondary)
            Divider()
            HStack {
                Text(tr("排除的文件夹")).fontWeight(.medium)
                Spacer()
                if let current,!settings.excludes(current) {
                    Button(tr("排除当前项目")){add([current])}
                }
                Button(tr("添加…"),action:selectFolders)
            }
            ScrollView {
                if settings.folders.isEmpty {
                    Text(tr("还没有排除的文件夹")).foregroundStyle(.secondary).frame(maxWidth:.infinity).padding(.top,34)
                }
                ForEach(settings.folders,id:\.self){path in
                    HStack {
                        Image(systemName:"folder").foregroundStyle(.secondary)
                        Text(path).lineLimit(1).truncationMode(.middle).help(path)
                        Spacer()
                        Button {settings.folders=settings.folders.filter{$0 != path}} label:{
                            Image(systemName:"minus.circle")
                        }.buttonStyle(.plain).help(tr("移除排除规则"))
                    }.padding(.horizontal,10).padding(.vertical,5)
                }
            }.frame(height:94).background(.quaternary.opacity(0.4),in:RoundedRectangle(cornerRadius:8))
            Text(tr("不再记录所选文件夹及其子目录，恢复副本也会跳过这些文件。项目内可用 .rewindignore 细分规则。"))
                .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }
    }
}

struct Welcome:View {
    @State private var gitMissing=false
    @State private var scenario=0
    @ObservedObject var m:Studio
    func option(_ client:CodingClient?,_ icon:String,_ label:String,_ hint:String)->some View {
        Button {
            m.welcome=false
            DispatchQueue.main.asyncAfter(deadline:.now()+0.25) {
                m.clientChoice=client ?? .codex;m.setupAfterOpen=client != nil
                m.choose()
            }
        } label:{
            HStack(spacing:15){
                Image(systemName:icon).font(.system(size:18)).foregroundStyle(Color.accentColor).frame(width:26)
                VStack(alignment:.leading,spacing:3) {
                    Text(label).fontWeight(.medium)
                    Text(hint).font(.callout).foregroundStyle(.secondary)
                }
                Spacer();Image(systemName:"chevron.right").foregroundStyle(.tertiary)
            }.padding(9).background(canvas,in:RoundedRectangle(cornerRadius:9)).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Text("Rewind for Mac").font(.title.weight(.semibold))
            Text(L("找出改错的一步，在副本中验证撤销。","Find the change. Verify your undo in a copy.")).foregroundStyle(.secondary).padding(.bottom,9)
            if gitMissing {
                Label(L("合并需要 Git，请先安装 Xcode 命令行工具。","Install Xcode Command Line Tools for Git merges."),systemImage:"exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
            }
            Picker(L("一分钟体验","One-minute tour"),selection:$scenario){
                Text(L("验证撤销","Verify undo")).tag(0)
                Text(L("提取修改","Keep edits")).tag(1)
                Text(L("找回文件","Rescue files")).tag(2)
            }.pickerStyle(.segmented).labelsHidden()
            Text([L("恢复靛蓝配色，同时保留新标题。","Restore the indigo palette and keep the new title."),L("只选择配色修改，导出独立补丁。","Choose just the colors and export a patch."),L("从早期快照取出独立文件。","Export a file from an earlier snapshot.")][scenario]).foregroundStyle(.secondary).font(.callout)
            Divider()
            option(.codex,"terminal","Codex",fm.isReadableFile(atPath:m.settings.sessions.path) ? L("已找到会话目录 · 选择项目","Sessions found · Choose a project"):L("选择项目和会话目录","Choose project and sessions folder"))
            option(.cursor,"cursorarrow","Cursor",NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.todesktop.230313mzl4w4u92") != nil ? L("已检测到 Cursor · 配置项目 Hook","Cursor detected · Configure project hooks"):L("选择项目后配置本地 Hook","Choose a folder to set up local hooks"))
            option(nil,"folder",L("打开本地项目","Open local project"),L("记录保存到磁盘的文本。可在任务中关闭关联。","Capture saved text. Task matching can be disabled."))
            Text(L("本机明文存储 · 无需账号 · 只有确认后才会写回项目","Local plaintext · No account · Changes require confirmation")).font(.callout).foregroundStyle(.secondary).padding(.vertical,5)
            HStack {
                Picker("",selection:Binding(get:{m.language},set:{m.changeLanguage($0)})){
                    ForEach(Language.allCases,id:\.self){lang in Text(lang.title).tag(lang)}
                }.labelsHidden().fixedSize()
                Spacer()
                Button(L("体验 Aurora 示例","Try Aurora demo")){m.welcome=false;m.nextLesson=scenario;DispatchQueue.main.asyncAfter(deadline:.now()+0.25){m.switchTo(sample:true)}}.keyboardShortcut(.defaultAction)
            }
        }.padding(26).frame(width:474).background(paper)
        .onAppear {
            let vault=m.vault
            m.worker.async {
                let tools=try? vault.tool("/usr/bin/xcode-select",["-p"])
                let available=tools?.0==0 && fm.isExecutableFile(atPath:"/usr/bin/git")
                DispatchQueue.main.async{gitMissing = !available}
            }
        }
    }
}
struct HookConfirm:View {
    let edit:HookEdit
    @ObservedObject var m:Studio
    let done:()->Void
    @Environment(\.dismiss) var dismiss
    @State var error=""
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            Text(edit.client.rawValue+" · "+(edit.removing ? L("解除接入","Disconnect"):L("接入项目","Connect project"))).font(.title3.bold())
            Text(edit.file.path).font(.callout).textSelection(.enabled)
            Text(L("仅修改当前项目。保留其他条目，原配置备份到快照库。请在客户端审核授权。","Project only. Other entries stay intact. The vault keeps a copy of the old file. Review permissions in your client.")).foregroundStyle(.secondary)
            Text(edit.events.joined(separator:"  ·  ")).font(mono)
            HStack(spacing:10) {
                ForEach(0..<2,id:\.self){i in
                    VStack(alignment:.leading){
                        Text(i==0 ? tr("修改前"):tr("修改后"))
                        ScrollView([.horizontal,.vertical]){
                            Text(verbatim:String(decoding:i==0 ? edit.prior ?? Data():edit.next,as:UTF8.self))
                                .font(mono).textSelection(.enabled).padding(10)
                        }.background(canvas,in:RoundedRectangle(cornerRadius:8))
                    }.frame(maxWidth:.infinity)
                }
            }
            if !error.isEmpty {Text(error).foregroundStyle(.orange)}
            HStack {
                Button(tr("取消")){dismiss()}.keyboardShortcut(.cancelAction)
                Spacer()
                Text(edit.changed ? L("配置含本机路径，勿提交","Keep local paths private"):L("无需更改配置","Configuration already matches")).foregroundStyle(.secondary)
                Button(L("确认并应用","Confirm and apply")){
                    do {try m.bridge.commit(edit);dismiss();done()} catch {self.error=tr(error.localizedDescription)}
                }.buttonStyle(.borderedProminent)
            }
        }.padding(20).frame(width:780,height:460)
    }
}
