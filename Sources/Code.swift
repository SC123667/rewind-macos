import SwiftUI
import AppKit

struct CodeText:View {
    @Environment(\.colorScheme) var scheme
    let text:String
    var opposite:String?=nil
    var query=""
    static let tokens=try! NSRegularExpression(pattern:#"//.*|#.*|"(?:[^"\\]|\\.)*"|'[^']*'|\b(?:class|func|function|let|const|var|static|struct|enum|import|return|if|else|for|while|guard|case|in|as|def|from|export|type|protocol|where|async|await|true|false|nil|None|mut|pub|fn|use|impl|match|public|private|final|void|switch|try|catch|interface|extends|package|self|this|throw|new)\b|\b[0-9]+(?:\.[0-9]+)?\b|\b[A-Z][A-Za-z0-9_]*\b"#)
    func rich()->AttributedString {
        let str=text.isEmpty ? " ":text
        var result=AttributedString(str)
        guard str.utf8.count<5000 else {return result}
        for match in Self.tokens.matches(in:str,range:NSRange(str.startIndex...,in:str)) {
            guard let r=Range(match.range,in:str),let span=Range(r,in:result),let ch=str[r].first else {continue}
            let dark=scheme == .dark
            let color:Color
            if ch=="/" || ch=="#" {color = .secondary}
            else if ch=="\"" || ch=="'" {color=Color(dark ? 0xffa88e:0xa73b35)}
            else if ch.isNumber {color=Color(dark ? 0xc4abff:0x4547a6)}
            else if ch.isUppercase {color=Color(dark ? 0x77d5d4:0x12656c)}
            else {color=Color(dark ? 0xeea5cf:0x8d306c)}
            result[span].foregroundColor=color
        }
        if let other=opposite,other != text {
            let prefix=zip(text,other).prefix(while:{$0==$1}).count
            let suffix=zip(text.dropFirst(prefix).reversed(),other.dropFirst(prefix).reversed()).prefix(while:{$0==$1}).count
            let left=str.index(str.startIndex,offsetBy:prefix),right=str.index(str.endIndex,offsetBy:-suffix)
            if left<right,let span=Range(left..<right,in:result) {result[span].backgroundColor=Color.primary.opacity(0.09)}
        }
        if !query.isEmpty,let found=str.range(of:query,options:.caseInsensitive),let span=Range(found,in:result) {
            result[span].backgroundColor=Color.yellow.opacity(0.55)
        }
        return result
    }
    var body:some View {Text(rich())}
}
struct ConflictColumns:View {
    let m:Studio
    let plan:Proposal
    let path:String
    let selected:Bool
    let parts:Set<Int>?
    @State var texts=["","",""]
    @State var token=UUID()
    func load() {
        let id=UUID();token=id
        let on=selected,picked=parts
        m.worker.async {
            do {
                var result=on ? plan.result[path]:plan.current[path]
                if on,let picked,let a=plan.current[path],let b=plan.result[path] {
                    result=try m.vault.store(m.vault.patch(a,b).applying(picked))
                }
                let strings=try [plan.baseline[path],plan.current[path],result].map{key in
                    try key.map{String(decoding:try m.vault.blob($0),as:UTF8.self)} ?? L("文件不存在","Absent")
                }
                DispatchQueue.main.async {if token==id {texts=strings}}
            } catch {DispatchQueue.main.async {if token==id {texts=[tr(error.localizedDescription),"",""]}}}
        }
    }
    var body:some View {
        HStack(spacing:0) {
            ForEach(0..<3,id:\.self){i in
                if i>0 {Divider()}
                VStack(alignment:.leading,spacing:6) {
                    Text([L("任务前","Before"),tr("当前源码"),L("结果","Result")][i]).font(.callout.weight(.medium))
                    ScrollView {
                        Text(verbatim:texts[i]).font(mono).textSelection(.enabled).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.topLeading)
                    }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                }.padding(9).frame(maxWidth:.infinity,alignment:.leading).background(i==2 ? Color.green.opacity(0.06):.clear)
            }
        }.onAppear{load()}.onChange(of:selected){_,_ in load()}.onChange(of:parts){_,_ in load()}
    }
}
