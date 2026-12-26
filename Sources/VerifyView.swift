import SwiftUI

struct RunOptions:View {
    @Binding var count:Int
    @Binding var seconds:Int
    var body:some View {
        HStack(spacing:14) {
            Picker(L("重复","Repeat"),selection:$count){
                ForEach([1,2,3,5],id:\.self){n in Text("\(n)×")}
            }.fixedSize()
            Picker(L("超时","Timeout"),selection:$seconds) {
                ForEach([30,90,180,300,600],id:\.self){n in Text("\(n)s")}
            }.fixedSize()
        }.controlSize(.small)
    }
}

struct VerifyView:View {
    @ObservedObject var m:Studio
    let proposal:Proposal
    let files:Set<String>
    let chunks:[String:Set<Int>]
    @Environment(\.dismiss) var dismiss
    @State private var command:String
    @State private var assets=false
    @State private var repeats=1
    @State private var timeout=90
    @State private var runner:RegressionRun?
    @State private var phase=""
    @State private var message=""
    @State private var result:Verification?
    @State private var notes=[ReviewNote]()
    @State private var confirm=false
    @State private var apply=false
    @State private var selected:Proposal?
    @State private var additions=0
    @State private var deletions=0
    init(m:Studio,plan:Proposal,files:Set<String>,chunks:[String:Set<Int>],sample:Verification?=nil){
        self.m=m;proposal=plan;self.files=files;self.chunks=chunks
        _command=State(initialValue:m.isDemo && files.contains("Palette.swift") ? Checks.palette:Checks.plan(m.book,m.vault))
        _assets=State(initialValue:m.assetChecks && plan.git != nil)
        if let context=m.checkContext,context.root==m.book.root,context.frame==m.frame?.id {
            _command=State(initialValue:context.command)
            _repeats=State(initialValue:context.repeats)
            _timeout=State(initialValue:context.seconds)
        }
        _result=State(initialValue:sample)
    }
    func prepare(){
        let v=m.vault
        m.worker.async {
            do {
                let selection=try v.selection(proposal,files:files,chunks:chunks)
                let changes=changed(selection.current,selection.result)
                guard !changes.isEmpty else {throw Problem(L("没有可验证的变化","No selected changes"))}
                let warnings=try v.risks(selection.current,selection.result,inspectReferences:true)
                var plus=0,minus=0
                for f in changes.prefix(50){
                    let d=try v.compare(selection.current[f],selection.result[f])
                    plus+=d.plus;minus+=d.minus
                }
                let totals=(plus,minus)
                DispatchQueue.main.async {selected=selection;notes=warnings;additions=totals.0;deletions=totals.1}
            } catch {DispatchQueue.main.async {message=error.localizedDescription}}
        }
    }
    func run(){
        guard let selected else {return}
        let task=RegressionRun(),cmd=command,fill=assets,n=repeats,t=timeout,v=History(m.vault.home)
        let frameID=m.frame?.id ?? ""
        runner=task;message="";result=nil
        DispatchQueue.global(qos:.userInitiated).async {
            let outcome=Result{try task.verify(v,selected,cmd,assets:fill,repeats:n,timeout:Double(t)){s in DispatchQueue.main.async{phase=s}}}
            DispatchQueue.main.async{
                runner=nil;phase=""
                switch outcome {case .success(let value):
                    result=value;m.lastCheck=(frameID,value.title)
                    m.worker.async {
                        do {try v.saveReport(value,v.checkStamp(selected,cmd,n,t,fill))}
                        catch {DispatchQueue.main.async{message=error.localizedDescription}}
                    }
                case .failure(let error):message=tr(error.localizedDescription)}
            }
        }
    }
    func row(_ name:String,_ value:CheckResult)->some View {
        HStack {
            Image(systemName:value.passed ? "checkmark.circle.fill":"xmark.circle.fill").foregroundStyle(value.passed ? Color.green:Color.orange)
            Text(name)
            Spacer()
            Text(value.label).foregroundStyle(.secondary).monospacedDigit()
        }.padding(.vertical,6)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack{
                Text(L("验证撤销","Verify undo")).font(.title2.weight(.semibold))
                Spacer()
                if let runner {Button(L("停止","Stop")){runner.cancel()}}
                else {Button(L("返回预览","Back to preview")){dismiss()}.keyboardShortcut(.cancelAction)}
            }
            HStack{
                Text(m.project).fontWeight(.medium)
                Text(Language.fileCount(files.count)).foregroundStyle(.secondary)
                Spacer()
                if files.count<=50 {Text("+\(additions)").foregroundStyle(.green);Text("−\(deletions)").foregroundStyle(.red)}
            }
            Divider()
            VStack(alignment:.leading,spacing:10){
                Text(L("在两份独立文本副本中运行相同命令","Run the same check in two fresh text copies")).fontWeight(.medium)
                TextField(L("测试命令","Test command"),text:$command,axis:.vertical).lineLimit(1...3).font(.system(size:12,design:.monospaced)).textFieldStyle(.roundedBorder)
                HStack {
                    RunOptions(count:$repeats,seconds:$timeout)
                    if proposal.git != nil {Toggle(L("补齐 Git 资源","Git assets"),isOn:$assets).controlSize(.small)}
                    Spacer()
                    Button(L("开始验证…","Verify…")){confirm=true}.buttonStyle(.borderedProminent).disabled(command.isEmpty || selected==nil)
                }
            }.disabled(runner != nil)
            if let result {
                VStack(alignment:.leading,spacing:4){
                    Text(result.title).font(.headline)
                    row(L("当前项目","Current"),result.before)
                    Divider()
                    row(L("所选撤销方案","Proposed undo"),result.after)
                }.padding(14).background(.quaternary.opacity(0.45),in:RoundedRectangle(cornerRadius:12))
                HStack{
                    Text(L("仅代表本次检查。原项目尚未写入。","This check covers saved text only. No undo applied.")).foregroundStyle(.secondary).font(.callout)
                    Spacer()
                    Button(L("应用到项目…","Apply to project…")){apply=true}.disabled(!result.trusted || selected==nil)
                }
            } else if runner != nil {HStack{ProgressView().controlSize(.small);Text(phase)}}
            if let result,result.before.report==nil && result.after.report==nil {
                Text(L("仅比较命令退出状态，未识别测试数量。","Command status only. Test counts unavailable.")).font(.callout).foregroundStyle(.secondary)
            }
            if !message.isEmpty {Text(message).foregroundStyle(.orange).lineLimit(3)}
            if !notes.isEmpty {
                ScrollView {VStack(alignment:.leading,spacing:5){ForEach(notes){note in Label(note.label,systemImage:"exclamationmark.triangle").lineLimit(1)}}.frame(maxWidth:.infinity,alignment:.leading)}.foregroundStyle(.orange).frame(maxHeight:82)
            }
            Spacer(minLength:0)
            Text(L("命令可访问网络和副本外的文件。请只运行可信项目与脚本。引用提示来自文本匹配。","Commands can access the network and files outside the copies. Only run trusted code. Reference hints use text matches.")).font(.callout).foregroundStyle(.secondary)
        }.padding(22).frame(minWidth:550,idealWidth:602,minHeight:456,idealHeight:508).background(paper)
        .onAppear{prepare()}.interactiveDismissDisabled(runner != nil)
        .onChange(of:assets){_,_ in result=nil}
        .onChange(of:command){_,_ in result=nil}.onChange(of:repeats){_,_ in result=nil}.onChange(of:timeout){_,_ in result=nil}
        .alert(L("运行测试命令？","Run test command?"),isPresented:$confirm){
            Button(tr("取消"),role:.cancel){}
            Button(L("运行","Run")){run()}
        } message:{Text(command+"\n\n"+L("共执行最多 \(2*repeats) 次，拥有当前用户权限。","Up to \(2*repeats) executions with your account privileges."))}
        .alert(L("确认写入并备份？","Apply with backup?"),isPresented:$apply){
            Button(tr("取消"),role:.cancel){}
            Button(L("确认写入","Apply changes"),role:.destructive){
                dismiss();m.finish(proposal,files,chunks,write:true)
            }
        }message:{Text(proposal.root+"\n"+L("请先保存编辑器内容，暂停其他写入。","Save buffers and pause other writers."))}
    }
}
