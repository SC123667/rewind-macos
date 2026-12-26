import Foundation

enum RewindCommand {
    static let usage="""
    rewind 1.2.0 · [--project PATH] [--json]
      init [--confirm]               review then record eligible files
      status | doctor | history
      snapshot [TITLE]               can request the active GUI project
      verify N --test COMMAND --confirm [--repeat 1..5] [--timeout 1..600]
      keep N --output FILE.patch --confirm   export the whole reviewed task\n      risk N | restore-file N PATH --output PARENT --confirm
      mcp --confirm                  read-only statistics over stdio
      completion                     print zsh completion
      N can also be a unique frame, turn or commit ID prefix (id:abc123)
      diff A B | undo N --preview    1-based, never writes into the project
      rescue N --output PARENT [--confirm]
      archive --output FILE.rewind --confirm [--base PRIOR.rewind]
      recover FILE.rewind --output PARENT [--frame N] --confirm
      bisect A B --test COMMAND --confirm [--linear]
      --assets   include recorded Git resources for verify or bisect
      --config FILE  optional JSON repeat and timeout defaults for tests
    Use --confirm only after reviewing the destination and test command.
    """
    static func run(_ args:[String],_ v:History)throws {
        var words=args
        func flag(_ f:String)->Bool {
            if let i=words.firstIndex(of:f){words.remove(at:i);return true}
            return false
        }
        func option(_ f:String)throws->String? {
            guard let i=words.firstIndex(of:f) else {return nil}
            guard i+1<words.count else {throw Problem(usage)}
            words.remove(at:i)
            return words.remove(at:i)
        }
        if words.isEmpty || words.contains("--help"){print(usage);return}
        let command=try option("--test"),project=try option("--project") ?? fm.currentDirectoryPath
        let base=try option("--base")
        let output=try option("--output"),frame=try option("--frame")
        struct Limits:Decodable {var repeats:Int?;var timeout:Double?}
        var limits=Limits()
        if let file=try option("--config") {
            let source=URL(fileURLWithPath:file).standardizedFileURL
            let meta=try source.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey])
            guard source.path==source.resolvingSymlinksInPath().path,meta.isRegularFile==true,(meta.fileSize ?? 65537)<=65536 else {throw Problem("Invalid config")}
            limits=try JSONDecoder().decode(Limits.self,from:Data(contentsOf:source))
        }
        let repeats=Int(try option("--repeat") ?? String(limits.repeats ?? 1)) ?? 0
        let timeout=Double(try option("--timeout") ?? String(limits.timeout ?? 90)) ?? 0
        let assets=flag("--assets"),confirmed=flag("--confirm"),json=flag("--json"),linear=flag("--linear"),preview=flag("--preview")
        guard let op=words.first else {throw Problem(usage)}
        words.removeFirst()
        func emit(_ result:[String:Any])throws {
            let data=try JSONSerialization.data(withJSONObject:result,options:json ? [.sortedKeys,.withoutEscapingSlashes]:[.sortedKeys,.prettyPrinted,.withoutEscapingSlashes])
            print(String(decoding:data,as:UTF8.self))
        }
        func destination()throws->URL {
            guard let output,!output.isEmpty else {throw Problem("Use --output")}
            return URL(fileURLWithPath:output).standardizedFileURL
        }
        if op=="recover" {
            guard words.count==1,confirmed else {throw Problem(usage)}
            var selected:Int?
            if let frame {guard let n=Int(frame),n>0 else {throw Problem("Invalid frame")};selected=n-1}
            let dir=try Chronicle.recover(URL(fileURLWithPath:words[0]).standardizedFileURL,into:destination(),frame:selected)
            try emit(["directory":dir.path]);return
        }
        let url=URL(fileURLWithPath:project).standardizedFileURL.resolvingSymlinksInPath(),root=url.path
        if op=="mcp" {
            guard confirmed,words.isEmpty else {throw Problem("Read-only statistics server requires --confirm")}
            try MetadataServer.serve(v.database(root))
            return
        }
        if op=="completion" {
            print("compdef '_arguments \"1:command:(init status history doctor snapshot diff rescue restore-file undo keep verify risk bisect archive recover completion)\" \"*::argument:_files\"' rewind")
            return
        }
        var lease:VaultLease?
        if ["snapshot","init","archive"].contains(op) {
            do {lease=try VaultLease(v)}
            catch {
                guard op=="snapshot",words.count<=1 else {throw error}
                try emit(["frame":try SnapshotTicket.request(v,root,words.first ?? "CLI"),"recorder":true]);return
            }
        }
        defer {withExtendedLifetime(lease){}}
        if op=="init" {
            guard words.isEmpty,!v.recorded(root),root != Paths.current.user.path,!v.home.path.hasPrefix(root+"/") else {throw Problem("Choose a new, independent project folder")}
            let inventory=try v.inventory(root)
            if !confirmed {try emit(["eligible":inventory.tree.count,"skipped":inventory.skips.count,"excludedRisks":inventory.risks,"requiresConfirmation":true]);return}
            var prefs=try v.settings()
            prefs.privateRoots=Array(Set((prefs.privateRoots ?? [])+[root]))
            var blocks=prefs.blockedFiles ?? [:]
            blocks[root]=Array(Set((blocks[root] ?? [])+inventory.risks))
            prefs.blockedFiles=blocks
            try v.saveSettings(prefs)
            var empty=Book(root:root);empty.tracking = .off
            let b=try v.capture(empty,full:true)
            try emit(["files":b.frames[0].files.count,"frame":1]);return
        }
        guard v.recorded(root) else {throw Problem("No history here. Run rewind init first.")}
        let b=try v.book(url)
        func number(_ j:Int)throws->Int {
            guard words.indices.contains(j) else {throw Problem("Missing frame")}
            if let n=Int(words[j]),n>0,n<=b.frames.count {return n-1}
            let ref=words[j].hasPrefix("id:") ? String(words[j].dropFirst(3)):words[j]
            guard ref.count>=6 else {throw Problem("Invalid frame or short reference")}
            let hits=b.frames.indices.filter{i in
                let f=b.frames[i]
                return f.id.hasPrefix(ref) || (f.turn?.id.hasPrefix(ref)==true && f.kind != "任务起点") || f.git?.commit.hasPrefix(ref)==true
            }
            guard hits.count==1 else {throw Problem("Unknown or ambiguous reference. Use a frame number.")}
            return hits[0]
        }
        switch op {
        case "snapshot" where words.count<=1:
            let r=try v.capture(b,words.first ?? "CLI",kind:"手动",full:true)
            try emit(["frame":r.frames.count])
        case "history" where words.isEmpty:
            let formatter=ISO8601DateFormatter()
            let items:[[String:Any]]=b.frames.enumerated().map{n,f in
                ["frame":n+1,"id":f.id,"turn":f.turn?.id ?? "","commit":f.git?.commit ?? "","time":formatter.string(from:f.date),"files":f.touched.count,"kind":f.kind]
            }
            try emit(["history":items])
        case "doctor","status":
            let prefs=try v.settings()
            var result:[String:Any]=["frames":b.frames.count,"online":url.exists,"pinned":prefs.protectedRoots.contains(root),"mode":b.mode.rawValue,"git":v.gitPoint(root) != nil,"pendingRecovery":try v.lastRecovery(root)?.pending==true]
            if op=="doctor" {
                try v.integrity(root)
                let report=try v.audit(b)
                try emit(result.merging(["checked":report.checked,"damaged":report.bad.count,"sensitive":report.files.count]){a,_ in a})
                if !report.bad.isEmpty {throw Problem("Damaged history objects")}
            } else {
                if url.exists {result["changed"]=try changed(b.frames.last?.files ?? [:],v.scan(root,full:true,inspect:true).0).count}
                try emit(result)
            }
        case "diff" where words.count==2:
            let a=try v.snapshotFiles(b,number(0)),z=try v.snapshotFiles(b,number(1))
            let rows=try changed(a,z).map{f -> [String:Any] in
                let diff=try v.compare(a[f],z[f])
                return ["path":f,"added":diff.plus,"removed":diff.minus,"diff":diff.delta]
            }
            try emit(["changes":rows])
        case "undo" where preview && words.count==1:
            let p=try v.proposal(b,number(0),.undo,"")
            try emit(["suggested":p.suggested.sorted(),"review":p.caution,"conflicts":p.conflicts,"later":p.later.sorted(),"preview":p.diffs.mapValues{$0.delta}])
        case "verify" where confirmed && words.count==1:
            guard let command else {throw Problem(usage)}
            let p=try v.proposal(b,number(0),.undo,"")
            guard p.conflicts.isEmpty,p.caution.isEmpty else {throw Problem("Review uncertain edits in the app first.")}
            let r=try RegressionRun().verify(v,p,command,assets:assets,repeats:repeats,timeout:timeout)
            try emit(["before":r.before.passed,"after":r.after.passed,"verified":r.trusted,"summary":r.title,"applied":false])
            if !r.trusted {throw Problem("Proposed check failed")}
        case "keep" where confirmed && words.count==1:
            let p=try v.forwardPlan(b,number(0)),url=try destination()
            guard p.caution.isEmpty,url.pathExtension=="patch",!url.path.hasPrefix(root+"/"),url.path==url.resolvingSymlinksInPath().path else {throw Problem("Review uncertain edits in the app or select a new external .patch file")}
            let data=try v.keepPatch(p)
            guard !possibleSecret(String(decoding:data,as:UTF8.self)) else {throw Problem("Review sensitive patch in the app")}
            try data.write(to:url,options:.withoutOverwriting)
            try emit(["patch":url.path,"staged":false])
        case "risk" where words.count==1:
            let n=try number(0)
            guard n>0 else {throw Problem("Baseline required")}
            let rows=try v.risks(b.frames[b.parent(n)].files,b.frames[n].files,inspectReferences:true)
            try emit(["review":rows.map{$0.label}])
        case "restore-file" where confirmed && words.count==2:
            let n=try number(0)
            guard validPath(words[1]) else {throw Problem("Invalid file")}
            let dir=try v.rescue(b,n,into:destination(),only:[words[1]])
            try emit(["directory":dir.path])
        case "rescue" where words.count==1:
            let n=try number(0),tree=try v.snapshotFiles(b,n)
            if !confirmed,try tree.values.contains(where:{try possibleSecret(String(decoding:v.blob($0),as:UTF8.self))}) {throw Problem("Possible secrets. Review and use --confirm.")}
            try emit(["directory":try v.rescue(b,n,into:destination()).path])
        case "archive" where confirmed && words.isEmpty:
            let dest=try destination()
            try v.archive(b,to:dest,reusing:base.map{URL(fileURLWithPath:$0).standardizedFileURL})
            try emit(["archive":dest.path,"frames":b.frames.count])
        case "bisect" where confirmed && words.count==2:
            let a=try number(0),z=try number(1)
            guard let command,a<z else {throw Problem(usage)}
            let run=RegressionRun()
            var steps=[Int]()
            let hit=try run.locate(a...z,linear:linear){i in
                steps.append(i+1)
                return try run.check(v,b,i,command,assets:assets,repeats:repeats,timeout:timeout).passed
            }
            try emit(["candidate":hit+1,"previous":hit,"tested":steps,"assumesMonotonic":!linear])
        default:throw Problem(usage)
        }
    }
}
