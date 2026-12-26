import SwiftUI
import AppKit

struct Feed:View {
    @ObservedObject var m:Studio
    @State var search=""
    @State var compact=true
    @State var pageSize=180
    @State var starred=false
    @FocusState var focused:Bool
    @Environment(\.accessibilityReduceTransparency) var opaque
    var visible:[Int] {
        // Avoid filtering the entire history on every cursor movement.
        if !starred && search.isEmpty && m.frames.count>pageSize {
            func show(_ i:Int)->Bool {
                !compact || i==m.index || m.frames[i].starred==true || m.frames[i].kind != "自动" || i+1==m.frames.count || m.frames[i+1].kind != "自动" || m.frames[i+1].date.timeIntervalSince(m.frames[i].date)>60
            }
            var result=[Int]()
            var i=min(m.index+1,m.frames.count)
            while i<m.frames.count && result.count<pageSize/2 {if show(i){result.append(i)};i+=1}
            result.reverse()
            var j=min(m.index,m.frames.count-1)
            while j>=0 && result.count<pageSize {if show(j){result.append(j)};j-=1}
            if result.count<pageSize {
                var top=[Int]()
                while i<m.frames.count && top.count+result.count<pageSize {if show(i){top.append(i)};i+=1}
                result=top.reversed()+result
            }
            return result
        }
        let match=m.frames.indices.reversed().filter {i in
            (!starred || m.frames[i].starred==true) && (search.isEmpty || m.frames[i].turn?.prompt.localizedCaseInsensitiveContains(search)==true || m.frames[i].displayTitle.localizedCaseInsensitiveContains(search) ||
            m.frames[i].touched.contains(where:{$0.localizedCaseInsensitiveContains(search)}))
        }
        let rows=match.filter{i in
            !compact || starred || !search.isEmpty || i==m.index || m.frames[i].starred==true || m.frames[i].kind != "自动" || i+1==m.frames.count || m.frames[i+1].kind != "自动" || m.frames[i+1].date.timeIntervalSince(m.frames[i].date)>60
        }
        if rows.count<=pageSize {return rows}
        let start=max(0,(rows.firstIndex(of:m.index) ?? 0)-pageSize/2)
        return Array(rows.dropFirst(start).prefix(pageSize))
    }
    var projectMenu:some View {
        Menu {
            Button(tr("打开项目…")){m.choose()}
            Button(tr("打开示例 · Aurora")){m.switchTo(sample:true)}
            ForEach(Area.allCases){a in Button(a.label){m.area=a}}
            Divider()
            ForEach(m.recent,id:\.self){p in
                Button((m.backgroundRoots.contains(p) ? tr("记录中 · "):"")+p){m.switchTo(URL(fileURLWithPath:p))}
            }
            Divider()
            Button(tr("在访达中查看当前项目")){NSWorkspace.shared.open(URL(fileURLWithPath:m.book.root))}.disabled(m.book.root.isEmpty)
        } label:{
            HStack(spacing:8) {
                Image(systemName:"folder.fill").foregroundStyle(Color.accentColor)
                Text(m.project.isEmpty ? tr("选择项目"):m.project).font(.headline).lineLimit(1).truncationMode(.middle)
                Image(systemName:"chevron.down").font(.caption2).foregroundStyle(.secondary)
            }
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).help(m.book.root)
    }
    var body:some View {
        VStack(spacing:10) {
            HStack {
                projectMenu
                Spacer(minLength:0)
                Tool("folder.badge.plus",tr("打开项目")){m.choose()}.keyboardShortcut("o")
            }.padding(.horizontal,6).padding(.top,rendering ? 16:38)
            HStack(spacing:6) {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField(tr("搜索记录或文件"),text:$search).textFieldStyle(.plain).focused($focused)
                if !search.isEmpty {
                    Button {search=""} label:{Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary)}.buttonStyle(.plain)
                }
            }.padding(.horizontal,9).frame(height:29)
             .background(.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:9))
             .overlay(RoundedRectangle(cornerRadius:9).stroke(focused ? Color.accentColor.opacity(0.7):Color.clear,lineWidth:2))
             .background(Button(tr("搜索")){focused=true}.keyboardShortcut("f").hidden())
            HStack(spacing:6){
                Button{m.area = .projects} label:{Label(Area.projects.label+(m.discovered.isEmpty ? "":" · "+String(m.discovered.count)),systemImage:"square.stack")}.buttonStyle(.accessoryBar)
                Button{m.area = .rescue} label:{Label(Area.rescue.label,systemImage:"lifepreserver")}.buttonStyle(.accessoryBar)
                Spacer()
                Button{m.area = .git} label:{Label(m.frame?.branch ?? "Git",systemImage:"point.3.connected.trianglepath.dotted").lineLimit(1)}.buttonStyle(.accessoryBar).help(m.frame?.git?.commit ?? "Git")
            }.padding(.horizontal,4).foregroundStyle(.secondary)
            Button{m.finder=true} label:{
                HStack(spacing:8){Image(systemName:"scope").foregroundStyle(Color.accentColor);Text(L("定位首次异常","Find regression"));Spacer();Text("⇧⌘B").foregroundStyle(.tertiary)}
                    .frame(height:26).padding(.horizontal,9).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(m.frames.count<2)
            ForEach(Array((m.settings.pinned ?? []).prefix(3)),id:\.self){p in
                Button {m.switchTo(URL(fileURLWithPath:p))} label:{
                    HStack {
                        Image(systemName:"folder")
                        Text((p as NSString).lastPathComponent).lineLimit(1)
                        Spacer()
                        Circle().fill(m.paused || !m.settings.protectedRoots.contains(p) ? Color.secondary:Color.accentColor).frame(width:6,height:6)
                    }.padding(.horizontal,9).contentShape(Rectangle())
                }.buttonStyle(.plain).help(m.projectState[p] ?? p)
            }
            HStack(spacing:3){
                Text(L("历史","History")).fixedSize().font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Tool(compact ? "rectangle.stack":"list.bullet",L("合并或展开连续自动快照","Group or expand consecutive saves")){compact.toggle()}
                Tool(starred ? "star.fill":"star",L("仅显示书签","Filter bookmarks")){starred.toggle()}
                Menu{
                    Button(tr("立即重新扫描")){m.tick(nil,manual:true)}.disabled(m.refreshing)
                    Button(m.book.recording==nil ? tr("记录一轮"):tr("结束本轮")){
                        if m.book.recording==nil {m.sessionName=true}else{m.session("")}
                    }.disabled(m.refreshing)
                } label:{Image(systemName:"ellipsis.circle")}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().padding(.horizontal,6)
                Tool("bookmark",tr("保存命名快照")){m.note=true}.keyboardShortcut("s").disabled(m.refreshing)
            }.padding(.leading,8).padding(.top,3)
            ScrollViewReader {reader in
                ScrollView {
                    LazyVStack(spacing:2) {
                        ForEach(visible,id:\.self){ i in
                            let f=m.frames[i], active=m.index==i
                            Button {m.pick(i)} label:{
                                HStack(spacing:10) {
                                    Image(systemName:f.starred==true ? "star.fill":f.turn != nil ? (f.turn?.state=="记录中" ? "record.circle":"terminal"):f.kind=="整轮" ? "square.stack.3d.up":f.kind=="手动" ? "bookmark":f.kind=="起点" ? "flag":"clock.arrow.circlepath")
                                        .font(.system(size:14)).frame(width:18)
                                        .foregroundStyle(active ? Color.accentColor:Color.secondary)
                                    VStack(alignment:.leading,spacing:4) {
                                        Text(f.displayTitle).font(.system(size:13,weight:active ? .semibold:.medium)).lineLimit(1).truncationMode(.tail)
                                        HStack(spacing:6) {
                                            Text(f.date.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour(.twoDigits(amPM:.omitted)).minute(.twoDigits).second(.twoDigits)))
                                            Text("·").accessibilityHidden(true)
                                            Text(f.turn != nil ? (f.kind=="任务起点" ? tr(f.turn!.state):f.turn!.clientName):Language.fileCount(f.touched.count))
                                        }.font(.system(size:11)).monospacedDigit().foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength:0)
                                }.padding(.horizontal,10).frame(height:52)
                                .background(active ? Color.accentColor.opacity(0.15):.clear,in:RoundedRectangle(cornerRadius:10))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain).id(i).help(f.displayTitle+" · "+tr(f.kind))
                             .contextMenu{
                                Button(f.starred==true ? L("移除书签","Remove bookmark"):L("添加书签","Bookmark")){m.favorite(i)}
                                Button(L("设为正常版本 A","Mark last good A")){m.anchor=i}
                                Button(L("设为异常版本 B 并对比","Compare to first bad B")){m.pick(i);m.showPanel(.compare)}.disabled((m.anchor ?? -1)>=i)
                             }
                             .accessibilityAddTraits(active ? .isSelected:[])
                        }
                        if m.frames.count>pageSize {Button(L("载入更多","Load more")){pageSize+=180}.buttonStyle(.link)}
                        if visible.isEmpty && !search.isEmpty {Text(tr("未找到相关记录")).foregroundStyle(.secondary).padding()}
                    }
                }.onChange(of:m.index,initial:true){_,i in reader.scrollTo(i)}
            }
            Divider()
            HStack {
                Button {NSWorkspace.shared.open(m.vault.home)} label:{
                    Label(tr("快照目录"),systemImage:"folder")
                }.buttonStyle(.plain).help(m.vault.home.path)
                Spacer()
                Menu {
                    ForEach(Language.allCases,id:\.self){option in Button(option.title){m.changeLanguage(option)}}
                } label:{Image(systemName:"globe")}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("English / 简体中文")
                Tool("externaldrive",Panel.storage.title){m.showPanel(.storage)}
                Tool("info.circle",tr("范围与限制")){m.info=true}
            }.foregroundStyle(.secondary).font(.callout).padding(.horizontal,6).padding(.bottom,10)
        }.padding(.horizontal,12).frame(minWidth:235,idealWidth:254,maxWidth:276)
        .background {
            if opaque || rendering {paper} else {SidebarMaterial().ignoresSafeArea()}
        }
        .onChange(of:m.book.root){_,_ in search="";pageSize=180}
    }
}
