import Foundation

struct TraceLine: Identifiable {
    let id:Int
    let text:String
    let frame:Int?
    let uncertain:Bool
}

struct Diagnostics {
    var verified=0
    var broken=0
    var missingLogs=false
    var writable=false
    var changedCount:Int?
    var issue:String?
    var backup:Recovery?
    var timestamp=Date()
    var free:Int64?
    var upgradeCopies=0
    var interrupted=0
    var sqliteOK=false
}
extension History {
    func diagnose(_ b:Book,logs:URL) -> Diagnostics {
        var report=Diagnostics()
        report.free=(try? home.resourceValues(forKeys:[.volumeAvailableCapacityKey]).volumeAvailableCapacity).map(Int64.init)
        report.upgradeCopies=(try? fm.contentsOfDirectory(atPath:home.child(".Upgrades").path).filter{$0.hasPrefix("Before-")}.count) ?? 0
        report.interrupted=b.frames.filter{$0.turn?.state=="已中断" && $0.kind != "任务起点"}.count
        report.sqliteOK=(try? integrity(b.root)) != nil
        report.missingLogs = !fm.isReadableFile(atPath:logs.path) || (try? logs.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) != true
        report.writable=fm.isWritableFile(atPath:home.path)
        let files=b.frames.last?.files ?? [:]
        for key in Set(files.values) {
            do {_=try blob(key);report.verified+=1}
            catch {report.broken+=1}
        }
        do {
            report.backup=try lastRecovery(b.root)
            let tree=try scan(b.root,full:true).0
            report.changedCount=changed(tree,files).count
        } catch {report.issue=error.localizedDescription}
        return report
    }

    // Trace surviving lines backwards through chronological file revisions.
    // Attribute a checkpoint to a covering task interval only when unambiguous.
    func trace(_ b:Book,_ selected:Int,_ path:String) throws -> [TraceLine] {
        guard b.frames.indices.contains(selected),let key=b.frames[selected].key(path) else {
            throw Problem("此版本没有可溯源的文件。")
        }
        let data=try blob(key)
        guard data.lazy.filter({$0==10}).prefix(5001).count<=5000 else {throw Problem("溯源支持最多 5,000 行。")}
        let lines=linesOfData(data)
        var positions=Array(lines.indices), source=Array<Int?>(repeating:nil,count:lines.count)
        var revisions=0
        for i in stride(from:selected,through:0,by:-1) {
            let current=b.frames[i].key(path)
            let old=i==0 ? nil : b.frames[i-1].key(path)
            if current==old {continue}
            if revisions>=80 || positions.allSatisfy({$0<0}) {break}
            revisions+=1
            guard let old,let current else {
                for n in positions.indices where positions[n]>=0 {source[n]=i}
                break
            }
            let changes=try patch(old,current).edits
            var block=0,shift=0
            for n in positions.indices where positions[n]>=0 {
                let p=positions[n]
                while block<changes.count && changes[block].new.upperBound<=p {
                    shift+=changes[block].old.count-changes[block].new.count
                    block+=1
                }
                if block<changes.count,changes[block].new.contains(p) {
                    positions[n] = -1;source[n]=i
                } else {positions[n]+=shift}
            }
        }
        var ranges=[(Int,Int)]()
        for i in 1..<(selected+1) where b.frames[i].turn != nil && b.frames[i].kind != "任务起点" && b.frames[i].touched.contains(path) {
            ranges.append((b.parent(i),i))
        }
        return lines.indices.map { n in
            let text=String(decoding:lines[n],as:UTF8.self).trimmingCharacters(in:.newlines)
            let matches=ranges.filter { interval in source[n].map{$0>interval.0 && $0<=interval.1} ?? false }
            let index=matches.count==1 ? matches[0].1:source[n]
            let uncertain=matches.count>1 || index.map { i in
                let t=b.frames[i].turn
                return t?.overlap==true || t?.origin.contains("延迟")==true || t?.origin.contains("中途")==true || b.frames[i].kind=="任务起点"
            } ?? true
            return TraceLine(id:n+1,text:text,frame:index,uncertain:uncertain)
        }
    }
}
