import Foundation

struct HookEdit:Identifiable {
    let id=UUID()
    let file:URL
    let prior:Data?
    let next:Data
    let client:CodingClient
    let removing:Bool
    let receipt:URL
    let template:Data
    let events:[String]
    let changed:Bool
}

extension Bridge {
    private func readConfig(_ file:URL) throws ->Data? {
        let failure=Problem(L("配置不是安全的普通文件","Expected an ordinary configuration file"))
        guard file.resolvingSymlinksInPath().path==file.path else {throw failure}
        let fd=open(file.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK)
        guard fd>=0 else {if errno==ENOENT {return nil};throw failure}
        let reader=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer {try? reader.close()}
        var st=stat()
        guard fstat(fd,&st)==0,st.st_mode&S_IFMT==S_IFREG,st.st_nlink==1,st.st_size<1024*1024 else {throw failure}
        return try reader.readToEnd() ?? Data()
    }
    func edit(_ root:String,_ executable:URL,_ client:CodingClient,remove:Bool=false)throws->HookEdit {
        let directory=URL(fileURLWithPath:root).child(client == .codex ? ".codex":".cursor")
        let file=directory.child("hooks.json")
        let receipt=vault.home.child("HookSetup").child(digest(Data(root.utf8))).child(client.rawValue+".json")
        let prior=try readConfig(file)
        let failure=Problem(L("无法合并此 Hook 配置，原文件未改动","Unsupported hook configuration. Original kept."))
        func parse(_ data:Data)throws->[String:Any] {
            guard let d=try JSONSerialization.jsonObject(with:data) as? [String:Any] else {throw failure}
            return d
        }
        typealias Events=[String:[[String:Any]]]
        let generated=Data(try template(executable:executable,client:client).utf8)
        let original=try prior.map(parse) ?? [:]
        var config=original
        guard let hooks=try parse(generated)["hooks"] as? Events,
              var events=(config["hooks"] ?? Events()) as? Events else {throw failure}
        let saved=try readConfig(receipt).map(parse)?["hooks"] as? Events
        if client == .cursor {
            if let version=config["version"],version as? Int != 1 {throw failure}
            if !remove {config["version"]=1}
        }
        for (key,entries) in hooks {
            var list=events[key] ?? []
            for entry in (saved?[key] ?? [])+entries {
                list.removeAll{NSDictionary(dictionary:$0).isEqual(to:entry)}
            }
            if !remove {list+=entries}
            events[key]=list.isEmpty ? nil:list
        }
        config["hooks"]=events
        let next=try JSONSerialization.data(withJSONObject:config,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes])
        let changed=(!remove || prior != nil) && !NSDictionary(dictionary:original).isEqual(to:config)
        return HookEdit(file:file,prior:prior,next:next,client:client,removing:remove,receipt:receipt,template:generated,events:hooks.keys.sorted(),changed:changed)
    }
    func commit(_ edit:HookEdit)throws {
        guard edit.changed else {return}
        let folder=edit.receipt.deletingLastPathComponent()
        try folder.folder()
        try edit.file.deletingLastPathComponent().folder()
        guard try readConfig(edit.file)==edit.prior else {throw Problem("预览后项目已有变动。请重新生成预览。")}
        if let prior=edit.prior {
            try prior.write(to:folder.child(edit.id.uuidString+".backup"),options:.withoutOverwriting)
        }
        // Write through a sibling and verify any displaced file before discarding it.
        let temp=edit.file.deletingLastPathComponent().child(".rewind-"+edit.id.uuidString)
        try edit.next.write(to:temp,options:.withoutOverwriting)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:temp.path)
        guard renamex_np(temp.path,edit.file.path,UInt32(edit.prior==nil ? RENAME_EXCL:RENAME_SWAP))==0 else {
            try? fm.removeItem(at:temp);throw Problem("预览后项目已有变动。请重新生成预览。")
        }
        if let prior=edit.prior {
            guard (try? readConfig(temp))==prior else {
                _=renamex_np(temp.path,edit.file.path,UInt32(RENAME_SWAP))
                throw Problem("预览后项目已有变动。请重新生成预览。")
            }
            try fm.removeItem(at:temp)
        }
        guard try readConfig(edit.file)==edit.next else {throw Problem("写入校验失败")}
        if edit.removing {if edit.receipt.exists {try fm.removeItem(at:edit.receipt)}}
        else {try edit.template.write(to:edit.receipt,options:.atomic)}
    }
}
