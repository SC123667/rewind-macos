import Foundation
import CoreServices

// The event stream is a hint. Dropped events, directory changes and periodic
// checks always reconcile the whole project. The stream never writes data.
final class ProjectWatcher {
    private var stream:FSEventStreamRef?
    private(set) var root=""
    var onChange:((Set<String>?)->Void)?
    var active:Bool {stream != nil}
    func watch(_ path:String) {
        guard path != root else {return}
        stop()
        guard !path.isEmpty else {return}
        root=path
        var context=FSEventStreamContext(version:0,info:Unmanaged.passUnretained(self).toOpaque(),retain:nil,release:nil,copyDescription:nil)
        let flags=FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents|kFSEventStreamCreateFlagUseCFTypes|kFSEventStreamCreateFlagWatchRoot)
        guard let s=FSEventStreamCreate(nil,{_,info,count,paths,events,_ in
            guard let info else {return}
            let watcher=Unmanaged<ProjectWatcher>.fromOpaque(info).takeUnretainedValue()
            let list=unsafeBitCast(paths,to:NSArray.self) as? [String] ?? []
            var changed=Set<String>()
            for i in 0..<count {
                let flag=Int(events[i])
                if flag & (kFSEventStreamEventFlagMustScanSubDirs|kFSEventStreamEventFlagRootChanged|kFSEventStreamEventFlagUserDropped|kFSEventStreamEventFlagKernelDropped) != 0 {
                    watcher.onChange?(nil);return
                }
                guard i<list.count,list[i].hasPrefix(watcher.root+"/") else {continue}
                let relative=String(list[i].dropFirst(watcher.root.count+1))
                if relative.hasPrefix(".git/refs/heads/") || relative==".git/packed-refs" || relative==".git/HEAD" || relative.hasSuffix(".gitignore") || relative==".rewindignore" {watcher.onChange?(nil);return}
                if relative.split(separator:"/").contains(where:{$0.hasPrefix(".")}) {continue}
                changed.insert(relative)
            }
            if !changed.isEmpty {watcher.onChange?(changed)}
        },&context,[path] as CFArray,FSEventStreamEventId(kFSEventStreamEventIdSinceNow),0.14,flags) else {return}
        FSEventStreamSetDispatchQueue(s,.main)
        guard FSEventStreamStart(s) else {FSEventStreamInvalidate(s);FSEventStreamRelease(s);return}
        stream=s
    }
    func stop() {
        if let stream {FSEventStreamStop(stream);FSEventStreamInvalidate(stream);FSEventStreamRelease(stream)}
        root="";stream=nil
    }
    deinit {stop()}
}

extension History {
    func incremental(_ b:Book,_ paths:Set<String>) throws ->(Tree,Int)? {
        guard let last=b.frames.last,!paths.isEmpty,paths.count<96,branch(b.root)==last.branch else {return nil}
        let rules=try CaptureRules(b.root,settings())
        var tree=last.files
        for path in paths {
            guard validPath(path),tree[path] != nil,rules.permitsExport(path) else {return nil}
            let file=URL(fileURLWithPath:b.root).child(path)
            guard file.resolvingSymlinksInPath().path==file.path else {return nil}
            let fd=open(file.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK)
            guard fd>=0 else {return nil}
            let reader=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
            defer {try? reader.close()}
            var st=stat()
            guard fstat(fd,&st)==0,st.st_mode&S_IFMT==S_IFREG,st.st_nlink==1,st.st_size<=2*1024*1024 else {return nil}
            let data=try reader.read(upToCount:2*1024*1024+1) ?? Data()
            guard data.count==st.st_size,!data.contains(0),String(data:data,encoding:.utf8) != nil else {return nil}
            tree[path]=try store(data)
        }
        return (tree,last.skipped)
    }
}
