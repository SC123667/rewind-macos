import SwiftUI
import AppKit
import Combine

struct Workspace:View {
    @ObservedObject var m:Studio
    @State var title=""
    var live=true

    var body:some View {
        HStack(spacing:0) {
            if m.travel != nil && !m.frames.isEmpty {Travel(m:m).transition(.opacity)}
            else {
            HSplitView {
            if m.sidebar {Feed(m:m)}
            if m.frames.isEmpty {
                VStack(spacing:16) {
                    if m.busy {ProgressView()}
                    Text(m.busy ? tr("正在读取快照…"):tr("选择一个源码文件夹开始记录")).font(.title3.weight(.medium))
                    HStack {
                        Button(tr("打开示例")){m.switchTo(sample:true)}
                        Button(tr("打开项目…")){m.choose()}.buttonStyle(.borderedProminent)
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity).background(canvas)
            } else {
                Inspector(m:m).frame(minWidth:540,maxWidth:.infinity)
            }
            if m.details && !m.frames.isEmpty {TaskDetail(m:m).frame(minWidth:224,idealWidth:246,maxWidth:266)}
            }
            }
        }.frame(minWidth:880,minHeight:530).disabled(m.busy)
         .onGeometryChange(for:Bool.self){$0.size.width<990} action:{compact in
            if compact != m.narrow {
                m.narrow=compact;if compact {m.details=false};m.sidebar = !compact;m.sideBySide = !compact
            }
         }
         .sheet(isPresented:$m.previewFile){
            VStack(spacing:0){
                HStack{Text(m.path).font(.headline).lineLimit(1);Spacer();Button(L("完成","Done")){m.previewFile=false}.keyboardShortcut(.cancelAction)}.padding()
                Divider()
                Lines(value:m.diff)
            }.frame(minWidth:650,idealWidth:780,minHeight:420,idealHeight:555)
         }
         .sheet(isPresented:$m.quick){QuickPanel(m:m)}
         .sheet(isPresented:$m.finder){if m.frames.count>1 {FindRegression(m:m)}}
         .sheet(item:$m.area,onDismiss:{m.afterPanel()}){area in Station(m:m,area:area)}
         .sheet(item:$m.intake){input in ConfirmFolder(m:m,input:input)}
         .sheet(item:$m.panel,onDismiss:{m.afterPanel()}){tab in Workbench(m:m,tab:tab)}
         .sheet(isPresented:$m.welcome){Welcome(m:m)}
         .sheet(isPresented:$m.diagnostics){HealthPane(m:m)}
         .sheet(isPresented:$m.connection){Connection(m:m,client:m.clientChoice)}
         .onDrop(of:["public.file-url"],isTargeted:nil){ providers in
             guard let p=providers.first else{return false}
             p.loadDataRepresentation(forTypeIdentifier:"public.file-url"){d,_ in
                if let d=d, let url=URL(dataRepresentation:d,relativeTo:nil),url.isFileURL {DispatchQueue.main.async{m.inspectFolder(url)}}
             };return true
         }
         .sheet(item:$m.plan){p in PreviewSheet(plan:p,m:m,showParts:p.forward)}
         .alert(tr("记录一轮修改"),isPresented:$m.sessionName){
            TextField(tr("例如：重构登录页"),text:$title)
            Button(tr("取消"),role:.cancel){title=""}
            Button(tr("开始记录")){m.session(title);title=""}
         } message:{Text(tr("先保存起点。等 AI 完成后点「结束本轮」，就能一起预览或试撤期间的全部改动，包含你手动保存的修改。"))}
         .alert(tr("保存命名快照"),isPresented:$m.note){
            TextField(tr("例如：导出功能正常"),text:$title)
            Button(tr("取消"),role:.cancel){title=""}
            Button(tr("保存")){m.tick(title.isEmpty ? tr("手动快照"):String(title.prefix(80)),manual:true);title=""}
         }
         .alert(tr("快照覆盖范围"),isPresented:$m.info) {
            Button(tr("知道了"),role:.cancel){}
         } message:{
            Text(L("关窗后仍在菜单栏运行，监听文件变化并定期校验；退出后停止。记录常见 UTF-8 源码和文本，单文件最多 2 MiB，单项目最多 25,000 个文件、512 MiB。\n\n跳过隐藏项、链接、部分敏感文件名、构建目录及未知格式。当前帧另跳过 \(m.frame?.skipped ?? 0) 项，不含隐藏项和已跳过的子目录内容。\n\n历史以明文保存在快照目录。一个快照区间可能包含多人的编辑。导出仅包含已记录的文本。","Watches files and checks periodically while running, even with the window closed. Up to 2 MiB per file, 25,000 files and 512 MiB per project.\n\nExcludes hidden paths, links, credential-like names, generated folders and unsupported files. Skipped \(m.frame?.skipped ?? 0) entries, excluding hidden and nested contents.\n\nHistory is plaintext. Intervals can include other edits. Exports contain recorded text only."))
         }
         .alert(tr("操作未完成"),isPresented:Binding(get:{m.error != nil},set:{if !$0 {m.error=nil}})) {Button(tr("好")){m.error=nil}} message:{Text(tr(m.error ?? ""))}
    }
}
