import Foundation
import SQLite3

// Deliberately independent of the recorder. No index creation, migrations,
// source content, command execution or tool-supplied filesystem paths.
enum MetadataServer {
    typealias Object=[String:Any]
    static func serve(_ file:URL)throws {
        guard file.exists,file.resolvingSymlinksInPath().path==file.path else {throw Problem("No existing project index")}
        var handle:OpaquePointer?
        let rc=sqlite3_open_v2(file.path,&handle,SQLITE_OPEN_READONLY|SQLITE_OPEN_NOFOLLOW,nil)
        defer {sqlite3_close(handle)}
        guard rc==SQLITE_OK,let db=handle,sqlite3_db_readonly(db,"main")==1 else {throw Problem("Cannot open read-only history")}
        var started=false,ready=false
        let tools=["history_count","recent_counts"]
        func read(_ name:String)throws->String {
            var stmt:OpaquePointer?
            let sql=name=="history_count" ? "SELECT count(*) FROM frames":"SELECT seq+1,json_array_length(meta,'$.touched') FROM frames ORDER BY seq DESC LIMIT 12"
            guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil)==SQLITE_OK else {throw Problem("Index unavailable")}
            defer {sqlite3_finalize(stmt)}
            var result=[String]()
            while true {
                let code=sqlite3_step(stmt)
                if code==SQLITE_DONE {break}
                guard code==SQLITE_ROW else {throw Problem("Index busy")}
                let n=sqlite3_column_int64(stmt,0)
                result.append(name=="history_count" ? "\(n) frames":"#\(n)  \(sqlite3_column_int64(stmt,1)) touched paths")
            }
            return result.joined(separator:"\n")
        }
        while let line=readLine(){
            guard line.utf8.count<65536,let body=try? JSONSerialization.jsonObject(with:Data(line.utf8)) as? Object,
                  let method=body["method"] as? String,body["jsonrpc"] as? String=="2.0" else {continue}
            if method=="notifications/initialized",started {ready=true;continue}
            guard let id=body["id"],id is String || id is Int else {continue}
            var reply:Object=["jsonrpc":"2.0","id":id]
            switch method {
            case "initialize":
                started=true
                reply["result"]=["protocolVersion":"2025-06-18","capabilities":["tools":Object()],"serverInfo":["name":"rewind-metadata","version":"1.2.0"]] as Object
            case "ping":reply["result"]=Object()
            case "tools/list" where ready:
                let schema:Object=["type":"object","properties":Object(),"additionalProperties":false]
                reply["result"]=["tools":tools.map{["name":$0,"description":$0=="history_count" ? "Number of recorded frames":"12 latest frame numbers and changed file counts","inputSchema":schema,"annotations":["readOnlyHint":true]] as Object}]
            case "tools/call" where ready:
                let params=body["params"] as? Object
                if let name=params?["name"] as? String,tools.contains(name),
                   params?["arguments"]==nil || (params?["arguments"] as? Object)?.isEmpty==true {
                    let text=try? read(name)
                    reply["result"]=["content":[["type":"text","text":text ?? "Index unavailable"]],"isError":text==nil] as Object
                } else {reply["error"]=["code":-32602,"message":"Unknown tool or unexpected arguments"] as Object}
            default:reply["error"]=["code":-32601,"message":"Method unavailable"] as Object
            }
            try FileHandle.standardOutput.write(contentsOf:JSONSerialization.data(withJSONObject:reply)+Data([10]))
        }
    }
}
