import SwiftUI

struct PreviewSheet:View {
    let plan:Proposal
    @ObservedObject var m:Studio
    @State private var keep=false
    @State var path:String
    @State var files:Set<String>
    @State var resolved=Set<String>()
    @State var chunks=[String:Set<Int>]()
    @State var patch:Patch?
    @State var origins=[Int:String]()
    @State var preview=Comparison()
    @State var segmented=false
    @State var confirm=false
    @State var verify=false
    @State var past=[(Set<String>,[String:Set<Int>],Set<String>)]()
    @State var future=[(Set<String>,[String:Set<Int>],Set<String>)]()
    func step(_ undo:Bool) {
        let current=(files,chunks,resolved)
        if undo,let state=past.popLast(){future.append(current);(files,chunks,resolved)=state}
        else if !undo,let state=future.popLast(){past.append(current);(files,chunks,resolved)=state}
    }
    @State var loading=false
    @State var request=UUID()
    @State var warning=""
    let showParts:Bool
    init(plan:Proposal,m:Studio,showParts:Bool=false) {
        self.showParts=showParts
        self.plan=plan;self.m=m
        _path=State(initialValue:plan.conflicts.first ?? plan.paths.first ?? "")
        _files=State(initialValue:plan.suggested)
    }
    var choosing:Bool {plan.mode == .undo}
    var canWrite:Bool {!plan.forward && (choosing || plan.mode == .redo)}
    var pending:Int {plan.conflicts.count-resolved.count}
    var conflict:Bool {plan.conflicts.contains(path)}
    var ready:Bool {pending==0 && (!files.isEmpty || plan.mode == .redo) && !loading}
    func choose(_ f:String,_ use:Bool) {
        past.append((files,chunks,resolved));future=[]
        if past.count>80 {past.removeFirst()}
        if use {files.insert(f)} else {files.remove(f)}
        if let peer=plan.moves[f] {
            if use {files.insert(peer)} else {files.remove(peer)}
        }
        chunks[f]=nil
        if plan.conflicts.contains(f) {resolved.insert(f)}
    }
    func load(_ f:String) {
        request=UUID()
        preview=plan.diffs[f] ?? Comparison()
        patch=nil;segmented=false;warning="";origins=[:]
        let history=m.book, vault=m.vault
        guard !f.isEmpty else {return}
        loading=true
        m.worker.async {
            let a=plan.current[f],b=plan.result[f]
            let diff=try? m.vault.compare(a,b)
            var parsed:Patch?
            if choosing,let a,let b,a != b {parsed=try? m.vault.selectable(plan,f,a,b)}
            let value=parsed
            if !plan.forward,let a,let value,value.edits.count>1 {
                DispatchQueue.global(qos:.utility).async {
                    let labels=vault.hunkSources(history,f,a,value)
                    DispatchQueue.main.async {if path==f {origins=labels}}
                }
            }
            DispatchQueue.main.async {
                guard f==path else {return}
                if !files.contains(f) && !conflict && plan.caution[f]==nil {preview=Comparison(status:L("保留当前","Keep current"))}
                else if let diff {preview=diff}
                if choosing,a != nil,b != nil,a != b,value==nil {warning=L("此文件只能整份恢复","Whole file only")}
                patch=value;segmented=chunks[f] != nil || (showParts && (value?.edits.count ?? 0)>1)
                loading=false
            }
        }
    }
    var list:some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:2) {
                ForEach(plan.paths,id:\.self) { f in
                    HStack(spacing:7) {
                        if plan.conflicts.contains(f) {
                            Image(systemName:resolved.contains(f) ? (files.contains(f) ? "checkmark.circle":"minus.circle"):"exclamationmark.triangle")
                                .foregroundStyle(resolved.contains(f) ? Color.secondary:.orange)
                        } else if choosing {
                            Toggle("",isOn:Binding(get:{files.contains(f)},set:{choose(f,$0)})).labelsHidden().toggleStyle(.checkbox)
                        }
                        Button {path=f} label:{
                            VStack(alignment:.leading,spacing:3) {
                                Text((f as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                                Text(plan.origin(f)).foregroundStyle(plan.caution[f] != nil ? Color.orange:.secondary)
                                    .foregroundStyle(.secondary).font(.caption).lineLimit(1).truncationMode(.middle)
                            }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                        }.buttonStyle(.plain).help(f)
                        if let n=chunks[f]?.count {Text("\(n)").font(.caption.monospacedDigit())}
                    }.padding(9).background(f==path ? Color.accentColor.opacity(0.14):.clear,in:RoundedRectangle(cornerRadius:8))
                }
            }.padding(8)
        }.frame(width:202)
    }
    func binding(_ edit:EditRange,_ patch:Patch)->Binding<Bool> {
        Binding(get:{files.contains(path) && (chunks[path]?.contains(edit.id) ?? true)},set:{ on in
            var picked=chunks[path] ?? (files.contains(path) ? Set(patch.edits.map(\.id)):[])
            if on {picked.insert(edit.id)} else {picked.remove(edit.id)}
            choose(path,!picked.isEmpty)
            chunks[path]=picked
        })
    }
    func parts(_ patch:Patch)->some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:0) {
                ForEach(patch.edits) { edit in
                    HStack {
                        Toggle(edit.label,isOn:binding(edit,patch)).toggleStyle(.checkbox).font(mono)
                        Spacer()
                        if let name=patch.symbol(edit) {Text(name).font(mono).lineLimit(1).truncationMode(.middle)}
                        Text(plan.matchingEdits[path]?.contains(edit.id)==true ? L("与任务补丁一致","Matches task patch"):(origins[edit.id] ?? plan.origin(path))).foregroundStyle(.secondary).font(.caption).lineLimit(1).truncationMode(.middle)
                    }.padding(10)
                    block(patch.before[edit.old],.red)
                    block(patch.after[edit.new],.green)
                    Divider()
                }
            }
        }
    }
    @ViewBuilder func block(_ lines:ArraySlice<Data>,_ color:Color)->some View {
        if !lines.isEmpty {
            let text=String(decoding:lines.prefix(100).joined(),as:UTF8.self)
            Text(verbatim:String(text.prefix(6000))+(lines.count>100 || text.count>6000 ? " …":""))
                .font(mono).textSelection(.enabled).padding(8).frame(maxWidth:.infinity,alignment:.leading).background(color.opacity(0.1))
        }
    }
    func updateSelectionPreview() {
        guard choosing,!segmented,!path.isEmpty else {return}
        let item=path,selected=chunks,include=files,token=UUID()
        request=token
        if !include.contains(item) && !conflict {loading=false;preview=Comparison(status:L("保留当前","Keep current"));return}
        loading=true
        m.worker.async {
            do {
                let target=try m.vault.selection(plan,files:plan.previewFiles(item),chunks:selected)
                let diff=try m.vault.compare(plan.current[item],target.result[item])
                DispatchQueue.main.async {
                    if request==token,path==item {preview=diff;loading=false}
                }
            } catch {
                DispatchQueue.main.async {
                    if request==token,path==item {warning=tr(error.localizedDescription);loading=false}
                }
            }
        }
    }
    var impact:String {
        let removed=files.filter{plan.result[$0]==nil}.count
        let added=files.filter{plan.current[$0]==nil}.count
        let modified=files.count-added-removed
        let net=files.compactMap{plan.diffs[$0]}
        let lines=chunks.isEmpty && !files.isEmpty && net.count<=50 && net.allSatisfy({$0.plus+$0.minus>0}) ? "   +\(net.reduce(0){$0+$1.plus})  −\(net.reduce(0){$0+$1.minus})":""
        return L("修改 \(modified) · 新建 \(added) · 删除 \(removed)","\(modified) edited · \(added) added · \(removed) deleted")+lines
    }
    var comparison:some View {
        VStack(spacing:0) {
            HStack {
                Text(path).lineLimit(1).truncationMode(.middle).fontWeight(.medium)
                Spacer()
                if loading {ProgressView().controlSize(.small)}
                if !warning.isEmpty {Text(warning).foregroundStyle(.secondary)}
                if let patch,patch.edits.count>1 {
                    if let ids=plan.matchingEdits[path],!ids.isEmpty,ids.count<patch.edits.count {
                        Button(L("只选匹配片段","Select matches")){choose(path,true);chunks[path]=ids;segmented=true}
                    }
                    Picker("",selection:$segmented) {
                        Text(L("对比","Diff")).tag(false)
                        Text(L("选片段","Hunks")).tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width:136)
                }
            }.padding(.horizontal,14).frame(height:40)
            if let why=plan.caution[path] {
                Text(why+L(" · 请手动确认修改来源"," · Review before selecting")).lineLimit(2).help(why).foregroundStyle(.orange).padding(6)
            }
            if conflict {
                VStack(alignment:.leading,spacing:8) {
                    Label(L("内容冲突。整份采用可能覆盖之后的编辑。","Conflict. The pre-task version can replace later edits."),systemImage:"exclamationmark.triangle")
                        .foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
                    HStack {
                        Button(L("保留当前","Keep current")){choose(path,false)}
                        Button(L("采用任务前版本","Use pre-task file")){choose(path,true)}
                        Spacer()
                        Text(!resolved.contains(path) ? L("待处理","Unresolved"):files.contains(path) ? L("采用所选","Use selected"):L("已保留","Kept"))
                    }
                }.padding(12).background(.orange.opacity(0.06))
            }
            Divider()
            if segmented,let patch {parts(patch)}
            else if conflict {ConflictColumns(m:m,plan:plan,path:path,selected:files.contains(path),parts:chunks[path]).id(path)}
            else {ParallelChanges(value:preview,preview:true).id(path)}
        }.background(canvas)
    }
    var body:some View {
        VStack(spacing:0) {
            HStack {
                VStack(alignment:.leading,spacing:5) {
                    Text(tr(plan.name)).font(.title3.weight(.semibold))
                    Text(plan.forward ? L("只提取勾选的历史修改。当前工作区保持原样。","Select historical edits. Your working files stay unchanged."):canWrite ? L("确认前不会写入。仅处理已保存的文本，写入前自动备份。","Review saved text. Rewind backs up affected files before applying changes."):L("仅导出已记录的文本文件。","Export recorded text files only.")).foregroundStyle(.secondary)
                }
                Spacer()
                if choosing {
                    if !plan.later.isEmpty {
                        let count=plan.preserved.values.reduce(0,+)
                        Text(L("后续编辑 \(plan.later.count) 个文件","Later edits in \(plan.later.count) files")+(count>0 ? L(" · 拟保留 \(count) 行"," · \(count) later lines in merge"):"")).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Button{step(true)}label:{Image(systemName:"arrow.uturn.backward")}.disabled(past.isEmpty).keyboardShortcut("z").help(L("撤销选择","Undo selection"))
                    Button{step(false)}label:{Image(systemName:"arrow.uturn.forward")}.disabled(future.isEmpty).keyboardShortcut("z",modifiers:[.command,.shift]).help(L("重做选择","Redo selection"))
                } else {Text(m.project).lineLimit(1).foregroundStyle(.secondary)}
            }.padding(16)
            Divider()
            if plan.paths.isEmpty {
                Text(plan.mode == .redo ? L("文件已恢复，可结束中断记录。","Files restored. Clear the interrupted operation."):L("没有可应用的变化","No changes to apply")).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                HStack(spacing:0) {list;Divider();comparison}
            }
            Divider()
            HStack {
                Button(L("取消","Cancel")){m.plan=nil}.keyboardShortcut(.cancelAction)
                if m.busy {ProgressView().controlSize(.small)}
                if !plan.caution.isEmpty {Text(L("待核对 \(plan.caution.count)","Review \(plan.caution.count)")).foregroundStyle(.orange)}
                if pending>0 {Text(L("还有 \(pending) 处冲突","\(pending) unresolved")).foregroundStyle(.orange)}
                else {Text(canWrite ? impact:Language.fileCount(files.count)).foregroundStyle(.secondary)}
                Spacer()
                if plan.forward {
                    Button(L("检查所选补丁…","Review patch…")){keep=true}.buttonStyle(.borderedProminent).disabled(!ready)
                } else if plan.mode != .redo {
                    Button(L("导出副本","Export copy")){m.finish(plan,files,chunks,write:false)}
                        .disabled(!ready || (plan.result.isEmpty && (!choosing || files==Set(plan.paths))))
                }
                if choosing && !plan.forward {
                    Button(L("验证撤销…","Verify undo…")){verify=true}.disabled(!ready).keyboardShortcut("r",modifiers:[.command,.shift])
                }
                if canWrite {
                    Button(plan.resume ? L("继续写入…","Resume write…"):(plan.mode == .redo ? L("恢复备份…","Restore backup…"):L("应用到项目…","Apply to project…"))){confirm=true}
                        .buttonStyle(.borderedProminent).disabled(!ready)
                }
            }.padding(16)
        }.frame(minWidth:820,idealWidth:860,maxWidth:.infinity,minHeight:474,idealHeight:530,maxHeight:.infinity).background(paper)
        .sheet(isPresented:$keep){KeepSheet(m:m,plan:plan,files:files,chunks:chunks)}
        .sheet(isPresented:$verify){VerifyView(m:m,plan:plan,files:files,chunks:chunks)}.disabled(m.busy).interactiveDismissDisabled(m.busy)
        .onChange(of:segmented){_,on in if !on {updateSelectionPreview()}}
        .onChange(of:files){_,_ in updateSelectionPreview()}
        .onChange(of:chunks){_,_ in updateSelectionPreview()}
        .onChange(of:path,initial:true){_,f in load(f)}
        .alert(L("写入 \(m.project)？","Apply to \(m.project)?"),isPresented:$confirm) {
            Button(L("取消","Cancel"),role:.cancel){}
            Button(L("确认写入","Apply changes"),role:.destructive){m.finish(plan,files,chunks,write:true)}
        } message:{
            Text(impact+"\n"+L("请先保存编辑器内容并暂停其他写入。任务区间可能包含手改。上次写入可从「恢复备份」撤回。","Save your work and pause other writers. Task intervals may include manual edits. Restore Backup reverses the last write.")+"\n"+plan.root)
        }
    }
}
