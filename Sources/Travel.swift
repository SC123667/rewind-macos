import SwiftUI
import AppKit

struct Travel:View {
    @ObservedObject var m:Studio
    @Environment(\.accessibilityReduceMotion) var reduce
    @State private var playing=false
    @State private var group=1
    @State private var stops=[Int]()
    private func collect(){
        var last=Date.distantPast
        let calendar=Calendar.current
        stops=m.frames.indices.filter{i in
            let f=m.frames[i]
            if group==2 {return f.turn != nil && f.kind != "任务起点" || f.startID != nil}
            guard !calendar.isDate(last,equalTo:f.date,toGranularity:group==0 ? .day:.hour) else {return false}
            last=f.date;return true
        }
    }
    private func leave(_ revert:Bool){
        playing=false
        let original=m.travel
        withAnimation(reduce ? nil:.snappy(duration:0.22)){m.travel=nil}
        if revert,let original {m.pick(original)}
    }
    var rail:some View {
        HStack(spacing:18){
            Button {if m.index>=m.frames.count-1 {m.pick(0)};playing.toggle()} label:{
                Image(systemName:playing ? "pause.fill":"play.fill").font(.title3).frame(width:32,height:32)
                    .background(Color.accentColor,in:Circle()).foregroundStyle(.white)
            }.buttonStyle(.plain).keyboardShortcut(.space,modifiers:[]).accessibilityLabel(L("播放或暂停","Play or pause"))
            Picker("",selection:$group){
                Text(L("天","Day")).tag(0);Text(L("小时","Hour")).tag(1);Text(L("任务","Tasks")).tag(2)
            }.pickerStyle(.segmented).labelsHidden().fixedSize()
            Tool("backward.end",L("上一组","Previous group")){playing=false;m.pick(stops.last(where:{$0<m.index}) ?? 0)}
            Tool("forward.end",L("下一组","Next group")){playing=false;m.pick(stops.first(where:{$0>m.index}) ?? m.frames.count-1)}
            Spacer()
            Label(L("拖动预览 · 捏合缩放","Drag to preview · Pinch to zoom"),systemImage:"hand.draw").foregroundStyle(.secondary)
            Button(L("定位问题…","Find regression…")){playing=false;m.finder=true}.disabled(m.frames.count<2)
        }.padding(.horizontal,28).padding(.top,12)
    }
    var body:some View {
        VStack(spacing:0){
            HStack(spacing:14) {
                Button{leave(true)}label:{Image(systemName:"chevron.backward").font(.headline)}.help("Esc").keyboardShortcut(.cancelAction)
                Text(m.project).font(.headline).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Label(L("时间旅行","Time Travel"),systemImage:"clock.arrow.circlepath").foregroundStyle(Color.accentColor)
                Spacer()
                Button(L("试用版本","Try version")){playing=false;m.area = .trial}
                Button(L("定位到此处","Show in history")){leave(false)}.buttonStyle(.borderedProminent)
            }.padding(.horizontal,26).padding(.leading,rendering ? 0:66).frame(height:60)
            Divider()
            HStack(alignment:.center,spacing:24){
                VStack(alignment:.leading,spacing:5){
                    Text(m.frame?.date.formatted(date:.abbreviated,time:.standard) ?? "").monospacedDigit().foregroundStyle(.secondary)
                    Text(m.frame?.displayTitle ?? "").font(.system(size:23,weight:.semibold)).lineLimit(1)
                }
                Spacer()
                Menu {
                    ForEach(m.frame?.touched ?? [],id:\.self){name in Button(name){m.read(name)}}
                } label:{Text(m.path.isEmpty ? "—":m.path).lineLimit(1).truncationMode(.middle)}.fixedSize(horizontal:false,vertical:true).frame(maxWidth:210)
                Text("+\(m.diff.plus)").foregroundStyle(.green).monospacedDigit()
                Text("−\(m.diff.minus)").foregroundStyle(.red).monospacedDigit()
            }.padding(.horizontal,32).frame(height:84)
            ParallelChanges(value:m.diff).id((m.frame?.id ?? "")+m.path)
                .background(canvas).clipShape(RoundedRectangle(cornerRadius:13))
                .overlay(RoundedRectangle(cornerRadius:13).stroke(.primary.opacity(0.09))).padding(.horizontal,26)
            rail
            Timeline(m:m).padding(.bottom,10).padding(.horizontal,9)
        }.background(paper)
        .onChange(of:m.scrubbing){_,on in if on {playing=false}}
        .onChange(of:group,initial:true){_,_ in collect()}
        .onChange(of:m.frames.count){_,_ in collect()}
        .task(id:playing) {
            while playing && !Task.isCancelled {
                do {try await Task.sleep(for:.seconds(1.35))} catch {return}
                if m.index+1>=m.frames.count || m.scrubbing {playing=false;return}
                m.pick(m.index+1)
            }
        }
    }
}

struct FindRegression:View {
    @ObservedObject var m:Studio
    let b:Book
    @State var first:Int
    @State var last:Int
    @State var command=""
    @State var linear=false
    @State var assets=false
    @State var confirm=false
    @State var repeats=1
    @State var timeout=90
    @State var paused=false
    @State var remember=false
    @State var runner:RegressionRun?
    @State var logExpanded=false
    @State var steps=[String]()
    @State var candidate:Int?
    @State var failure=""
    init(m:Studio,example:[String]=[],hit:Int?=nil){
        self.m=m;b=m.book
        _assets=State(initialValue:m.assetChecks)
        _steps=State(initialValue:example);_candidate=State(initialValue:hit)
        _command=State(initialValue:Checks.plan(m.book,m.vault))
        let end=m.frames.count-1
        _first=State(initialValue:min(max(0,end-1),m.anchor ?? (m.isDemo ? 2:0)))
        _last=State(initialValue:end)
    }
    func choice(_ good:Bool)->some View {
        HStack{
            Circle().fill(good ? Color.green:Color.orange).frame(width:8,height:8)
            Text(good ? L("正常","Good"):L("异常","Bad")).frame(width:52,alignment:.leading)
            let n=good ? first:last
            Stepper("",value:good ? $first:$last,in:good ? 0...max(0,last-1):min(first+1,b.frames.count-1)...(b.frames.count-1)).labelsHidden()
            Menu {
                ForEach(b.frames.indices.filter{(good ? $0<last:$0>first) && (abs(n-$0)<21 || $0==0 || $0==b.frames.count-1 || $0==m.index || b.frames[$0].starred==true)},id:\.self){i in
                    Button("#\(i+1)  "+b.frames[i].displayTitle){if good {first=i}else{last=i}}
                }
            } label:{Text("#\(n+1)   "+b.frames[n].displayTitle).lineLimit(1)}
        }
    }
    func start(){
        let run=RegressionRun(),v=History(m.vault.home),span=first...last,cmd=command,ordered=linear,fill=assets
        m.assetChecks=assets
        runner=run;steps=[];failure="";candidate=nil;paused=false
        let n=repeats,t=timeout,save=remember
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result{() throws -> Int in
                if save {try v.saveRecipe(b.root,cmd)}
                return try run.locate(span,linear:ordered){i in
                let check=try run.check(v,b,i,cmd,assets:fill,repeats:n,timeout:Double(t)),ok=check.passed
                let row="#\(i+1)   "+(ok ? "✓  ":"×  ")+b.frames[i].displayTitle+"   ·   "+check.label
                DispatchQueue.main.async{steps.insert(row,at:0)}
                return ok
            }}
            DispatchQueue.main.async{
                runner=nil
                switch result {case .success(let i):candidate=i
                case .failure(let error):failure=tr(error.localizedDescription)}
            }
        }
    }
    func jump(_ i:Int){
        m.finder=false;m.travel=nil
        if m.book.root==b.root,let n=m.frames.firstIndex(where:{$0.id==b.frames[i].id}) {m.pick(n)}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:15){
            HStack{
                Text(L("定位首次异常","Find a regression")).font(.title2.weight(.semibold))
                Spacer()
                if let runner {
                    ProgressView().controlSize(.small)
                    Button(paused ? L("继续","Resume"):L("本轮后暂停","Pause after check")){runner.togglePause();paused.toggle()}
                    Button(L("停止","Stop")){runner.cancel()}}
                else {Button(tr("关闭")){m.finder=false}.keyboardShortcut(.cancelAction)}
            }
            Group{
                choice(true);choice(false)
                HStack {
                    RunOptions(count:$repeats,seconds:$timeout)
                    Spacer()
                    Toggle(L("本机明文保存命令","Remember in plaintext"),isOn:$remember).controlSize(.small)
                    Button(L("忘记","Forget")){do {try m.vault.saveRecipe(b.root,"");remember=false;command=""} catch{failure=error.localizedDescription}}.controlSize(.small)
                }
                TextField(L("测试命令，例如 swift test","Test command, e.g. swift test"),text:$command).textFieldStyle(.roundedBorder)
                HStack {
                    Picker("",selection:$linear){Text(L("二分","Bisect")).tag(false);Text(L("顺序","Linear")).tag(true)}.pickerStyle(.segmented).labelsHidden().fixedSize()
                    Toggle(L("补齐 Git 资源","Include Git assets"),isOn:$assets)
                    Spacer()
                    Button(L("检查区间…","Check range…")){confirm=true}.buttonStyle(.borderedProminent).disabled(first>=last || command.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
            }.disabled(runner != nil)
            Text(L("每次使用全新文本副本。0 表示通过，1 表示失败，已识别失败报告时也接受 65、101，其余中止。二分假设首次失败后持续失败。请先确认依赖可用。","Fresh text copies. Exit 0 passes, 1 fails. 65/101 require a failure report. Other codes stop. Bisect assumes failures persist. Check dependencies first.")).foregroundStyle(.secondary)
            Divider()
            if let candidate {
                HStack(spacing:12){
                    Label(L("最后正常","Last pass")+"  #"+String(candidate),systemImage:"checkmark.circle.fill").foregroundStyle(.green)
                    Image(systemName:"arrow.right").foregroundStyle(.secondary)
                    Label(L("首次异常","First failure")+"  #"+String(candidate+1),systemImage:"xmark.circle.fill").foregroundStyle(.orange)
                    Spacer()
                    Button(logExpanded ? L("收起记录","Hide log"):L("执行记录","Show log")){logExpanded.toggle()}.buttonStyle(.link)
                }.font(.headline)
                HStack{
                    Label(L("疑似首次异常  ","Candidate  ")+"#\(candidate+1)  "+b.frames[candidate].displayTitle,systemImage:"scope").lineLimit(1)
                    Spacer()
                    Button(L("查看上一版","Previous")){jump(candidate-1)}
                    Button(L("查看变化","Show changes")){jump(candidate)}
                    Button(L("预览撤销","Review undo")){
                        m.checkContext=(b.root,b.frames[candidate].id,command,repeats,timeout)
                        jump(candidate)
                        if m.frame?.id==b.frames[candidate].id && m.book.root==b.root {m.tryRestore(.undo)}
                    }.disabled(b.frames[candidate].kind=="任务起点")
                }
            }
            if !failure.isEmpty {Text(failure).foregroundStyle(.orange)}
            ScrollView {
                VStack(alignment:.leading,spacing:7){
                    if steps.isEmpty {Text(L("先验证两个端点，定位后再复测相邻版本。","Check both endpoints, then retest the boundary pair.")).foregroundStyle(.secondary)}
                    if candidate==nil || logExpanded {ForEach(steps.indices,id:\.self){i in Text(steps[i]).lineLimit(1)}}
                    else if let hit=candidate {
                        Text(L("已复测相邻版本。仅表示这条命令的结果。","Adjacent snapshots retested. Results apply to this command only.")).foregroundStyle(.secondary)
                        ForEach(b.frames[hit].touched.prefix(6),id:\.self){path in Label(path,systemImage:"doc.text").font(mono)}
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
        }.padding(24).frame(minWidth:600,idealWidth:680,minHeight:436,idealHeight:518).background(paper).interactiveDismissDisabled(runner != nil)
        .onChange(of:first){_,_ in candidate=nil}.onChange(of:last){_,_ in candidate=nil}
        .onChange(of:timeout){_,_ in candidate=nil}.onChange(of:repeats){_,_ in candidate=nil}
        .onChange(of:command){_,_ in candidate=nil}
        .onChange(of:assets){_,_ in candidate=nil}
        .onChange(of:linear){_,_ in candidate=nil}
        .alert(L("在多个副本中执行命令？","Run command on multiple copies?"),isPresented:$confirm){
            Button(tr("取消"),role:.cancel){}
            Button(L("确认执行","Run tests")){start()}
        }message:{Text(command+"\n\n"+L("命令具有当前用户权限，可以联网和改写副本外的文件。每次限时 \(timeout) 秒。仅运行可信命令。","Commands run with your privileges and can access the network and other files. \(timeout) seconds per attempt. Only run trusted commands."))}
    }
}
