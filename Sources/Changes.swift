import SwiftUI

struct ChangeLine:Identifiable {
    var id:Int
    var old="",new="",sign="",code=""
    static func parse(_ delta:String)->[ChangeLine] {
        var old=0, new=0, result=[ChangeLine]()
        for raw in delta.split(separator:"\n",omittingEmptySubsequences:true) {
            var row=ChangeLine(id:result.count,code:String(raw))
            if raw.hasPrefix("@@ ") {
                let parts=raw.split(separator:" ")
                guard parts.count>=3 else {continue}
                func number(_ s:Substring)->Int {
                    Int(s.dropFirst().prefix(while:{$0.isNumber})) ?? 0
                }
                old=number(parts[1]);new=number(parts[2])
                row.sign="@"
            } else if let first=raw.first," +-".contains(first) {
                if first != "+" {row.old=String(old);old+=1}
                if first != "-" {row.new=String(new);new+=1}
                row.sign=String(first);row.code=String(raw.dropFirst())
            }
            result.append(row)
        }
        return result
    }
}
struct Lines:View {
    let value:Comparison
    @Environment(\.colorScheme) var scheme
    var body:some View {
        let rows=ChangeLine.parse(value.delta)
        GeometryReader { space in
            ScrollView([.horizontal,.vertical]) {
                LazyVStack(alignment:.leading,spacing:0) {
                    ForEach(rows) { row in
                        let add=row.sign=="+", del=row.sign=="-", header=row.sign=="@"
                        let color:Color=add ? .green:del ? .red:.secondary
                        HStack(spacing:0) {
                            Group {
                                Text(row.old).frame(width:47,alignment:.trailing)
                                Text(row.new).frame(width:47,alignment:.trailing)
                            }.font(.system(size:11,design:.monospaced)).foregroundStyle(.secondary)
                            Divider().padding(.leading,13)
                            Text(header ? "":row.sign).foregroundStyle(color).font(mono.bold()).frame(width:32)
                            CodeText(text:row.code)
                                .font(.system(size:header ? 12:13,design:.monospaced))
                                .foregroundStyle(header ? Color.secondary:Color.primary)
                                .fixedSize().textSelection(.enabled).padding(.trailing,20)
                            Spacer(minLength:0)
                        }.frame(height:header ? 31:25)
                        .background(color.opacity(header ? 0.065:add || del ? (scheme == .dark ? 0.19:0.11) : 0))
                        .overlay(alignment:.leading){if add || del {color.opacity(0.75).frame(width:3)}}
                    }
                }.frame(minWidth:space.size.width,minHeight:space.size.height,alignment:.topLeading)
            }.defaultScrollAnchor(.topLeading)
        }.background(canvas).overlay {
            if value.delta.isEmpty { Text(tr(value.status)).font(.callout).foregroundStyle(.secondary) }
        }
    }
}

struct PairLine:Identifiable {
    var id:Int
    var left:ChangeLine?
    var right:ChangeLine?
    static func align(_ rows:[ChangeLine])->[PairLine] {
        var pairs=[PairLine](), removed=[ChangeLine](), added=[ChangeLine]()
        func flush(){
            for i in 0..<max(removed.count,added.count) {
                pairs.append(PairLine(id:pairs.count,left:i<removed.count ? removed[i]:nil,right:i<added.count ? added[i]:nil))
            }
            removed.removeAll();added.removeAll()
        }
        for line in rows {
            switch line.sign {
            case "-":if !added.isEmpty {flush()};removed.append(line)
            case "+":added.append(line)
            default:flush();pairs.append(PairLine(id:pairs.count,left:line,right:line))
            }
        }
        flush();return pairs
    }
}
struct ParallelChanges:View {
    let value:Comparison
    var preview=false
    @Environment(\.colorScheme) var scheme
    @State var condensed=false
    @State var find=false
    @State var query=""
    @State var position = -1
    @State var current:Int?
    func copy(_ old:Bool,_ pairs:[PairLine]){
        let lines=pairs.compactMap{old ? $0.left:$0.right}.filter{!$0.sign.isEmpty && $0.sign != "@"}.map(\.code)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator:"\n"),forType:.string)
    }
    func jump(_ matches:[Int],_ direction:Int,_ proxy:ScrollViewProxy) {
        guard !matches.isEmpty else {return}
        position=position<0 ? (direction>0 ? 0:matches.count-1):(position+direction+matches.count)%matches.count
        current=matches[position]
        proxy.scrollTo(matches[position],anchor:.center)
    }
    func column(_ line:ChangeLine?,old:Bool,against:String?)->some View {
        let accent:Color=old ? .red:.green
        let highlight=line?.sign==(old ? "-":"+")
        return HStack(alignment:.firstTextBaseline,spacing:0){
            Text(old ? line?.old ?? "":line?.new ?? "")
                .font(.system(size:11,design:.monospaced)).foregroundStyle(.secondary).frame(width:38,alignment:.trailing)
            Text(highlight ? (old ? "−":"+"):" ").font(mono).foregroundStyle(accent).frame(width:22)
            CodeText(text:line?.code ?? "",opposite:highlight ? against:nil,query:query)
                .font(.system(size:12.5,design:.monospaced)).textSelection(.enabled)
                .fixedSize(horizontal:false,vertical:true).padding(.trailing,8)
            Spacer(minLength:0)
        }.padding(.vertical,5).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
          .background(highlight ? accent.opacity(scheme == .dark ? 0.19:0.095):Color.secondary.opacity(line==nil ? 0.06:0))
          .overlay(alignment:.leading){if highlight {accent.opacity(0.8).frame(width:2)}}
    }
    func label(_ name:String,_ count:String,_ color:Color)->some View {
        HStack{Text(name).font(.callout.weight(.medium)).foregroundStyle(.secondary)
            Spacer();Text(count).font(mono).foregroundStyle(color)
        }.padding(.horizontal,15).frame(maxWidth:.infinity)
    }
    var body:some View {
        let all=PairLine.align(ChangeLine.parse(value.delta))
        let pairs=condensed ? all.filter{$0.left?.sign != " "}:all
        let targets=pairs.filter {row in
            if !query.isEmpty {return row.left?.code.localizedCaseInsensitiveContains(query)==true || row.right?.code.localizedCaseInsensitiveContains(query)==true}
            return row.left?.sign=="@"
        }.map(\.id)
        ScrollViewReader { proxy in
            VStack(spacing:0) {
                HStack(spacing:5) {
                    if find {
                        TextField(L("搜索差异","Search diff"),text:$query).textFieldStyle(.roundedBorder).onSubmit{jump(targets,1,proxy)}
                        Text("\(targets.count)").foregroundStyle(.secondary)
                    } else {
                        GeometryReader {geo in
                            HStack(spacing:4){
                                Text(preview ? tr("当前源码"):tr("修改前")).foregroundStyle(.secondary)
                                Text("−\(value.minus)").foregroundStyle(.red).font(mono)
                            }.frame(height:34)
                        }
                        GeometryReader {geo in
                            HStack(spacing:4) {
                                Text(preview ? L("拟恢复","Proposed"):tr("修改后")).foregroundStyle(.secondary)
                                Text("+\(value.plus)").foregroundStyle(.green).font(mono)
                            }.frame(height:34).offset(x:65)
                        }
                    }
                    Tool("chevron.up",L("上一处","Previous")){jump(targets,-1,proxy)}
                    Tool("chevron.down",L("下一处","Next")){jump(targets,1,proxy)}
                    Tool(find ? "xmark":"magnifyingglass",L("搜索差异","Search diff")){find.toggle();query=""}
                    Menu {
                        Button(condensed ? L("显示上下文","Show context"):L("折叠上下文","Hide context")){condensed.toggle()}
                        Button(L("复制左栏差异文本","Copy left diff text")){copy(true,pairs)}
                        Button(L("复制右栏差异文本","Copy right diff text")){copy(false,pairs)}
                    } label:{Image(systemName:"ellipsis")}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                }.font(.callout).padding(.horizontal,14).frame(height:34).background(.primary.opacity(0.025))
                Divider()
                ScrollView {
                    LazyVStack(spacing:0) {
                        ForEach(pairs){row in
                            Group {
                                if let line=row.left,line.sign=="@" || line.sign.isEmpty {
                                    Text(verbatim:line.code).font(.system(size:11,design:.monospaced)).foregroundStyle(.secondary)
                                        .padding(.horizontal,17).frame(maxWidth:.infinity,minHeight:26,alignment:.leading).background(.secondary.opacity(0.07))
                                } else {
                                    HStack(alignment:.top,spacing:0){
                                        column(row.left,old:true,against:row.right?.code)
                                        column(row.right,old:false,against:row.left?.code)
                                    }.fixedSize(horizontal:false,vertical:true)
                                }
                            }.id(row.id).background(current==row.id ? Color.accentColor.opacity(0.14):.clear)
                        }
                    }
                }.overlay{Divider().frame(width:1).frame(maxHeight:.infinity).background(Color(nsColor:.separatorColor)).allowsHitTesting(false)}
                .overlay(alignment:.trailing){
                    GeometryReader {g in
                        Canvas {ctx,size in
                            for row in pairs where row.left?.sign=="-" || row.right?.sign=="+" {
                                let y=CGFloat(row.id)/CGFloat(max(1,all.count))*size.height
                                ctx.fill(Path(CGRect(x:0,y:y,width:3,height:2)),with:.color(row.right?.sign=="+" ? .green:.red))
                            }
                        }.opacity(0.65).contentShape(Rectangle()).onTapGesture{p in
                            if let nearest=pairs.min(by:{abs(CGFloat($0.id)-p.y/g.size.height*CGFloat(all.count))<abs(CGFloat($1.id)-p.y/g.size.height*CGFloat(all.count))}) {proxy.scrollTo(nearest.id,anchor:.center)}
                        }
                    }.frame(width:5)
                }.overlay {if pairs.isEmpty {Text(tr(value.status)).padding(12).background(canvas).foregroundStyle(.secondary)}}
            }.background(canvas).onChange(of:query){_,_ in position = -1;current=nil}
        }
    }
}
