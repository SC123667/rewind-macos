import SwiftUI
struct QuickPanel:View {
    @ObservedObject var m:Studio
    @State var query=""
    @State var hits=[QuickHit]()
    @State var cursor=0
    @State var hint=""
    @State private var limit=32
    @State private var more=false
    @State private var request=UUID()
    @FocusState var focused:Bool
    func refresh(){
        cursor=0
        let id=UUID(),cap=limit
        request=id;more=false
        let text=query,b=m.book,projects=m.recent,v=m.vault
        let commands=[
            QuickHit(title:L("提取所选修改","Keep selected edits"),detail:"⇧⌘E",icon:"square.and.arrow.up",action:"keep"),
            QuickHit(title:L("任务详情","Task inspector"),detail:"⌥⌘I",icon:"sidebar.right",action:"detail"),
            QuickHit(title:L("定位首次异常","Find a regression"),detail:"⇧⌘B",icon:"scope",action:"find"),
            QuickHit(title:L("时间旅行","Time Travel"),detail:"⇧⌘T",icon:"clock.arrow.circlepath",action:"time"),
            QuickHit(title:L("预览撤销所选任务","Review selected undo"),detail:m.frame?.displayTitle ?? "",icon:"arrow.uturn.backward",action:"undo"),
            QuickHit(title:L("保存快照","Save snapshot"),detail:"⌘S",icon:"bookmark",action:"save"),
            QuickHit(title:L("提取历史或已删除文件","Recover historical files"),detail:"",icon:"lifepreserver",action:"rescue"),
            QuickHit(title:L("项目保护","Projects"),detail:"",icon:"folder",action:"projects"),
            QuickHit(title:L("记录诊断","Health"),detail:"",icon:"waveform.path.ecg",action:"health")
        ].filter{text.isEmpty || $0.title.localizedCaseInsensitiveContains(text)}
        hits=commands
        hint=""
        DispatchQueue.main.asyncAfter(deadline:.now()+0.13){
            guard self.request==id else {return}
            m.worker.async {
            let answer=Result{try v.quickFind(text,b,projects,limit:cap)}
            DispatchQueue.main.async{
                guard request==id else {return}
                switch answer {
                case .success(let rows):more=rows.count>=cap || text.contains("project:") && cap==32;hits=commands+rows;hint=hits.isEmpty ? L("没有匹配结果","No matches"):""
                case .failure(let error):hint=error.localizedDescription
                }
            }
        }
    }
    }
    func open(_ hit:QuickHit) {
        m.quick=false
        DispatchQueue.main.async {
            switch hit.action {
            case "keep":m.extract()
            case "detail":m.details.toggle()
            case "find":if m.frames.count>1 {m.finder=true}
            case "time":m.travel=m.index
            case "undo":if m.index>0 && m.frame?.kind != "任务起点" {m.tryRestore(.undo)}
            case "save":m.note=true
            case "rescue":m.area = .rescue
            case "projects":m.area = .projects
            case "health":m.inspect()
            default:
                if hit.root != m.book.root {m.jumpAfterLoad=hit;m.switchTo(URL(fileURLWithPath:hit.root))}
                else {m.jump(hit)}
            }
        }
    }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField(L("搜索任务、文件或操作","Search tasks, files and actions"),text:$query).textFieldStyle(.plain).focused($focused)
                    .onSubmit{if hits.indices.contains(cursor){open(hits[cursor])}}
                Button("esc"){m.quick=false}.buttonStyle(.plain).keyboardShortcut(.cancelAction).font(.callout).foregroundStyle(.secondary)
            }.font(.system(size:19)).padding(18)
            Divider()
            ScrollViewReader{proxy in
                ScrollView {
                    LazyVStack(spacing:2){
                        if !hint.isEmpty {Text(hint).foregroundStyle(.secondary).padding(20)}
                        ForEach(Array(hits.enumerated()),id:\.element.id){i,h in
                            Button{open(h)}label:{
                                HStack(spacing:10) {
                                    Image(systemName:h.icon).frame(width:22).foregroundStyle(i==cursor ? Color.white:Color.accentColor)
                                    Text(h.title).lineLimit(1)
                                    Spacer()
                                    Text(h.detail).font(.callout).lineLimit(1).truncationMode(.middle).foregroundStyle(i==cursor ? Color.white.opacity(0.9):Color.secondary)
                                }.padding(.horizontal,12).frame(height:33).foregroundStyle(i==cursor ? Color.white:Color.primary)
                                    .background(i==cursor ? Color.accentColor:.clear,in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
                            }.buttonStyle(.plain).id(i).accessibilityAddTraits(i==cursor ? .isSelected:[])
                        }
                        if more && limit<512 {Button(L("扩大搜索范围","Search more")){limit*=2;refresh()}.buttonStyle(.link)}
                    }.padding(8)
                }.onChange(of:cursor){_,i in proxy.scrollTo(i)}
            }
            Divider()
            Text(query.contains("project:") ? L("匹配最近项目，最多 ","Recent project limit · ")+String(limit==32 ? 12:64):L("当前项目 · 最多 ","Current project · up to ")+String(limit)).font(.caption).foregroundStyle(.secondary).padding(.top,6)
            Text("project:   client:   file:   date:   code:   func:").font(.system(size:12,design:.monospaced)).foregroundStyle(.secondary).padding(12)
        }.frame(width:582,height:434).background(.regularMaterial)
        .onAppear{focused=true;refresh()}.onChange(of:query){_,_ in limit=32;refresh()}
        .onKeyPress(.upArrow){cursor=max(0,cursor-1);return .handled}
        .onKeyPress(.downArrow){cursor=max(0,min(hits.count-1,cursor+1));return .handled}
    }
}
