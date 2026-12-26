import Foundation

// Summaries only. Never retain process output, test names, paths or commands.
struct TestReport:Equatable {
    var total:Int,failed:Int
    var summary:String {L("共 \(total) 项 · 失败 \(failed)","\(total) tests · \(failed) failed")}
    static func read(_ raw:String)->TestReport? {
        let text=raw.lowercased().replacingOccurrences(of:"\u{1b}\\[[0-9;]*m",with:"",options:.regularExpression)
        func numbers(_ pattern:String,_ input:String)->[Int] {
            guard let r=try? NSRegularExpression(pattern:pattern) else{return []}
            return r.matches(in:input,range:NSRange(input.startIndex...,in:input)).compactMap{m in
                guard let range=Range(m.range(at:1),in:input),let n=Int(input[range]),n<=10000000 else{return nil}
                return n
            }
        }
        for line in text.components(separatedBy:.newlines).reversed() where !line.isEmpty {
            if let n=numbers(#"executed (\d+) tests?"#,line).last,let f=numbers(#"with (\d+) failures?"#,line).last{return TestReport(total:n,failed:f)}
            if let n=numbers(#"test run with (\d+) tests? passed"#,line).last {return TestReport(total:n,failed:0)}
            if line.contains("tests:"),let n=numbers(#"(\d+) total"#,line).last {return TestReport(total:n,failed:numbers(#"(\d+) failed"#,line).last ?? 0)}
            if line.contains(" in ") && line.range(of:#"^\s*=*\s*\d+ (passed|failed|errors?|skipped)"#,options:.regularExpression) != nil {
                let n=numbers(#"(\d+) (?:passed|failed|errors?|xpassed)\b"#,line).reduce(0,+)
                return TestReport(total:n,failed:numbers(#"(\d+) (?:failed|errors?)\b"#,line).reduce(0,+))
            }
        }
        let rust=text.components(separatedBy:.newlines).filter{$0.contains("test result:")}.joined(separator:" ")
        if !rust.isEmpty {
            let good=numbers(#"(\d+) passed"#,rust),bad=numbers(#"(\d+) failed"#,rust)
            if !good.isEmpty {return TestReport(total:(good+bad).reduce(0,+),failed:bad.reduce(0,+))}
        }
        let pass=numbers(#"(?m)^\s*--- pass: .+ \((\d+)"#,text),fail=numbers(#"(?m)^\s*--- fail: .+ \((\d+)"#,text)
        if !(pass+fail).isEmpty {return TestReport(total:pass.count+fail.count,failed:fail.count)}
        return nil
    }
}

extension History {
    func verificationRisks(_ p:Proposal)->[String] {
        changed(p.current,p.result).filter {f in
            let name=(f as NSString).lastPathComponent.lowercased()
            return f.lowercased().contains("test") || name.contains("spec.") || ["package.json","package.swift","pyproject.toml","makefile","cargo.toml","go.mod","project.pbxproj"].contains(name)
        }
    }
    func checkStamp(_ p:Proposal,_ command:String,_ repeats:Int,_ seconds:Int,_ assets:Bool)->String {
        var rows=[digest(Data(command.utf8)),"\(repeats)/\(seconds)/\(assets)",p.git?.commit ?? ""]
        for tree in [p.current,p.result] {
            rows.append("tree")
            for k in tree.keys.sorted(){rows.append(k);rows.append(tree[k]!)}
        }
        return digest(Data(rows.joined(separator:"\0").utf8))
    }
    func saveReport(_ result:Verification,_ stamp:String)throws {
        let dir=home.child("Reports")
        guard dir.path==dir.resolvingSymlinksInPath().path else {throw Problem("Invalid report folder")}
        try dir.folder()
        let data=try JSONSerialization.data(withJSONObject:["date":Date().timeIntervalSince1970,"before":result.before.label,"after":result.after.label,"verified":result.trusted],options:[.sortedKeys])
        try data.write(to:dir.child(stamp+".json"),options:.atomic)
    }
}
