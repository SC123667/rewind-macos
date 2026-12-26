import Foundation

// Use ranges from an untruncated zero-context diff. The preview is deliberately
// lossy, so never use its text as input to a write.
struct EditRange: Identifiable, Equatable {
    var old: Range<Int>
    var new: Range<Int>
    var id:Int {old.lowerBound}
    var label:String {
        "L\(old.lowerBound+1)   −\(old.count)   +\(new.count)"
    }
}
func linesOfData(_ data:Data)->[Data] {
    var lines=[Data](), start=0
    for i in data.indices where data[i]==10 {
        lines.append(data.subdata(in:start..<(i+1)));start=i+1
    }
    if start<data.count {lines.append(data.subdata(in:start..<data.count))}
    return lines
}
struct Patch {
    let before:[Data], after:[Data], edits:[EditRange]
    func applying(_ picked:Set<Int>) -> Data {
        var out=Data(), cursor=0
        for edit in edits where picked.contains(edit.id) {
            for line in before[cursor..<edit.old.lowerBound] {out.append(line)}
            for line in after[edit.new] {out.append(line)}
            cursor=edit.old.upperBound
        }
        for line in before[cursor...] {out.append(line)}
        return out
    }
}
extension History {
    func patch(_ from:String,_ to:String) throws -> Patch {
        let failure=Problem("无法安全分段，请按文件恢复。")
        let a=try blob(from),b=try blob(to)
        guard a.lazy.filter({$0==10}).prefix(50001).count<=50000,
              b.lazy.filter({$0==10}).prefix(50001).count<=50000 else {throw failure}
        let (rc,data)=try usingBlobs([from,to]){try tool("/usr/bin/diff",["-U","0"]+$0)}
        guard rc==1 else {throw failure}
        var edits=[EditRange]()
        let before=linesOfData(a),after=linesOfData(b)
        func range(_ token:Substring,_ end:Int,_ minimum:Int) throws -> Range<Int> {
            let parts=token.dropFirst().split(separator:",")
            guard let first=parts.first,let n=Int(first),let len=Int(parts.count==2 ? parts[1]:"1") else {throw failure}
            let offset=n-(len==0 ? 0:1)
            guard offset>=minimum,len>=0,offset<=end,len<=end-offset else {throw failure}
            return offset..<(offset+len)
        }
        for line in data.split(separator:10) where line.starts(with:[64,64,32]) {
            let parts=String(decoding:line,as:UTF8.self).split(separator:" ")
            guard parts.count>=3 else {throw failure}
            let old=try range(parts[1],before.count,edits.last?.old.upperBound ?? 0)
            let new=try range(parts[2],after.count,edits.last?.new.upperBound ?? 0)
            edits.append(EditRange(old:old,new:new))
        }
        let result=Patch(before:before,after:after,edits:edits)
        guard !edits.isEmpty,result.applying(Set(edits.map(\.id)))==b else {throw failure}
        return result
    }

    func selection(_ plan:Proposal, files:Set<String>, chunks:[String:Set<Int>]) throws -> Proposal {
        guard plan.mode == .undo else {return plan}
        var copy=plan
        copy.result=plan.current
        copy.conflicts=[]
        copy.approved=files
        for f in files {
            if let peer=plan.moves[f],!files.contains(peer) {throw Problem(L("请同时选择改名前后的两个文件","Select both sides of a rename"))}
        }
        let choices=Set(plan.paths)
        guard files.isSubset(of:choices) else {throw Problem("非法的文件路径")}
        for f in files {
            if let picked=chunks[f],let a=plan.current[f],let b=plan.result[f] {
                let change=try selectable(plan,f,a,b)
                guard picked.isSubset(of:Set(change.edits.map(\.id))) else {throw Problem("无法安全分段，请按文件恢复。")}
                copy.result[f]=try store(change.applying(picked))
            } else {copy.result[f]=plan.result[f]}
        }
        copy.diffs=plan.diffs.filter{files.contains($0.key)}
        return copy
    }
}

// Retain only directional hashes of complete replacement blocks. Match
// uniquely in the turn and in the proposed inverse, never on a path alone.
enum EditEvidence {
    static func token(_ old:Data,_ new:Data)->String {digest(old+Data([0])+new)}
    static func blocks(_ unified:String)->[String] {
        guard unified.utf8.count<=2_097_152 else {return []}
        var old=Data(),new=Data(),result=[String](),inside=false
        func flush(){
            if !old.isEmpty || !new.isEmpty {result.append(token(old,new))}
            old=Data();new=Data()
        }
        for line in unified.components(separatedBy:"\n") {
            if line.hasPrefix("@@ ") {flush();inside=true;continue}
            guard inside else {continue}
            if line.hasPrefix("-"){old.append(contentsOf:line.dropFirst().utf8);old.append(10)}
            else if line.hasPrefix("+"){new.append(contentsOf:line.dropFirst().utf8);new.append(10)}
            else if line.hasPrefix("\\") {return []}
            else {flush()}
        }
        flush()
        return result.count<=256 ? result:[]
    }
    static func matching(_ patch:Patch,_ evidence:[String])->Set<Int> {
        let counts=Dictionary(grouping:evidence,by:{$0})
        let tokens=Dictionary(grouping:patch.edits){edit in
            token(Data(patch.after[edit.new].joined()),Data(patch.before[edit.old].joined()))
        }
        return Set(tokens.compactMap{key,edits in
            edits.count==1 && counts[key]?.count==1 ? edits.first?.id:nil
        })
    }
}

extension Patch {
    // Adjacent human and tool replacements often appear in one diff hunk.
    // Expose one-to-one lines only if an individual replacement matches a
    // unique reported block. Whole-file reconstruction must remain identical.
    func separating(_ evidence:[String])->Patch {
        guard !evidence.isEmpty,edits.count<=256 else {return self}
        let known=Set(evidence)
        var ranges=[EditRange]()
        for e in edits {
            if e.old.count==e.new.count && (2...128).contains(e.old.count) {
                let whole=EditEvidence.token(Data(after[e.new].joined()),Data(before[e.old].joined()))
                let lines=zip(e.old,e.new).map{a,z in EditRange(old:a..<(a+1),new:z..<(z+1))}
                if !known.contains(whole) && lines.contains(where:{known.contains(EditEvidence.token(after[$0.new.lowerBound],before[$0.old.lowerBound]))}) {
                    ranges+=lines;continue
                }
            }
            ranges.append(e)
        }
        guard ranges.count>edits.count,ranges.count<=1024 else {return self}
        let value=Patch(before:before,after:after,edits:ranges)
        guard value.applying(Set(ranges.map(\.id)))==Data(after.joined()) else {return self}
        return value
    }
}

// Split only complete, aligned declarations with distinct names. A hint
// never grants attribution or changes which edits are trusted.
enum Declaration {
    static let head=try! NSRegularExpression(pattern:#"^\s*(?:(?:private|public|async|static|final|export|pub|open|override|mutating|internal)\s+)*(?:class|struct|func|def|fn|function|enum|interface|let|var|const|type)\s+([A-Za-z_]\w*)\b"#)
    static func name(_ data:Data)->String? {
        guard data.count<=4096 else {return nil}
        let s=String(decoding:data,as:UTF8.self)
        guard let match=head.firstMatch(in:s,range:NSRange(s.startIndex...,in:s)),let r=Range(match.range(at:1),in:s) else {return nil}
        return String(s[r])
    }
}
extension Patch {
    func symbol(_ edit:EditRange)->String? {
        let old=before[edit.old].prefix(8).compactMap(Declaration.name).first
        let new=after[edit.new].prefix(8).compactMap(Declaration.name).first
        if let old,let new,old != new {return old+" → "+new}
        return old ?? new
    }
    func separatingDeclarations()->Patch {
        guard edits.count<256 else{return self}
        var output=[EditRange]()
        for e in edits {
            if e.old.count==e.new.count && (2...64).contains(e.old.count) {
                let old=before[e.old].compactMap(Declaration.name)
                let new=after[e.new].compactMap(Declaration.name)
                if old==new && old.count==e.old.count && Set(old).count==old.count {
                    output+=zip(e.old,e.new).map{a,b in EditRange(old:a..<(a+1),new:b..<(b+1))}
                    continue
                }
            }
            output.append(e)
        }
        guard output.count>edits.count,output.count<=1024 else{return self}
        let p=Patch(before:before,after:after,edits:output)
        return p.applying(Set(output.map(\.id)))==Data(after.joined()) ? p:self
    }
}
