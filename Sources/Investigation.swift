import Foundation

struct Finding:Identifiable {
    var frame:Int
    var path:String
    var before:String
    var after:String
    var oldPath:String?=nil
    var id:String {"\(frame)/"+path}
}
// Lightweight block matching for named functions. This intentionally does
// not claim to parse nested language grammars, strings or comments.
func functionRows(_ text:String,_ symbol:String)->[String] {
    let name=NSRegularExpression.escapedPattern(for:symbol)
    let header=#"^\s*(?:(?:public|private|internal|static|async|export|open|pub|override|final|mutating|class)\s+)*(?:(?:func|fn|def|function)\s+"#+name+#"\b|(?:let|const|var)\s+"#+name+#"\s*=\s*(?:async\s*)?(?:\([^)]*\)|\w+)\s*=>)"#
    guard let re=try? NSRegularExpression(pattern:header,options:.caseInsensitive) else {return []}
    var result=[String](),indent:Int?,depth=0,opened=false,python=false
    for line in text.components(separatedBy:"\n") {
        let spaces=line.prefix(while:{$0==" " || $0=="\t"}).count
        if let margin=indent,python,spaces<line.count,spaces<=margin {indent=nil}
        if indent==nil {
            guard re.firstMatch(in:line,range:NSRange(line.startIndex...,in:line)) != nil else {continue}
            python=line.range(of:#"\bdef\s+"#,options:.regularExpression) != nil
            indent=spaces;depth=0;opened=false
        }
        result.append(line)
        if !python {
            for c in line {
                if c=="{" {depth+=1;opened=true}
                if c=="}" {depth-=1}
            }
            if (opened && depth<=0) || (!opened && (line.contains("=>") || line.hasSuffix(";"))) {indent=nil}
        }
    }
    return result
}
extension History {
    func search(_ b:Book,_ query:String,_ scope:ClosedRange<Int>,regex:Bool=false,functions:Bool=false,source:String="",pathFilter:String="",limit:Int=300) throws ->[Finding] {
        let pattern=regex ? try NSRegularExpression(pattern:query,options:[.caseInsensitive]):nil
        guard !query.isEmpty,scope.lowerBound>=0,scope.upperBound<b.frames.count else {return []}
        let rules=try CaptureRules(b.root,settings())
        // One search owns an immutable rule set. Recheck it on the next query.
        var permitted=[String:Bool]()
        func canSearch(_ path:String)->Bool {
            if let answer=permitted[path]{return answer}
            let allow=rules.permitsExport(path) && (pathFilter.isEmpty || path.localizedCaseInsensitiveContains(pathFilter))
            permitted[path]=allow
            return allow
        }
        var versions=[(Int,String,String?,String?)](), keys=Set<String>()
        var moves=[String:String]()
        let anchors=b.frames.contains{$0.startID != nil} ? Dictionary(b.frames.enumerated().map{($0.element.id,$0.offset)},uniquingKeysWith:min):[:]
        for i in scope {
            let f=b.frames[i]
            if !source.isEmpty && f.turn?.clientName != source {continue}
            let base=f.startID.flatMap{anchors[$0]}.flatMap{$0<i ? $0:nil} ?? (i-1)
            var deleted=[String:[String]]()
            if i>0 {
                let parent=b.frames[base]
                for name in f.touched where f.key(name)==nil && rules.permitsExport(name) {
                    if let k=parent.key(name){deleted[k,default:[]].append(name)}
                }
            }
            for name in f.touched where canSearch(name) {
                let old=i==0 ? nil:b.frames[base].key(name), new=f.key(name)
                if old==new {continue}
                if old==nil,let new,let previous=deleted[new],previous.count==1 {moves["\(i)/"+name]=previous[0]}
                versions.append((i,name,old,new))
                if let old {keys.insert(old)}
                if let new {keys.insert(new)}
            }
        }
        let db=try Database(database(b.root))
        var matches=keys
        if pattern==nil,query.count>=3,!query.utf8.contains(0) {
            // Contentless trigram index. Never index prompts, excluded files or paths.
            try db.transaction {
                try db.sql("CREATE TABLE IF NOT EXISTS hashes (key TEXT UNIQUE NOT NULL)")
                try db.sql("CREATE VIRTUAL TABLE IF NOT EXISTS contents USING fts5(body,tokenize='trigram',content='')")
                var existing=Set<String>()
                try db.sql("SELECT key FROM hashes"){existing.insert($0[0])}
                for key in keys.subtracting(existing) {
                    let text=String(decoding:try blob(key),as:UTF8.self)
                    try db.sql("INSERT INTO hashes VALUES(?)",[key])
                    try db.sql("INSERT INTO contents(rowid,body) VALUES(last_insert_rowid(),?)",[text])
                }
            }
            matches=[]
            let term="\""+query.replacingOccurrences(of:"\"",with:"\"\"")+"\""
            try db.sql("SELECT hashes.key FROM hashes JOIN contents ON contents.rowid=hashes.rowid WHERE contents MATCH ?",[term]){matches.insert($0[0])}
        }
        var excerpts=[String:[String]](),out=[Finding]()
        func found(_ key:String?) throws ->[String] {
            guard let key,matches.contains(key) else {return []}
            if let hit=excerpts[key] {return hit}
            let text=String(decoding:try blob(key),as:UTF8.self)
            let lines=functions ? functionRows(text,query):text.components(separatedBy:"\n").filter{line in
                if let pattern {return pattern.firstMatch(in:line,range:NSRange(line.startIndex...,in:line)) != nil}
                return line.localizedCaseInsensitiveContains(query)
            }
            excerpts[key]=lines
            return lines
        }
        for (i,path,a,z) in versions.reversed() {
            let left=try found(a),right=try found(z)
            guard left != right else {continue}
            let n=zip(left,right).prefix(while:{$0==$1}).count
            func sample(_ rows:[String])->String {n<rows.count ? String(rows[n].prefix(240)):"—"}
            out.append(Finding(frame:i,path:path,before:sample(left),after:sample(right),oldPath:moves["\(i)/"+path]))
            if out.count>=limit {break}
        }
        return out
    }

    // Undo the net changes in (A,B] against today's files. Never replace
    // unrelated paths with a historic tree.
    func interval(_ b:Book,_ a:Int,_ end:Int?) throws ->Proposal {
        guard b.frames.indices.contains(a),end.map({$0>a && b.frames.indices.contains($0)}) ?? true else {throw Problem("Invalid range")}
        var range=b
        if let end {range.frames=Array(range.frames.prefix(end+1))}
        else {
            let tree=try scan(b.root,full:true).0
            range.frames.append(Frame(id:UUID().uuidString,date:Date(),title:"",files:tree,touched:changed(b.frames[a].files,tree),skipped:0,kind:"Live",branch:branch(b.root)))
        }
        let i=range.frames.count-1
        range.frames[i].startID=b.frames[a].id
        var plan=try proposal(range,i,.undo,"")
        plan.name=L("撤销区间改动","Undo range")
        if end==nil,plan.current != range.frames[i].files {throw Problem("预览后项目已有变动。请重新生成预览。")}
        let rules=try CaptureRules(b.root,settings())
        plan.baseline=b.frames[a].files.filter{rules.permitsExport($0.key)}
        plan.endpoint=range.frames[i].files.filter{rules.permitsExport($0.key)}
        return plan
    }

    func gitPatch(_ root:String,_ old:Tree,_ new:Tree) throws ->Data {
        let rules=try CaptureRules(root,settings())
        var data=Data()
        func add(_ line:String){data.append(Data((line+"\n").utf8))}
        for f in changed(old,new) where rules.permitsExport(f) {
            guard !f.contains(where:{$0.isNewline || $0=="\t" || $0=="\"" || $0=="\\"}),!f.hasPrefix("-") else {throw Problem("非法的文件路径")}
            let a=old[f],z=new[f]
            add("diff --git a/"+f+" b/"+f)
            if a==nil {add("new file mode 100644")}
            if z==nil {add("deleted file mode 100644")}
            let (code,raw)=try usingBlobs([a,z]) {names in
                try tool("/usr/bin/diff",["-U","3","-L",a==nil ? "/dev/null":"a/"+f,"-L",z==nil ? "/dev/null":"b/"+f]+names)
            }
            guard code==1 || (code==0 && (a==nil || z==nil)) else {throw Problem("无法读取版本差异")}
            data.append(raw)
        }
        guard !data.isEmpty else {throw Problem("没有可应用的变化")}
        return data
    }

    func branch(_ root:String)->String? {
        let git=URL(fileURLWithPath:root).child(".git")
        guard git.exists,git.resolvingSymlinksInPath().path==git.path else {return nil}
        var directory=git
        if let attrs=try? git.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey]),attrs.isRegularFile==true,(attrs.fileSize ?? Int.max)<=4096,
           let data=try? String(contentsOf:git,encoding:.utf8),data.hasPrefix("gitdir: ") {
            directory=URL(fileURLWithPath:String(data.dropFirst(8)).trimmingCharacters(in:.newlines),relativeTo:git.deletingLastPathComponent()).standardizedFileURL
        }
        let head=directory.child("HEAD")
        guard head.resolvingSymlinksInPath().path==head.path,
              let attrs=try? head.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey]),attrs.isRegularFile==true,(attrs.fileSize ?? Int.max)<1024,
              let line=try? String(contentsOf:head,encoding:.utf8).trimmingCharacters(in:.newlines),
              line.hasPrefix("ref: refs/heads/") || ([40,64].contains(line.count) && line.allSatisfy({$0.isHexDigit})) else {return nil}
        return line.replacingOccurrences(of:"ref: refs/heads/",with:"")
    }

    func assess(_ b:Book,_ i:Int,_ input:Proposal)->Proposal {
        var p=input
        p.context=branch(b.root)
        let a=b.parent(i),frame=b.frames[i]
        let baseline=b.frames[a].files
        p.baseline=baseline;p.endpoint=frame.files
        let overlap=frame.turn?.overlap==true
        let uncertain=frame.turn.map{$0.state=="已中断" || $0.origin.contains("延迟") || $0.origin.contains("中途")} ?? false
        p.git=gitPoint(b.root)
        let switched=b.frames[a...i].contains{$0.branch != p.context || ($0.git != nil && $0.git != p.git)}
        let observed=Set(b.frames[(a+1)..<i].filter{$0.kind=="自动" || $0.kind=="手动"}.flatMap(\.touched))
        var concurrent=[String:[String]]()
        for j in b.frames.indices where j != i && b.frames[j].turn != nil && b.frames[j].kind != "任务起点" && j>a && b.parent(j)<i {
            for f in b.frames[j].touched {concurrent[f,default:[]].append("#"+String(j+1)+" "+b.frames[j].displayTitle)}
        }
        for f in p.paths {
            if switched {p.caution[f]=L("分支已切换","Branch changed")}
            else if let titles=concurrent[f] {p.caution[f]=L("涉及其他任务","Shared with another task")+" · "+titles.joined(separator:" / ")}
            else if overlap || uncertain {p.caution[f]=L("任务归属不确定","Uncertain task boundary")}
            else if frame.turn != nil && b.frames[(a+1)..<i].contains(where:{$0.kind=="手动" && $0.touched.contains(f)}) {p.caution[f]=L("含手动快照","Includes manual snapshot")}
            else if let evidence=frame.turn?.evidence?[f],!evidence.isEmpty,
                    !p.conflicts.contains(f),let a=p.current[f],let z=p.result[f],let original=try? patch(a,z) {
                let edits=original.separating(evidence)
                p.evidence[f]=evidence
                let matches=EditEvidence.matching(edits,evidence)
                p.matchingEdits[f]=matches
                if original.edits.count != edits.edits.count || matches.count != edits.edits.count || matches.count != evidence.count || observed.contains(f) {
                    p.caution[f]=L("混合修改，请核对匹配片段","Mixed edits · Check matching hunks")
                }
            }
            else if frame.turn != nil && (observed.contains(f) || !(frame.turn?.reported ?? []).contains(f)) {
                p.caution[f]=observed.contains(f) ? L("任务期间有独立保存，逐段核对","Saved during task · Review each edit"):L("只有时间关联，来源待确认","Timing only · Review source")
            }
            else if frame.turn != nil {
                p.caution[f]=L("只确认了路径，请核对内容","Path only · Review content")
            }
            if p.current[f] != frame.key(f) {
                p.later.insert(f)
                if !p.conflicts.contains(f),let a=baseline[f],let z=p.result[f],a != z,let keep=try? patch(a,z) {
                    p.preserved[f]=keep.edits.reduce(0){$0+$1.new.count}
                }
            }
        }
        // Pair unique exact renames. Neither half may be silently applied alone.
        let removed=Dictionary(grouping:p.paths.filter{p.result[$0]==nil},by:{p.current[$0] ?? ""})
        let added=Dictionary(grouping:p.paths.filter{p.current[$0]==nil},by:{p.result[$0] ?? ""})
        for (k,items) in removed where items.count==1 && added[k]?.count==1 {
            let from=items[0],to=added[k]![0]
            p.moves[from]=to;p.moves[to]=from
            if let reason=p.caution[from] ?? p.caution[to] {p.caution[from]=reason;p.caution[to]=reason}
        }
        return p
    }
}
extension Proposal {
    var suggested:Set<String> {Set(paths).subtracting(conflicts).subtracting(caution.keys)}
    func origin(_ f:String)->String {
        if let reason=caution[f] {return reason}
        if let name=moves[f] {return "↔ "+name}
        if let verified=matchingEdits[f],!verified.isEmpty {return L("已匹配 \(verified.count) 个片段","\(verified.count) matched hunks")}
        if later.contains(f) {return L("有后续编辑","Later edits")}
        return tr(diffs[f]?.status ?? "")
    }
}

extension History {
    // Map current lines only when the exact saved content is available.
    func hunkSources(_ b:Book,_ f:String,_ key:String,_ patch:Patch)->[Int:String] {
        guard b.frames.last?.key(f)==key,
              let rows=try? trace(b,b.frames.count-1,f) else {return [:]}
        var result=[Int:String]()
        for e in patch.edits where !e.old.isEmpty && e.old.upperBound<=rows.count {
            let lines=rows[e.old], ids=Set(lines.compactMap(\.frame))
            if ids.count==1,let i=ids.first,!lines.contains(where:{$0.uncertain}) {
                result[e.id]=L("推断","Likely")+" · #"+String(i+1)+" "+b.frames[i].displayTitle
            } else {result[e.id]=L("来源不确定","Uncertain origin")}
        }
        return result
    }
}
