import Foundation
import Darwin

extension RecorderSettings {
    var savesPrompts:Bool {
        get {storePrompts ?? true}
        set {storePrompts=newValue}
    }
    var folders:[String] {
        get {excludedFolders ?? []}
        set {excludedFolders=newValue}
    }
    func excludes(_ path:String)->Bool {
        let target=path.precomposedStringWithCanonicalMapping.lowercased()
        return folders.contains { item in
            let prefix=item.precomposedStringWithCanonicalMapping.lowercased()
            return prefix=="/" || target==prefix || target.hasPrefix(prefix+"/")
        }
    }
}

// A project may narrow the scan. No shell evaluation, symlink traversal or
// negation rules that could re-enable a protected file.
struct CaptureRules {
    let root:String
    let settings:RecorderSettings
    let git:GitExclusions
    private var patterns=[String]()
    init(_ root:String,_ settings:RecorderSettings) throws {
        self.root=root;self.settings=settings;git=GitExclusions(root)
        guard !settings.excludes(root) else {throw Problem("此项目已排除，未记录任何新内容。")}
        let file=URL(fileURLWithPath:root).child(".rewindignore")
        let failure=Problem("无法安全读取 .rewindignore，已停止扫描。请使用不超过 64 KiB 的普通 UTF-8 文件。")
        let fd=Darwin.open(file.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK)
        guard fd>=0 else {
            if errno==ENOENT {return}
            throw failure
        }
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer {try? handle.close()}
        var st=stat()
        guard fstat(fd,&st)==0,(st.st_mode&S_IFMT)==S_IFREG,st.st_nlink==1,st.st_size<=65536 else {throw failure}
        let data=try handle.readToEnd() ?? Data()
        guard data.count==st.st_size,!data.contains(0),let text=String(data:data,encoding:.utf8) else {throw failure}
        for line in text.split(whereSeparator:{$0.isNewline}) {
            var rule=line.trimmingCharacters(in:.whitespaces).precomposedStringWithCanonicalMapping.lowercased()
            if rule.isEmpty || rule.first=="#" {continue}
            if rule.hasSuffix("/") {rule.removeLast()}
            guard !rule.isEmpty,rule.first != "!",!rule.contains("**"),patterns.count<512 else {
                throw Problem("请检查 .rewindignore。最多 512 条规则，不支持 ! 或 **。")
            }
            patterns.append(rule)
        }
    }
    func excludes(_ relative:String)->Bool {
        if settings.blockedFiles?[root]?.contains(relative)==true || settings.excludes(root+"/"+relative) {return true}
        if git.skips(relative) {return true}
        if patterns.isEmpty {return false}
        let parts=relative.precomposedStringWithCanonicalMapping.lowercased().split(separator:"/")
        var current=""
        for part in parts {
            current += (current.isEmpty ? "":"/")+part
            for pattern in patterns {
                let target=pattern.first=="/" ? "/"+current:pattern.contains("/") ? current:String(part)
                if fnmatch(pattern,target,FNM_PATHNAME)==0 {return true}
            }
        }
        return false
    }
    static func sensitive(_ name:String)->Bool {
        if ["auth.json","credentials.json","claude.md","claude.local.md","kubeconfig","netrc"].contains(name) {return true}
        if name.hasPrefix("tokenizer."),["swift","ts","py","rs","js","kt","java"].contains((name as NSString).pathExtension) {return false}
        let compact=name.filter{$0.isLetter || $0.isNumber}
        return ["secret","credential","password","token","privatekey","apikey","idrsa","ided25519","idecdsa","serviceaccount","clientkey"].contains(where:compact.contains)
    }
    func permitsExport(_ path:String)->Bool {
        validPath(path) && !excludes(path) && !Self.sensitive((path as NSString).lastPathComponent.lowercased())
    }
}

// Cache per-directory ignore rules for one scan. A malformed or linked
// ignore file fails closed for its directory. Never invoke repository scripts.
final class GitExclusions {
    let root:String
    var cache=[String:[(String,Bool)]]()
    init(_ root:String){self.root=root}
    private func entries(_ folder:String)->[(String,Bool)] {
        if let saved=cache[folder] {return saved}
        let file=folder+"/.gitignore"
        let fd=open(file,O_RDONLY|O_NOFOLLOW|O_NONBLOCK)
        var result=[(String,Bool)]()
        if fd>=0 {
            let h=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
            defer {try? h.close()}
            var st=stat()
            if fstat(fd,&st)==0,st.st_mode&S_IFMT==S_IFREG,st.st_nlink==1,st.st_size<=524288,
               let data=try? h.readToEnd(),let text=String(data:data,encoding:.utf8) {
                for line in text.split(whereSeparator:{$0.isNewline}) {
                    var token=line.trimmingCharacters(in:.whitespaces)
                    guard !token.hasPrefix("#"),!token.isEmpty else {continue}
                    let negate=token.hasPrefix("!")
                    if negate {token.removeFirst()}
                    if token.hasSuffix("/") {token.removeLast()}
                    if !token.isEmpty {result.append((token,!negate))}
                }
            } else {result=[("*",true)]}
        } else if errno != ENOENT {result=[("*",true)]}
        cache[folder]=result
        return result
    }
    func skips(_ path:String)->Bool {
        let parts=path.components(separatedBy:"/")
        var groups=[(Int,[(String,Bool)])](),folder=root
        for (i,name) in parts.enumerated() {
            let current=entries(folder)
            if !current.isEmpty {groups.append((i,current))}
            var ignored=false
            for (start,rules) in groups {
                let local=parts[start...i].joined(separator:"/")
                for (rule,exclude) in rules {
                    let value=rule.hasPrefix("/") ? "/"+local:rule.contains("/") ? local:name
                    if rule.contains("**") {
                        let pieces=rule.components(separatedBy:"/")
                        let items=value.components(separatedBy:"/")
                        var positions:Set<Int>=[0]
                        for p in pieces {
                            if p=="**",let first=positions.min() {positions=Set(first...items.count)}
                            else {positions=Set(positions.compactMap{$0<items.count && fnmatch(p,items[$0],0)==0 ? $0+1:nil})}
                        }
                        if positions.contains(items.count) {ignored=exclude}
                    } else if fnmatch(rule,value,FNM_PATHNAME)==0 {ignored=exclude}
                }
            }
            if ignored {return true}
            folder+="/"+name
        }
        return false
    }
}
