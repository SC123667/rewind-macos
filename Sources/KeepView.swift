import SwiftUI
import AppKit

struct KeepSheet:View {
    @ObservedObject var m:Studio
    let plan:Proposal
    let files:Set<String>
    let chunks:[String:Set<Int>]
    @Environment(\.dismiss) private var dismiss
    @State private var selection:Proposal?
    @State private var patch=""
    @State private var message=""
    @State private var command=""
    @State private var pending=""
    @State private var confirm=false
    @State private var running=false
    @State private var published=false
    @State private var testResult=""
    func prepare(){
        let v=m.vault
        running=true
        m.worker.async {
            do {
                let p=try v.selection(plan,files:files,chunks:chunks)
                let data=try v.keepPatch(p)
                let summary=String(decoding:data.prefix(512000),as:UTF8.self)
                let check=p.root==v.demo.path ? "grep -q 'Color.mint' Palette.swift":Checks.suggested(p.result)
                DispatchQueue.main.async {
                    patch=summary;command=check;running=false
                    if data.count>512000 {message=L("补丁过大，请缩小选择","Patch too large. Select fewer edits.")}
                    else {selection=p}
                }
            } catch {DispatchQueue.main.async{message=error.localizedDescription;running=false}}
        }
    }
    func perform(_ choice:String){
        guard let p=selection,!running else{return}
        var file:URL?
        if choice=="export" {
            let dialog=NSSavePanel()
            dialog.nameFieldStringValue="Rewind-selection.patch"
            guard dialog.runModal() == .OK,let destination=dialog.url else{return}
            guard !destination.path.hasPrefix(p.root+"/"),!destination.exists else {message=L("请在项目外选择新文件","Choose a new file outside the project");return}
            file=destination
        }
        let destination=file,v=m.vault,cmd=command
        running=true;message=""
        if choice=="test" {
            testResult=""
            DispatchQueue.global(qos:.userInitiated).async {
                let sandbox=History(v.home)
                var trial=Book(root:p.root)
                trial.frames=[Frame(id:"selection",date:Date(),title:"",files:p.result,touched:[],skipped:0,kind:"Trial")]
                let result=Result{try RegressionRun().check(sandbox,trial,0,cmd)}
                DispatchQueue.main.async{
                    running=false
                    switch result{case .success(let check):testResult=check.label
                    case .failure(let problem):message=problem.localizedDescription}
                }
            }
            return
        }
        m.worker.async {
            do {
                let keys=Set(files.compactMap{p.current[$0]}+files.compactMap{p.result[$0]})
                try reviewExport(v,keys)
                let output:URL?
                if let destination {
                    try v.keepPatch(p).write(to:destination,options:.withoutOverwriting)
                    output=destination
                } else {output=try v.publishSelection(p,branchTrial:choice=="branch")}
                DispatchQueue.main.async {
                    running=false;published=choice != "export"
                    if let output {NSWorkspace.shared.activateFileViewerSelecting([output])}
                    message=choice=="stage" ? L("已暂存。工作区未修改，尚未提交。","Staged. No commit or working file changes."):(output?.path ?? "")
                }
            }catch{DispatchQueue.main.async{running=false;message=error.localizedDescription}}
        }
    }
    func ask(_ op:String){pending=op;confirm=true}
    var body:some View {
        VStack(alignment:.leading,spacing:13){
            HStack {
                Text(L("所选补丁","Selected patch")).font(.title2.bold())
                Text(Language.fileCount(files.count)).foregroundStyle(.secondary)
                Spacer()
                if running {ProgressView().controlSize(.small)}
                Button(L("返回","Back")){dismiss()}.keyboardShortcut(.cancelAction)
            }
            Text(L("从任务前的快照提取正向修改。仅包含已记录的文本，可能含同期手动编辑。","Forward changes from the pre-task snapshot. Recorded text may include manual edits.")).foregroundStyle(.secondary)
            ScrollView([.vertical,.horizontal]) {Text(verbatim:patch).textSelection(.enabled).font(mono).padding(12)}
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).background(canvas,in:RoundedRectangle(cornerRadius:8))
            HStack{
                TextField(L("在提取副本中验证","Check the extracted copy"),text:$command).font(mono).onChange(of:command){_,_ in testResult=""}
                Button(L("运行检查…","Run check…")){ask("test")}.disabled(command.isEmpty || selection==nil)
            }
            if !testResult.isEmpty {Text(testResult)}
            if !message.isEmpty {Text(message).textSelection(.enabled).lineLimit(3)}
            Divider()
            HStack{
                Button(L("导出补丁…","Export patch…")){perform("export")}
                Spacer()
                if plan.indexFingerprint != nil && plan.git?.top==plan.root {
                    Button(L("新分支试用…","Try on new branch…")){ask("branch")}.disabled(published)
                    Button(L("加入暂存区…","Stage selected…")){ask("stage")}.buttonStyle(.borderedProminent).disabled(published)
                }else {Text(L("暂存需要标准 Git 根目录和已有提交","Staging requires a Git root with a commit")).foregroundStyle(.secondary)}
            }.disabled(selection==nil)
        }.padding(22).frame(minWidth:680,idealWidth:770,minHeight:475,idealHeight:550).background(paper)
        .disabled(running).interactiveDismissDisabled(running).onAppear{prepare()}
        .alert(L("确认操作","Confirm action"),isPresented:$confirm){
            Button(tr("取消"),role:.cancel){}
            Button(L("继续","Continue")){perform(pending)}
        }message:{
            if pending=="test" {Text(command+"\n"+L("使用当前用户权限运行 90 秒以内。命令可访问其他文件和网络。","Runs for up to 90 seconds with your file and network permissions."))}
            else if pending=="branch" {Text(L("将从 HEAD 创建独立分支和工作树，保留当前工作区。请仅用于可信仓库。","Create a branch and worktree from HEAD. Use only trusted repositories."))}
            else {Text(plan.root+"\n"+L("将上方历史补丁加入现有 Git 暂存区。不会提交。请确认没有混入手动编辑。","Add the displayed patch to the current Git index without committing. Check for mixed edits first."))}
        }
    }
}
