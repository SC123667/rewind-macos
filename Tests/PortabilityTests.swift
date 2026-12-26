import Foundation

func testPortability() throws {
    let workspace=testRoot.child("Test user's 工作区 "+UUID().uuidString)
    defer {try? fm.removeItem(at:workspace)}
    let user=workspace.child("different user")
    let paths=Paths(user:user,environment:[:])
    check(paths.vault.path==user.child("Library/Application Support/Rewind/Vault").path,"vault follows the current home directory")
    check(paths.sessions.path==user.child(".codex/sessions").path,"default sessions folder follows user")
    let alt=Paths(user:user,environment:["REWIND_HOME":workspace.child("data").path,"CODEX_HOME":workspace.child("custom codex").path])
    check(alt.vault.path==workspace.child("data").path && alt.sessions.path==workspace.child("custom codex/sessions").path,"custom vault and Codex home")
    let explicit=Paths(user:user,environment:["CODEX_HOME":workspace.path,"REWIND_SESSIONS_DIR":workspace.child("logs").path])
    check(explicit.sessions.path==workspace.child("logs").path,"explicit session path wins")
    check(paths.permitsDiscovery(user.child("Documents/Client App").path) && !paths.permitsDiscovery(user.child("Library/Private").path),"discovery supports other home names and skips Library")
    let v=History(alt.vault)
    check(try !v.settings().discover,"cross-project discovery requires opt in")
    try v.saveSettings(RecorderSettings(discover:true,sessionsPath:explicit.sessions.path))
    let settings=try History(alt.vault).settings()
    check(settings.discover && settings.sessions.path==explicit.sessions.path,"per-vault preferences persist")
    let project=workspace.child("project")
    try project.folder()
    let nested=History(project.child("local history"))
    try nested.ready()
    try Data("not source".utf8).write(to:nested.home.child("private.txt"))
    try Data("demo".utf8).write(to:project.child("Main.swift"))
    try Data("excluded".utf8).write(to:project.child("auth.json"))
    check(try Array(nested.scan(project.path).0.keys)==["Main.swift"],"nested storage and auth files stay out of snapshots")
    blocked("cannot index vault"){_=try nested.scan(nested.home.path)}
    let fake=workspace.child("Moved App.app/Contents/MacOS/Rewind")
    let json=try Bridge(vault:v).template(executable:fake)
    let config=try JSONSerialization.jsonObject(with:Data(json.utf8)) as! [String:Any]
    let hooks=config["hooks"] as! [String:[[String:Any]]]
    check(Set(hooks.keys)==Set(["UserPromptSubmit","Stop","SessionEnd"]),"generated hook contains all phases")
    let command=(hooks["Stop"]!.first!["hooks"] as! [[String:Any]])[0]["command"] as! String
    try fake.deletingLastPathComponent().folder()
    try Data("#!/bin/sh\nprintf '%s|%s' \"$REWIND_HOME\" \"$1\"".utf8).write(to:fake)
    try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:fake.path)
    let (code,result)=try v.tool("/bin/sh",["-c",command])
    check(code==0 && String(decoding:result,as:UTF8.self)==v.home.path+"|--codex-hook","hook follows moved app and quotes spaces, apostrophes and Unicode")
}
