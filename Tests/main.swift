import Foundation
let testRoot=URL(fileURLWithPath:ProcessInfo.processInfo.environment["REWIND_WORK_DIR"]!)
func check(_ value:Bool,_ desc:String) {
    if !value {print("FAIL "+desc);exit(1)}
    print("PASS "+desc)
}
func blocked(_ desc:String,_ work:()throws->Void) {
    do {try work();print("FAIL "+desc);exit(1)} catch {print("PASS "+desc+" · "+error.localizedDescription)}
}
func test() throws {
    let temp=testRoot.child(UUID().uuidString)
    let h=History(temp)
    defer {try? fm.removeItem(at:temp)}
    let demo=try h.sample()
    check(demo.frames.count==6,"6 sample frames")
    let step=try h.proposal(demo,3,.undo,"")
    let exported=try h.export(step,demo)
    let text=try String(contentsOf:exported.child("Palette.swift"),encoding:.utf8)
    check(text.contains("indigo") && text.contains("Polar Lights"),"undo theme, retain later title")
    check(try String(contentsOf:exported.child("Forecast.swift"),encoding:.utf8).contains("90"),"retain unrelated changes")
    check(try String(contentsOf:h.demo.child("Palette.swift"),encoding:.utf8).contains("mint"),"no original writes")
    check(try h.start().frames.count==6,"persistent history")
    check(try h.capture(demo).frames.count==6,"unchanged scan deduplication")
    let file=h.demo.child("Palette.swift")
    try Data("overlap\n".utf8).write(to:file)
    blocked("stale preview refused"){_=try h.export(step,demo)}
    let c=try h.capture(demo)
    let conflict=try h.proposal(c,3,.undo,"")
    check(conflict.conflicts==["Palette.swift"],"detect conflict")
    blocked("conflict export blocked"){_=try h.export(conflict,c)}
    try fm.removeItem(at:file)
    try Data("test".utf8).write(to:h.demo.child("secrets.json"))
    try fm.createSymbolicLink(at:h.demo.child("Link.swift"),withDestinationURL:exported.child("Palette.swift"))
    let d=try h.capture(c)
    check(d.frames.last!.files.count==2,"skip link and secrets")
    let single=try h.proposal(d,d.frames.count-1,.single,"Palette.swift")
    let save=try h.export(single,d)
    check(try String(contentsOf:save.child("Palette.swift"),encoding:.utf8)=="overlap\n","recover deleted file")
    check(!file.exists,"source stays deleted")
    let whole=try h.proposal(d,0,.snapshot,"")
    check(try h.export(whole,d).child("Palette.swift").exists,"historic tree")
    check(!validPath("../oops") && !validPath("/etc/passwd"),"reject traversal")
    let start=try h.toggleSession(d,"测试整轮")
    let midFile=h.demo.child("Forecast.swift")
    try Data("first".utf8).write(to:midFile)
    let mid=try h.capture(start)
    try Data("second".utf8).write(to:midFile)
    let end=try h.toggleSession(mid,"")
    let last=end.frames.count-1
    check(end.frames.last?.title=="测试整轮" && end.parent(last)==last-2,"named session starts before intermediate frame")
    let undo=try h.proposal(end,last,.undo,"")
    check(undo.result==d.frames.last!.files,"undo grouped session")
    let verified=try h.proposal(end,0,.snapshot,"")
    try Data("broken".utf8).write(to:h.object(whole.result["Palette.swift"]!))
    do { _=try h.export(verified,end);fatalError("missing corruption check") } catch {check(error.localizedDescription.contains("校验失败"),"corrupt blob blocked")}
}
do {try test();try testCodex();try testDesktop();try testPortability();try testClients();try testPrivacy();try testRecovery();try testAdvanced();try testStudioFlow();try testNext();try testNine();try testOne();try testEleven();try testTwelve()} catch { print("FAILED",error);exit(1) }
