import Foundation

enum Mode:String,CaseIterable {
    case redo="恢复备份", undo="撤销这一轮", snapshot="还原整个快照", single="提取此文件"
}
extension History {
    func tool(_ executable:String, _ args:[String],indexFile:URL?=nil) throws ->(Int32,Data) {
        let p=Process(), pipe=Pipe()
        let temp=home.child("tmp")
        try temp.folder()
        p.executableURL=URL(fileURLWithPath:executable)
        p.currentDirectoryURL=temp
        p.arguments=args
        p.environment=["LC_ALL":"C","TMPDIR":temp.path+"/","HOME":temp.path,"PATH":"/usr/bin:/bin","GIT_CONFIG_NOSYSTEM":"1","GIT_CONFIG_GLOBAL":"/dev/null","GIT_CEILING_DIRECTORIES":home.path]
        if let indexFile {p.environment?["GIT_INDEX_FILE"]=indexFile.path}
        p.standardOutput=pipe
        p.standardError=FileHandle.nullDevice
        try p.run()
        let data=pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus,data)
    }
    func compare(_ old:String?,_ new:String?) throws -> Comparison {
        if old==new { return Comparison(status:"无内容变化") }
        let (rc,data)=try usingBlobs([old,new]) {try tool("/usr/bin/diff",["-U","4"]+$0)}
        if rc==0,old==nil || new==nil {return Comparison(status:old==nil ? "新增":"删除")}
        guard rc==1 else {throw Problem("无法读取版本差异")}
        let lines=String(decoding:data,as:UTF8.self).replacingOccurrences(of:"\r\n",with:"\n").split(separator:"\n",omittingEmptySubsequences:false).dropFirst(2)
        return Comparison(delta:lines.joined(separator:"\n"),
                          status:old==nil ? "新增" : new==nil ? "删除" : "修改",
                          plus:lines.filter{$0.first=="+"}.count, minus:lines.filter{$0.first=="-"}.count)
    }
    func proposal(_ b:Book, _ i:Int, _ mode:Mode, _ path:String) throws ->Proposal {
        guard b.frames.indices.contains(i),!b.frames.isEmpty else {throw Problem("请先选择快照")}
        let live=try scan(b.root,full:true).0
        let rules=try CaptureRules(b.root,settings())
        let after=b.frames[i].files.filter{rules.permitsExport($0.key)}
        var output=live,conflicts=[String]()
        switch mode {
        case .redo: return try reverse(b,live)
        case .snapshot: output=after
        case .single:
            guard rules.permitsExport(path),let key=after[path] ?? (i>0 ? b.frames[b.parent(i)].files[path]:nil) else {throw Problem("找不到所选文件")}
            output=[path:key]
        case .undo:
            guard i>0 else {throw Problem("起点之前没有版本")}
            let before=b.frames[b.parent(i)].files.filter{rules.permitsExport($0.key)}
            for f in changed(before,after) {
                if live[f]==before[f] {continue}
                if live[f]==after[f] {output[f]=before[f];continue}
                guard let now=live[f],let parent=after[f],let target=before[f] else {
                    conflicts.append(f);output[f]=before[f];continue
                }
                let (rc,data)=try usingBlobs([now,parent,target]){try tool("/usr/bin/git",["merge-file","-p"]+$0)}
                guard rc==0 else {
                    if rc>0 && rc<=127 {conflicts.append(f);output[f]=before[f];continue}
                    throw Problem("三方合并不可用，请检查 Xcode 命令行工具。")
                }
                output[f]=try store(data)
            }
        }
        var views=[String:Comparison]()
        let paths=mode == .single ? [path] : changed(live,output)
        for f in paths.prefix(1) {views[f]=try compare(live[f],output[f])}
        for f in paths.dropFirst() { views[f]=Comparison(status:live[f]==nil ? "新增":output[f]==nil ? "删除":"修改") }
        let plan=Proposal(current:live,result:output,conflicts:conflicts,name:mode.rawValue,diffs:views,root:b.root,mode:mode)
        return mode == .undo ? assess(b,i,plan):plan
    }
    func export(_ plan:Proposal,_ b:Book) throws -> URL {
        guard plan.root==b.root,plan.conflicts.isEmpty,!plan.result.isEmpty else { throw Problem("有冲突或没有可导出的文件。") }
        guard try scan(b.root,full:true).0==plan.current else {throw Problem("预览后项目已有变动。请重新生成预览。")}
        let rules=try CaptureRules(b.root,settings())
        guard plan.result.keys.allSatisfy(rules.permitsExport) else {throw Problem("排除规则已变化，请重新预览。")}
        let exports=home.child("Recovered")
        try exports.folder()
        guard exports.resolvingSymlinksInPath().path==exports.path else {throw Problem("导出路径异常")}
        let id=UUID().uuidString
        let tmp=exports.child("."+id)
        try fm.createDirectory(at:tmp,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer {try? fm.removeItem(at:tmp)}
        for (path,k) in plan.result {
            guard validPath(path) else {throw Problem("非法的文件路径")}
            let out=tmp.child(path)
            try out.deletingLastPathComponent().folder()
            try blob(k).write(to:out,options:.withoutOverwriting)
            guard digest(try Data(contentsOf:out))==k else {throw Problem("写入校验失败")}
        }
        let out=exports.child((b.root as NSString).lastPathComponent+"-"+String(id.prefix(8)))
        try fm.moveItem(at:tmp,to:out)
        return out
    }
}
