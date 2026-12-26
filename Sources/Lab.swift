import Foundation
import Darwin

struct TrialInfo:Codable,Identifiable {
    let path:String,root:String,frame:String
    let identity:String
    let linked:Bool
    var id:String {path}
    static func identity(_ url:URL)->String? {
        guard url.path==url.resolvingSymlinksInPath().path,let a=try? fm.attributesOfItem(atPath:url.path),
              a[.type] as? FileAttributeType == .typeDirectory,let disk=a[.systemNumber],let file=a[.systemFileNumber] else {return nil}
        return "\(disk):\(file)"
    }
    func details()->String {
        guard valid else {return L("不可用","Unavailable")}
        let dir=URL(fileURLWithPath:path)
        var bytes:Int64=0
        var date=Date.distantPast
        let keys:Set<URLResourceKey>=[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey,.contentModificationDateKey]
        guard let it=fm.enumerator(at:dir,includingPropertiesForKeys:Array(keys)) else {return "—"}
        var count=0
        for case let f as URL in it {
            count+=1
            if count>50000 {return "≥ "+Storage.size(bytes)}
            if let a=try? f.resourceValues(forKeys:keys),a.isRegularFile==true,a.isSymbolicLink != true {
                bytes+=Int64(a.fileSize ?? 0);date=max(date,a.contentModificationDate ?? .distantPast)
            }
        }
        return Storage.size(bytes)+(date == .distantPast ? "":" · "+date.formatted(date:.abbreviated,time:.shortened))
    }
    var valid:Bool {Self.identity(URL(fileURLWithPath:path))==identity}
}
extension History {
    var trialList:URL {home.child("trials.json")}
    func trials()throws->[TrialInfo] {
        guard trialList.exists else {return []}
        return try JSONDecoder().decode([TrialInfo].self,from:Data(contentsOf:trialList))
    }
    func saveTrials(_ list:[TrialInfo])throws {
        try JSONEncoder().encode(list).write(to:trialList,options:.atomic)
    }
    func rememberTrial(_ url:URL,_ b:Book,_ i:Int,_ linked:Bool)throws {
        guard let id=TrialInfo.identity(url) else {throw Problem("Cannot identify trial directory")}
        var items=try trials()
        items.insert(TrialInfo(path:url.path,root:b.root,frame:b.frames[i].id,identity:id,linked:linked),at:0)
        try saveTrials(items)
    }
    func mergeTrial(_ item:TrialInfo,_ b:Book)throws->Proposal {
        guard item.valid,b.root==item.root,let start=b.frames.first(where:{$0.id==item.frame}) else {throw Problem("Trial moved or source snapshot expired")}
        let trial=try scan(item.path,full:true).0
        let rules=try CaptureRules(b.root,settings())
        let base=start.files.filter{rules.permitsExport($0.key)}
        let modified=trial.filter{rules.permitsExport($0.key)}
        // Invert the comparison so the ordinary three-way undo engine applies
        // only edits made inside the trial. All paths require explicit review.
        var pair=Book(root:b.root)
        pair.frames=[Frame(id:"trial",date:Date(),title:"",files:modified,touched:[],skipped:0,kind:"Trial",branch:branch(b.root),git:gitPoint(b.root)),
                     Frame(id:"base",date:Date(),title:"",files:base,touched:changed(base,modified),skipped:0,kind:"Base",branch:branch(b.root),git:gitPoint(b.root))]
        var plan=try proposal(pair,1,.undo,"")
        plan.name=L("合并试用修改","Merge trial edits")
        for path in plan.paths {plan.caution[path]=L("试用目录修改，请核对","Review trial change")}
        return plan
    }
    // Only copy regular, allowlisted resources from an immutable commit.
    func resources(_ b:Book,_ index:Int,to dest:URL?)throws->Int {
        guard let point=b.frames[index].git,point.top==b.root,gitPoint(b.root)?.identity==point.identity,
              [40,64].contains(point.commit.count),point.commit.allSatisfy({$0.isHexDigit}) else {throw Problem("Git root and recorded commit required")}
        let rules=try CaptureRules(b.root,settings())
        let records=try gitRead(b.root,["ls-tree","-rlz",point.commit])
        let allowed=Set("png jpg jpeg gif webp icns ico ttf woff woff2 otf svg pdf mp3 wav".split(separator:" ").map(String.init))
        var size=0,count=0
        for entry in records.split(separator:0) {
            guard let line=String(data:entry,encoding:.utf8),let tab=line.firstIndex(of:"\t") else {continue}
            let meta=line[..<tab].split(separator:" "),name=String(line[line.index(after:tab)...])
            guard meta.count==4,meta[0]=="100644",meta[1]=="blob",let n=Int(meta[3]),n>=0,n<=16777216,
                  allowed.contains((name as NSString).pathExtension.lowercased()),rules.permitsExport(name),
                  !name.split(separator:"/").contains(where:{$0.hasPrefix(".") || omit.contains($0.lowercased())}) else {continue}
            size+=n;count+=1
            guard size<=268435456,count<=1000 else {throw Problem("Resource limit exceeded")}
            if let dest {
                let target=dest.child(name)
                guard target.resolvingSymlinksInPath().path==target.path,!target.exists else {throw Problem("Unsafe resource location")}
                let bytes=try gitRead(b.root,["cat-file","blob",String(meta[2])])
                guard bytes.count==n else {throw Problem("Unexpected resource size")}
                try target.deletingLastPathComponent().folder()
                try bytes.write(to:target,options:.withoutOverwriting)
            }
        }
        return count
    }
}

final class RegressionRun {
    let lock=NSLock()
    private var paused=false
    var isPaused:Bool {lock.lock();defer{lock.unlock()};return paused}
    func togglePause(){lock.lock();paused.toggle();lock.unlock()}
    var report:TestReport?
    var summary=""
    var runtime=0.0
    func waitForTurn()throws {
        while isPaused && !cancelled {Thread.sleep(forTimeInterval:0.08)}
        if cancelled {throw Problem("Cancelled")}
    }
    private var stopped=false
    func cancel(){lock.lock();stopped=true;lock.unlock()}
    var cancelled:Bool {lock.lock();defer {lock.unlock()};return stopped}
    // Each probe uses a fresh copy. Status 0 = pass, 1 = fail, all others
    // and infrastructure errors are inconclusive.
    func probe(_ v:History,_ b:Book,_ index:Int,_ command:String,timeout:Double=90,assets:Bool=false)throws->Bool {
        try waitForTurn()
        summary="";runtime=0;report=nil
        guard !cancelled,!command.isEmpty else {throw Problem("Cancelled")}
        let staging=v.home.child("tmp").child(UUID().uuidString)
        try staging.folder()
        defer {try? fm.removeItem(at:staging)}
        let dir=try v.rescue(b,index,into:staging)
        if assets {_=try v.resources(b,index,to:dir)}
        let process=Process()
        process.executableURL=URL(fileURLWithPath:"/bin/zsh")
        process.currentDirectoryURL=dir
        process.arguments=["-f","-c",command]
        process.environment=["PATH":"/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin","HOME":staging.path,"TMPDIR":staging.path+"/","CFFIXED_USER_HOME":staging.path,"LC_ALL":"C"]
        process.standardInput=FileHandle.nullDevice
        let pipe=Pipe()
        process.standardOutput=pipe
        process.standardError=pipe
        let fd=pipe.fileHandleForReading.fileDescriptor
        guard fcntl(fd,F_SETFL,O_NONBLOCK)==0 else {throw Problem("Unable to capture diagnostics")}
        var output=Data(),bytes=[UInt8](repeating:0,count:8192)
        func drain(){
            for _ in 0..<64 {
                let n=Darwin.read(fd,&bytes,bytes.count)
                if n<=0 {break}
                if output.count<65536 {output.append(contentsOf:bytes.prefix(min(n,65536-output.count)))}
            }
        }
        let end=ProcessInfo.processInfo.systemUptime+timeout
        try process.run()
        while process.isRunning {
            drain()
            if cancelled || ProcessInfo.processInfo.systemUptime>end {
                let pid=process.processIdentifier
                if getpgid(pid)==pid {kill(-pid,SIGKILL)} else {kill(pid,SIGKILL)}
                process.waitUntilExit()
                throw Problem(L("已取消或超时","Cancelled or timed out"))
            }
            Thread.sleep(forTimeInterval:0.04)
        }
        drain()
        runtime=timeout+ProcessInfo.processInfo.systemUptime-end
        let text=String(decoding:output,as:UTF8.self).lowercased()
        let missing=["module not found","no module named","cannot find module","command not found","no such file or directory","missing script","failed to resolve","no such module","could not find package","no tests found","no tests ran","unable to load package","no package.swift","could not resolve dependencies","permission denied"]
        report=TestReport.read(text)
        if report?.total==0 || (process.terminationStatus==0 && ((report?.failed ?? 0)>0 || ["no tests found","no tests ran","[no test files]"].contains(where:text.contains))) {
            throw Problem(L("没有执行测试或结果与退出码矛盾","No tests ran or exit status contradicts the test report"))
        }
        if process.terminationStatus != 0 && missing.contains(where:text.contains) {
            throw Problem(L("缺少依赖、测试或文件权限，无法判定。","Inconclusive. Check dependencies, tests and file access."))
        }
        summary=process.terminationStatus==0 ? L("通过","Passed"):
            (["compile error","build failed","compilation failed","error:","syntaxerror"].contains(where:text.contains) ? L("构建或语法错误","Build or syntax error"):L("检查失败","Check failed"))
        let reportedFailure=(report?.failed ?? 0)>0 && [65,101].contains(process.terminationStatus)
        guard process.terminationReason == .exit,[0,1].contains(process.terminationStatus) || reportedFailure else {throw Problem(L("无法判断，请检查依赖和命令退出码","Inconclusive. Check dependencies and exit code.")+" (\(process.terminationStatus))")}
        return process.terminationStatus==0
    }
    func locate(_ span:ClosedRange<Int>,linear:Bool=false,probe:(Int)throws->Bool)throws->Int {
        var good=span.lowerBound,bad=span.upperBound
        guard good<bad,try probe(good),try !probe(bad) else {throw Problem(L("起点必须通过，终点必须失败","Expected a passing start and a failing end"))}
        while bad-good>1 {
            guard !cancelled else {throw Problem("Cancelled")}
            let mid=linear ? good+1:good+(bad-good)/2
            if try probe(mid) {good=mid} else {bad=mid}
        }
        guard try probe(good),try !probe(bad) else {throw Problem(L("复测结果不一致","Results changed on retest"))}
        return bad
    }
}
