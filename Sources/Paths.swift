import Foundation

struct Paths {
    let user:URL
    let vault:URL
    let sessions:URL
    private static let defaults=Paths(portable:Bundle.main.object(forInfoDictionaryKey:"RewindPortable") as? Bool == true ? Bundle.main.bundleURL.deletingLastPathComponent():nil)
    private static var pointer:URL {defaults.vault.deletingLastPathComponent().child("location.txt")}
    static let current:Paths = {
        guard ProcessInfo.processInfo.environment["REWIND_HOME"]==nil,
              pointer.resolvingSymlinksInPath().path==pointer.path,
              let location=try? String(contentsOf:pointer,encoding:.utf8),location.hasPrefix("/"),location.hasSuffix("/Rewind Data/Vault") else {return defaults}
        var env=ProcessInfo.processInfo.environment
        env["REWIND_HOME"]=location
        return Paths(environment:env)
    }()
    static func setDestination(_ folder:URL)throws {
        guard folder.resolvingSymlinksInPath().path==folder.path,folder.path.hasSuffix("/Rewind Data/Vault"),pointer.resolvingSymlinksInPath().path==pointer.path else {throw Problem("非法的文件路径")}
        try pointer.deletingLastPathComponent().folder()
        try Data(folder.path.utf8).write(to:pointer,options:.atomic)
    }

    init(user:URL=FileManager.default.homeDirectoryForCurrentUser,
         environment:[String:String]=ProcessInfo.processInfo.environment,portable:URL?=nil) {
        func directory(_ name:String,_ fallback:URL)->URL {
            guard let value=environment[name],value.hasPrefix("/") else {return fallback}
            return URL(fileURLWithPath:value,isDirectory:true).standardizedFileURL
        }
        self.user=user.standardizedFileURL.resolvingSymlinksInPath()
        vault=directory("REWIND_HOME",portable?.child("Rewind Data/Vault") ?? user.child("Library/Application Support/Rewind/Vault"))
        let codex=directory("CODEX_HOME",user.child(".codex"))
        sessions=directory("REWIND_SESSIONS_DIR",codex.child("sessions"))
    }

    // Automatic discovery is deliberately narrower than explicit folder selection.
    func permitsDiscovery(_ root:String)->Bool {
        let parts=root.split(separator:"/")
        guard root.hasPrefix("/"),parts.count>=3,root != user.path,
              root != vault.path,!root.hasPrefix(vault.path+"/"),!vault.path.hasPrefix(root+"/"),
              root != sessions.path,!root.hasPrefix(sessions.path+"/"),!sessions.path.hasPrefix(root+"/")
        else {return false}
        let relative:[Substring]
        if root.hasPrefix(user.path+"/") {
            relative=root.dropFirst(user.path.count+1).split(separator:"/")
            guard let first=relative.first,first != "Library" else{return false}
            if ["Documents","Desktop","Downloads","Pictures","Music","Movies","Public"].contains(first) && relative.count==1 {return false}
        } else if parts.first=="Volumes" {
            relative=Array(parts.dropFirst(2))
        } else {return false}
        return !relative.isEmpty && !relative.contains(where:{$0.hasPrefix(".")})
    }
}

struct RecorderSettings:Codable,Equatable {
    var storePrompts:Bool?
    var excludedFolders:[String]?
    var discover=false
    var reviewNew:Bool?
    var promptConsent:[String]?
    func needsIntake(_ root:String,recorded:Bool)->Bool {
        discover && reviewNew != false && !recorded && !protectedRoots.contains(root)
    }
    var sessionsPath:String?
    var retentionDays:Int?
    var budgetMiB:Int?
    var pinned:[String]?
    var muted:[String]?
    var privateRoots:[String]?
    var blockedFiles:[String:[String]]?
    var releaseRepo:String?
    var automaticUpdates:Bool?
    var lastCheck:Date?
    var notices:Bool?
    var allowBeta:Bool?
    var downloadUpdates:Bool?
    var protectedRoots:Set<String> {Set(pinned ?? []).filter{!excludes($0) && !(muted ?? []).contains($0)}}
    func allowsPrompt(_ root:String)->Bool {savesPrompts && !(privateRoots ?? []).contains(root) && (!discover || (promptConsent ?? []).contains(root))}
    var sessions:URL {sessionsPath.map{URL(fileURLWithPath:$0)} ?? Paths.current.sessions}
}
extension History {
    var settingsFile:URL {home.child("settings.json")}
    func settings() throws ->RecorderSettings {
        try ready()
        guard settingsFile.exists else {return RecorderSettings()}
        return try JSONDecoder().decode(RecorderSettings.self,from:Data(contentsOf:settingsFile))
    }
    func saveSettings(_ settings:RecorderSettings) throws {
        try ready()
        try JSONEncoder().encode(settings).write(to:settingsFile,options:.atomic)
    }
}
