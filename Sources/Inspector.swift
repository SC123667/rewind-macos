import SwiftUI

struct Inspector:View {
    @ObservedObject var m:Studio
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var showRisk=false
    var titleBar:some View {
        HStack(spacing:10) {
            Tool("sidebar.left",tr("显示或隐藏侧栏")){withAnimation(reduced ? nil:.snappy(duration:0.21)){m.sidebar.toggle()}}.keyboardShortcut("s",modifiers:[.command,.control])
            VStack(alignment:.leading,spacing:4) {
                Text(m.frame?.displayTitle ?? tr("历史记录")).font(.system(size:17,weight:.semibold))
                    .lineLimit(1).truncationMode(.tail).help(m.frame?.displayTitle ?? "")
                if let frame=m.frame {
                    HStack(spacing:7) {
                        Text(frame.date.formatted(.dateTime.month().day().hour().minute().second().locale(Language.locale))).monospacedDigit()
                        Text("·")
                        Text(frame.turn?.clientName ?? (m.isDemo ? tr("示例项目"):tr(frame.kind)+L("快照"," snapshot")))
                        if frame.touched.count>1 {Text("·  "+Language.fileCount(frame.touched.count))}
                    }.lineLimit(1).font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength:4)
            if m.busy || m.refreshing {ProgressView().controlSize(.small)}
            Tool("clock.arrow.circlepath",L("时间旅行","Time Travel")){m.travel=m.index}
                .keyboardShortcut("t",modifiers:[.command,.shift]).disabled(m.frames.isEmpty)
            Tool("command",L("搜索与操作  ⌘K","Search and actions  ⌘K")){m.quick=true}.keyboardShortcut("k")
            if !m.alerts.isEmpty {
                Button{showRisk=true}label:{Label(String(m.alerts.count),systemImage:"exclamationmark.triangle.fill").foregroundStyle(.orange)}.buttonStyle(.plain)
                    .accessibilityLabel(L("风险提示","Review warnings"))
                    .popover(isPresented:$showRisk){
                        VStack(alignment:.leading,spacing:12){
                            Text(L("建议核对","Review changes")).font(.headline)
                            ScrollView{
                                VStack(alignment:.leading,spacing:10){ForEach(m.alerts){note in
                                    Button(note.label){if m.frame?.touched.contains(note.path)==true {m.read(note.path)};showRisk=false}.buttonStyle(.plain)
                                }}.frame(maxWidth:.infinity,alignment:.leading)
                            }
                        }.padding(18).frame(width:388,height:236)
                    }
            }
            Button{m.extract()}label:{Label(L("提取","Keep"),systemImage:"square.and.arrow.up")}
                .help(L("提取所选修改，导出补丁或暂存","Export a patch or stage selected edits")).keyboardShortcut("e",modifiers:[.command,.shift])
                .disabled(m.index<1 || m.path.isEmpty || m.frame?.kind=="任务起点")
            Button {m.tryRestore(.undo)} label:{Label(L("撤销这一轮","Undo task"),systemImage:"arrow.uturn.backward")}
                .buttonStyle(.borderedProminent).disabled(m.index<1 || m.path.isEmpty || m.frame?.kind=="任务起点")
            Tool("sidebar.right",L("任务详情","Inspector")){
                if !m.details && m.sidebar && m.narrow {m.sidebar=false}
                m.details.toggle()
            }.keyboardShortcut("i",modifiers:[.command,.option])
        }.padding(.horizontal,16).padding(.leading,m.sidebar ? 0:70).frame(height:52)
    }
    var files:some View {
        HStack(spacing:10) {
            if (m.frame?.touched.count ?? 0)>1 {
                Tool("list.bullet.indent",L("文件导航","File navigator")){m.fileNavigator.toggle()}
            }
            Image(systemName:m.path.hasSuffix(".swift") ? "swift":"doc.text").font(.system(size:15))
                .foregroundStyle(m.path.hasSuffix(".swift") ? Color.orange:.secondary)
            Menu {
                ForEach(m.frame?.touched ?? [],id:\.self){ f in Button(f){m.read(f)} }
            } label:{
                HStack(spacing:6) {
                    Text(m.path.isEmpty ? tr("此快照没有新变化"):m.path).font(.body.weight(.medium)).lineLimit(1).truncationMode(.middle)
                    Image(systemName:"chevron.down").font(.caption2).foregroundStyle(.secondary)
                }
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).help(m.path)
            Spacer(minLength:0)
            Button{m.showPanel(.search)} label:{Label(Panel.search.title,systemImage:"text.magnifyingglass")}.buttonStyle(.accessoryBar).keyboardShortcut("f",modifiers:[.command,.shift])
            if !m.narrow {Tool("rectangle.on.rectangle",Panel.compare.title){m.showPanel(.compare)}.keyboardShortcut("d",modifiers:[.command,.shift])}
            Button {m.trace()} label:{
                Label(L("溯源","Trace"),systemImage:"point.3.connected.trianglepath.dotted")
            }.buttonStyle(.accessoryBar).foregroundStyle(m.tracing ? Color.accentColor:Color.secondary)
                .disabled(m.frame?.files[m.path]==nil).help(L("追踪每一行来自哪个快照","Trace lines to snapshots"))
            if !m.sideBySide && !m.tracing {
                Text("+\(m.diff.plus)").foregroundStyle(Color(nsColor:.systemGreen)).font(mono)
                Text("−\(m.diff.minus)").foregroundStyle(Color(nsColor:.systemRed)).font(mono)
            }
            Picker(tr("显示方式"),selection:$m.sideBySide){
                Image(systemName:"rectangle.split.2x1").tag(true).accessibilityLabel(tr("并排"))
                Image(systemName:"rectangle.split.1x2").tag(false).accessibilityLabel(tr("统一"))
            }.disabled(m.tracing).pickerStyle(.segmented).labelsHidden().frame(width:78).help(tr("并排对比或统一差异"))
            Divider().frame(height:14)
            Menu {
                Button(L("试用版本…","Try version…")){m.area = .trial}
                Button(L("定位首次异常…","Find regression…")){m.finder=true}.disabled(m.frames.count<2).keyboardShortcut("b",modifiers:[.shift,.command])
                Button(m.book.recording==nil ? tr("记录一轮"):tr("结束本轮")){
                    if m.book.recording==nil {m.sessionName=true} else {m.session("")}
                }
                Divider()
                ForEach(Area.allCases){a in Button(a.label){m.area=a}}
                Divider()
                Button(L("预览差异","Quick diff")){m.previewFile=true}.keyboardShortcut(.space,modifiers:[])
                Button(L("切换全屏","Toggle full screen")){NSApp.keyWindow?.toggleFullScreen(nil)}
                ForEach(Panel.allCases){tab in Button(tab.title){m.showPanel(tab)}}
                Divider()
                Button(L("设为对比起点 A","Set comparison start A")){m.anchor=m.index}
                Button(L("欢迎窗口","Welcome")){m.welcome=true}
                if m.backupAvailable {
                    Button(L("检查中断的写入…","Review interrupted write…")){
                        let b=m.book
                        m.busy=true
                        m.worker.async {
                            do {
                                let p=try m.vault.reverse(b,m.vault.scan(b.root,full:true).0,resume:true)
                                DispatchQueue.main.async{m.busy=false;m.plan=p}
                            }catch{m.fail(error)}
                        }
                    }
                }
                if m.backupAvailable {Button(L("恢复上次写入前的备份…","Restore last backup…")){m.tryRestore(.redo)}}
                Button(tr("提取所选文件")){m.tryRestore(.single)}.disabled(m.path.isEmpty)
                Button(tr("还原整个快照到副本")){m.tryRestore(.snapshot)}
                Button(tr("查看快照范围")){m.info=true}
            } label:{Image(systemName:"ellipsis.circle").font(.system(size:16))}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(tr("更多恢复方式")).accessibilityLabel(tr("更多恢复方式"))
        }.padding(.horizontal,23).frame(height:37)
    }
    var body:some View {
        VStack(spacing:0) {
            titleBar
            Divider()
            if m.lesson && m.isDemo && m.frames.count>=6 {LessonBar(m:m);Divider()}
            if let t=m.frame?.turn {PromptStrip(m:m,turn:t);Divider()}
            files
            Divider()
            HStack(spacing:0) {
                if m.fileNavigator,let frame=m.frame,frame.touched.count>1 {
                    ScrollView{
                        LazyVStack(alignment:.leading,spacing:4) {
                            ForEach(frame.touched,id:\.self){f in
                                Button{m.read(f)} label:{Text(f).lineLimit(2).truncationMode(.middle).padding(7).frame(maxWidth:.infinity,alignment:.leading).background(f==m.path ? Color.accentColor.opacity(0.13):.clear,in:RoundedRectangle(cornerRadius:7))}
                                    .buttonStyle(.plain).help(f)
                            }
                        }.padding(7)
                    }.frame(width:178);Divider()
                }
            Group {if m.tracing {OriginView(m:m)} else if m.sideBySide {ParallelChanges(value:m.diff)} else {Lines(value:m.diff)}}.id((m.frame?.id ?? "")+m.path)
            }
            Divider()
            if m.showTimeline {Timeline(m:m);Divider()}
            HStack(spacing:8) {
                Tool("timeline.selection",L("显示或隐藏时间轴","Toggle timeline")){m.showTimeline.toggle()}
                Button {m.configure(nil,pause:!m.paused)} label:{
                    Label(m.excluded ? tr("已排除"):m.paused ? tr("已暂停"):tr("自动记录"),systemImage:m.paused ? "play.circle":"pause.circle")
                }.buttonStyle(.plain).help(m.paused ? tr("继续全部项目"):tr("暂停全部项目"))
                Divider().frame(height:12)
                Button {m.connection=true} label:{
                    Label(tr("任务 · ")+tr(m.recordingLabel),systemImage:"bolt.horizontal.circle")
                       .lineLimit(1).frame(maxWidth:175,alignment:.leading)
                }.buttonStyle(.plain).help(tr(m.desktopStatus)+tr(" · 当前项目 ")+tr(m.linkStatus))
                if !m.updateMessage.isEmpty {Button(m.updateMessage){m.area = .updates}.buttonStyle(.link)}
                if m.incident.isEmpty {Text(tr(m.status)).lineLimit(1).truncationMode(.middle).help(tr(m.status))}
                else {Label(m.incident,systemImage:"exclamationmark.triangle.fill").lineLimit(1).foregroundStyle(.orange).help(m.incident)}
                Spacer()
                if m.backupAvailable {
                    Button(L("恢复备份","Restore backup")){m.tryRestore(.redo)}.buttonStyle(.link)
                }
                Button {m.inspect()} label:{Label(L("项目保护","Protection"),systemImage:"waveform.path.ecg")}.buttonStyle(.plain)
            }.padding(.horizontal,21).font(.callout).foregroundStyle(.secondary).frame(height:36).background(paper)
        }.background(canvas)
    }
}
