import Foundation

struct Checks {
    static let demo="grep -q 'refreshInterval = 180' Forecast.swift"
    static let palette="grep -q 'Color.indigo' Palette.swift && grep -q 'Polar Lights' Palette.swift"
    static let plans=[("Package.swift","swift test"),("package.json","npm test"),("pyproject.toml","python3 -m pytest"),("requirements.txt","python3 -m pytest"),("Cargo.toml","cargo test"),("go.mod","go test -v ./...")]
    static func suggested(_ files:Tree)->String {
        if let plan=plans.first(where:{files[$0.0] != nil}) {return plan.1}
        return files.keys.contains(where:{$0.hasSuffix(".xcodeproj/project.pbxproj")}) ? "xcodebuild test" : ""
    }
    static func plan(_ b:Book,_ v:History)->String {
        if b.root==v.demo.path {return demo}
        return (try? v.recipe(b.root)) ?? suggested(b.frames.last?.files ?? [:])
    }
}
struct CheckResult {
    let passed:Bool
    let message:String
    let duration:Double
    var report:TestReport?=nil
    var label:String {(report.map{message+" · "+$0.summary} ?? message)+"  ·  "+String(format:"%.2f s",duration)}
}
struct Verification {
    let before:CheckResult,after:CheckResult
    var changedTests=false
    var trusted:Bool {after.passed && !changedTests && before.report?.total==after.report?.total}
    var title:String {
        if changedTests {return L("测试或构建文件有变动，请单独核对","Tests or build inputs changed. Review separately.")}
        if before.report?.total != after.report?.total {return L("测试数量不同或缺少报告，无法确认","Test counts differ or a report is missing")}
        if !after.passed {return before.passed ? L("撤销后检查失败","Regression after undo"):L("两份副本均未通过","Both checks failed")}
        return before.passed ? L("两份副本均通过","Both checks passed"):L("撤销后通过","Passed after undo")
    }
}
extension RegressionRun {
    func check(_ v:History,_ b:Book,_ i:Int,_ command:String,assets:Bool=false,repeats:Int=1,timeout:Double=90)throws->CheckResult {
        var value:Bool?,elapsed=0.0,prior:TestReport?
        guard (1...5).contains(repeats),(1...600).contains(timeout) else {throw Problem("Invalid check limits")}
        for _ in 0..<repeats {
            let ok=try probe(v,b,i,command,timeout:timeout,assets:assets)
            if let value,value != ok || prior != report {throw Problem(L("结果不稳定，无法判定","Flaky result. Check is inconclusive."))}
            value=ok;prior=report;elapsed+=runtime
        }
        return CheckResult(passed:value==true,message:summary,duration:elapsed,report:prior)
    }
    // No user command receives a path to the working tree. Commands still
    // run as the current user. Recheck the live tree after both probes.
    func verify(_ v:History,_ p:Proposal,_ cmd:String,assets:Bool=false,repeats:Int=1,timeout:Double=90,progress:((String)->Void)?=nil)throws->Verification {
        guard !cmd.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,p.conflicts.isEmpty,p.current != p.result,
              try v.scan(p.root,full:true,inspect:true).0==p.current else {throw Problem(L("选择为空或预览已过期","No changes or stale preview"))}
        if assets && (p.git==nil || v.gitPoint(p.root) != p.git){throw Problem("Refresh Git context")}
        var pair=Book(root:p.root)
        for tree in [p.current,p.result] {
            pair.frames.append(Frame(id:UUID().uuidString,date:Date(),title:"",files:tree,touched:[],skipped:0,kind:"Verify",git:p.git))
            guard try v.snapshotFiles(pair,pair.frames.count-1)==tree else {throw Problem("Coverage changed. Refresh the preview.")}
        }
        progress?(L("正在验证当前版本","Checking current files"))
        let a=try check(v,pair,0,cmd,assets:assets,repeats:repeats,timeout:timeout)
        progress?(L("正在验证所选修改","Checking proposed files"))
        let z=try check(v,pair,1,cmd,assets:assets,repeats:repeats,timeout:timeout)
        guard !cancelled,(!assets || p.git==v.gitPoint(p.root)),try v.scan(p.root,full:true,inspect:true).0==p.current else {throw Problem(L("检查期间项目已变动","Project changed during verification"))}
        return Verification(before:a,after:z,changedTests:!v.verificationRisks(p).isEmpty)
    }
}
struct ReviewNote:Identifiable {
    var id:String {title+path}
    let title:String,path:String
    var label:String {path.isEmpty ? title:title+"  ·  "+path}
}
extension History {
    func recipeURL(_ root:String)->URL {home.child("Checks").child(digest(Data(root.utf8))+".txt")}
    func recipe(_ root:String)throws->String {try String(contentsOf:recipeURL(root),encoding:.utf8)}
    func saveRecipe(_ root:String,_ cmd:String)throws {
        let file=recipeURL(root)
        if cmd.isEmpty {if file.exists {try fm.removeItem(at:file)};return}
        guard cmd.utf8.count<=4096,!possibleSecret(cmd) else {throw Problem(L("命令过长或疑似含有密钥","Command too long or may contain a secret"))}
        try file.deletingLastPathComponent().folder()
        try Data(cmd.utf8).write(to:file,options:.atomic)
    }
    func risks(_ before:Tree,_ after:Tree,inspectReferences:Bool=false)throws->[ReviewNote] {
        let paths=changed(before,after)
        var rows=[ReviewNote]()
        let removed=paths.filter{after[$0]==nil}
        if removed.count>=5 {rows.append(ReviewNote(title:L("批量删除","Bulk deletion"),path:String(removed.count)))}
        if paths.count>=40 {rows.append(ReviewNote(title:L("大范围修改","Large change"),path:String(paths.count)))}
        let declarations=try NSRegularExpression(pattern:#"\b(?:class|struct|enum|protocol|func|function|def|fn|let|const|var|interface|type)\s+([A-Za-z_]\w{2,})"#)
        func symbols(_ s:String)->Set<String>{
            Set(declarations.matches(in:s,range:NSRange(s.startIndex...,in:s)).compactMap{Range($0.range(at:1),in:s).map{String(s[$0])}})
        }
        var missing=Set<String>(),budget=8*1024*1024
        for f in paths.prefix(300) {
            let name=(f as NSString).lastPathComponent.lowercased()
            func note(_ t:String){rows.append(ReviewNote(title:t,path:f))}
            if ["package.json","package.swift","package.resolved","cargo.toml","go.mod","pyproject.toml","requirements.txt","podfile","makefile","dockerfile","jenkinsfile","package-lock.json"].contains(name) || name.hasSuffix(".lock") || name.hasSuffix(".entitlements") {note(L("依赖或配置变更","Dependency or config change"))}
            if ["auth","permission","login","credential","security"].contains(where:name.contains){note(L("涉及认证或权限","Authentication or permissions"))}
            if after[f]==nil && (f.lowercased().contains("test") || name.contains("spec.")){note(L("测试文件被移除","Test file removed"))}
            guard let old=before[f],budget>0 else {continue}
            let a=try blob(old),b=try after[f].map{try blob($0)} ?? Data()
            budget-=a.count+b.count
            if a.count>=256 && b.count*5<=a.count {note(L("内容减少至少 80%","Content shrank by at least 80%"))}
            if inspectReferences {missing.formUnion(symbols(String(decoding:a,as:UTF8.self)).subtracting(symbols(String(decoding:b,as:UTF8.self))))}
        }
        if paths.count>300 || budget<=0 {rows.append(ReviewNote(title:L("部分文件未深入检查","Partial scan"),path:""))}
        if inspectReferences && !missing.isEmpty {
            let names=Set(missing.sorted().prefix(32))
            let re=try NSRegularExpression(pattern:"\\b("+names.map(NSRegularExpression.escapedPattern).joined(separator:"|")+")\\b")
            var count=0
            for path in after.keys.sorted() {
                if count>=500 || budget<=0 {rows.append(ReviewNote(title:L("引用检查范围有限","Partial reference scan"),path:""));break}
                let bytes=try blob(after[path]!)
                budget-=bytes.count;count+=1
                let text=String(decoding:bytes,as:UTF8.self)
                if let hit=re.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)),let range=Range(hit.range,in:text) {
                    rows.append(ReviewNote(title:L("可能仍引用 ","Possible reference to ")+String(text[range]),path:path))
                }
            }
        }
        return rows
    }
}

// Requests carry only a digest of the active folder and a short label.
// The GUI always resolves its own project. It never accepts paths or commands.
struct SnapshotTicket:Codable {
    let target:String,label:String,created:Date
    static func request(_ v:History,_ root:String,_ title:String)throws->Int {
        let dir=v.home.child("Requests")
        guard v.recorded(root),dir.resolvingSymlinksInPath().path==dir.path else {throw Problem("Open this project in Rewind first")}
        try dir.folder()
        let id=UUID().uuidString,file=dir.child(id+".request"),reply=dir.child(id+".reply")
        defer {try? fm.removeItem(at:file);try? fm.removeItem(at:reply)}
        try JSONEncoder().encode(Self(target:digest(Data(root.utf8)),label:String(title.prefix(80)),created:Date())).write(to:file,options:.atomic)
        for _ in 0..<240 {
            if let data=try? Chronicle.file(dir,id+".reply",16),let n=Int(String(decoding:data,as:UTF8.self)){
                guard n>0 else {throw Problem("Select this project in Rewind and resume recording.")}
                return n
            }
            Thread.sleep(forTimeInterval:0.05)
        }
        throw Problem("Recorder did not confirm. Check history before retrying.")
    }
    static func service(_ v:History,_ root:String)throws->Book? {
        let dir=v.home.child("Requests")
        guard dir.exists,dir.resolvingSymlinksInPath().path==dir.path else {return nil}
        for name in try fm.contentsOfDirectory(atPath:dir.path) where name.hasSuffix(".request") {
            let id=String(name.dropLast(8))
            guard UUID(uuidString:id) != nil else {continue}
            let url=dir.child(name)
            defer {try? fm.removeItem(at:url)}
            guard let data=try? Chronicle.file(dir,name,4096),let ticket=try? JSONDecoder().decode(Self.self,from:data),
                  abs(ticket.created.timeIntervalSinceNow)<10 else {continue}
            let reply=dir.child(id+".reply"),settings=try v.settings()
            guard !root.isEmpty,root != v.demo.path,v.recorded(root),digest(Data(root.utf8))==ticket.target,
                  !settings.excludes(root),!(settings.muted ?? []).contains(root) else {
                try Data("0".utf8).write(to:reply,options:.withoutOverwriting)
                continue
            }
            let b=try v.capture(v.book(URL(fileURLWithPath:root)),String(ticket.label.prefix(80)),kind:"手动",full:true)
            try Data(String(b.frames.count).utf8).write(to:reply,options:.withoutOverwriting)
            return b
        }
        return nil
    }
}



struct QuickHit:Identifiable {
    var title:String,detail:String,icon:String
    var root="",frame="",path="",action=""
    var id:String {action+"\n"+root+"\n"+frame+"\n"+path}
}
extension History {
    func quickFind(_ text:String,_ current:Book,_ projects:[String],limit:Int=32) throws->[QuickHit] {
        var terms=[String](),filter=[String:String]()
        for token in text.split(separator:" ") {
            let bits=token.split(separator:":",maxSplits:1)
            if bits.count==2 && ["project","client","file","date","code","func"].contains(bits[0].lowercased()){
                filter[bits[0].lowercased()]=String(bits[1])
            } else {terms.append(String(token))}
        }
        let roots=filter["project"].map{key in
            ([current.root]+projects.filter{$0 != current.root}).filter{($0 as NSString).lastPathComponent.localizedCaseInsensitiveContains(key)}
        } ?? [current.root]
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"en_US_POSIX");formatter.dateFormat="yyyy-MM-dd"
        var rows=[QuickHit]()
        for root in roots.prefix(limit>32 ? 64:12) where !root.isEmpty {
            let b=root==current.root ? current:try book(URL(fileURLWithPath:root))
            if b.frames.isEmpty {continue}
            var hits=[Int:String]()
            if let query=filter["code"] ?? filter["func"] {
                for hit in try search(b,query,0...(b.frames.count-1),functions:filter["func"] != nil,pathFilter:filter["file"] ?? "",limit:max(100,limit*4)) {hits[hit.frame]=hit.path}
            }
            for i in b.frames.indices.reversed() {
                let f=b.frames[i]
                if filter["code"] != nil || filter["func"] != nil {if hits[i]==nil {continue}}
                if let client=filter["client"],f.turn?.clientName.lowercased() != client.lowercased(){continue}
                if let date=filter["date"],!formatter.string(from:f.date).hasPrefix(date){continue}
                let file=filter["file"].flatMap{key in f.touched.first{$0.localizedCaseInsensitiveContains(key)}}
                if filter["file"] != nil && file==nil {continue}
                if !terms.allSatisfy({key in f.displayTitle.localizedCaseInsensitiveContains(key) || f.turn?.prompt.localizedCaseInsensitiveContains(key)==true || f.touched.contains{$0.localizedCaseInsensitiveContains(key)}}){continue}
                let path=hits[i] ?? file ?? f.touched.first{p in terms.contains{p.localizedCaseInsensitiveContains($0)}} ?? f.touched.first ?? ""
                rows.append(QuickHit(title:f.displayTitle,detail:(root as NSString).lastPathComponent+"   ·   #\(i+1)   "+path,icon:"clock.arrow.circlepath",root:root,frame:f.id,path:path))
                if rows.count>=limit {return rows}
            }
        }
        return rows
    }
}

extension History {
    func auditBatch(_ b:Book)throws {
        guard !b.frames.isEmpty else {return}
        var n=auditPositions[b.root,default:0]%b.frames.count
        var seen=Set<String>()
        for _ in 0..<min(32,b.frames.count) {
            let f=b.frames[n]
            for path in f.touched {
                if let key=f.key(path),seen.insert(key).inserted {_=try blob(key)}
            }
            n=(n+1)%b.frames.count
            if seen.count>=128 {break}
        }
        auditPositions[b.root]=n
    }
}
