import AppKit
import SwiftUI

extension Color {
    init(_ rgb:Int) {self.init(.sRGB,red:Double((rgb>>16)&255)/255,green:Double((rgb>>8)&255)/255,blue:Double(rgb&255)/255,opacity:1)}
}
let lime=Color(0xdcfa8b), orange=Color(0xff915c) // Dock artwork
let paper=Color(nsColor:.windowBackgroundColor), canvas=Color(nsColor:.textBackgroundColor)
let mono=Font.system(size:12,weight:.medium,design:.monospaced)

struct SidebarMaterial:NSViewRepresentable {
    func makeNSView(context:Context)->NSVisualEffectView {
        let view=NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }
    func updateNSView(_ v:NSVisualEffectView,context:Context){}
}

struct Tool:View {
    var name:String
    var hint:String
    var run:()->Void
    init(_ n:String,_ h:String,_ r:@escaping ()->Void){name=n;hint=h;run=r}
    var body:some View {
        Button(action:run) {
            Image(systemName:name).font(.system(size:14,weight:.medium))
                .frame(width:25,height:25).contentShape(Rectangle())
        }.buttonStyle(.accessoryBar).accessibilityLabel(hint).help(hint)
    }
}

struct TimeScale {
    var dates:[Double]
    var width:CGFloat
    var zoom:CGFloat
    var center:CGFloat
    var extent:Double {max(0.001,(dates.last ?? 0)-(dates.first ?? 0))}
    var origin:CGFloat {max(0,min(zoom-1,center*zoom-0.5))}
    func x(_ i:Int)->CGFloat {
        guard dates.indices.contains(i),let start=dates.first else {return 8}
        return 8+(CGFloat((dates[i]-start)/extent)*zoom-origin)*width
    }
    func nearest(_ x:CGFloat)->Int {
        var a=0,b=max(0,dates.count-1)
        while a<b {
            let mid=(a+b)/2
            if self.x(mid)<x {a=mid+1} else {b=mid}
        }
        return a>0 && abs(self.x(a-1)-x)<abs(self.x(a)-x) ? a-1:a
    }
}
struct Timeline:View {
    @ObservedObject var m:Studio
    @State var hover:Int?
    @State var drag:Int?
    @State var center:CGFloat=0.5
    @State var zoom:CGFloat=1
    @State var panning:CGFloat?
    @GestureState var factor:CGFloat=1
    @Environment(\.accessibilityReduceMotion) var reduce
    var show:Int {hover.flatMap{m.frames.indices.contains($0) ? $0:nil} ?? m.index}
    var dates:[Double] {
        var last = -Double.infinity
        return m.frames.map{f in last=max(last+0.001,f.date.timeIntervalSinceReferenceDate);return last}
    }
    func focus(_ i:Int) {
        guard let a=m.frames.first?.date,let b=m.frames.last?.date,b>a,m.frames.indices.contains(i) else {return}
        center=max(0,min(1,m.frames[i].date.timeIntervalSince(a)/b.timeIntervalSince(a)))
    }
    func draw(_ ctx:inout GraphicsContext,_ scale:TimeScale) {
        let first=scale.nearest(0),last=scale.nearest(scale.width+16)
        guard first<=last,m.frames.indices.contains(last) else {return}
        let cy:CGFloat=22
        func bar(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ color:Color){
            ctx.fill(Path(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerRadius:min(3,h/2)),with:.color(color))
        }
        bar(8,cy,scale.width,1,.secondary.opacity(0.25))
        let anchor=drag ?? m.anchor
        if let a=anchor {
            let l=scale.x(min(a,show)),r=scale.x(max(a,show))
            bar(l,4,max(1,r-l),34,Color.accentColor.opacity(0.11))
            bar(scale.x(a)-1,3,2,36,.accentColor)
        }
        var lastX:CGFloat = -8
        var laneEnds=[Int](repeating:-1,count:3)
        for i in first...last {
            let frame=m.frames[i],x=scale.x(i)
            let task=frame.turn != nil && frame.kind != "任务起点"
            if task || frame.startID != nil {
                let a=m.book.parent(i)
                let lane=laneEnds.firstIndex(where:{$0<=a}) ?? 2
                laneEnds[lane]=i
                let color:Color=frame.turn?.client == .cursor ? .purple:.accentColor
                bar(scale.x(a),CGFloat(lane*5+1),max(3,x-scale.x(a)),4,color.opacity(i==show ? 0.94:0.48))
            }
            if i>0,let point=frame.git,point.commit != m.frames[i-1].git?.commit {
                var diamond=Path()
                diamond.move(to:CGPoint(x:x,y:cy-6));diamond.addLine(to:CGPoint(x:x+5,y:cy))
                diamond.addLine(to:CGPoint(x:x,y:cy+6));diamond.addLine(to:CGPoint(x:x-5,y:cy));diamond.closeSubpath()
                ctx.fill(diamond,with:.color(.orange))
            }
            if x-lastX<4 && !task && frame.starred != true {continue}
            lastX=x
            let height=min(19,6+CGFloat(log2(Double(frame.touched.count+1)))*4)
            let color:Color=frame.starred==true ? .orange:task ? .accentColor:frame.kind=="手动" ? .purple:.secondary.opacity(0.45)
            bar(x-1.5,cy-height/2,3,height,color)
            if frame.starred==true {ctx.draw(Image(systemName:"star.fill"),in:CGRect(x:x-5,y:30,width:10,height:10))}
        }
        if let hover {bar(scale.x(hover)-4,10,8,24,Color.accentColor.opacity(0.18))}
        let marker=Path(ellipseIn:CGRect(x:scale.x(m.index)-5.5,y:cy-5.5,width:11,height:11))
        ctx.fill(marker,with:.color(canvas));ctx.stroke(marker,with:.color(.accentColor),lineWidth:2.5)
        var lastLabel:CGFloat = -100
        for i in first...last where scale.x(i)-lastLabel>78 {
            let x=scale.x(i)
            if x<0 || x>scale.width+16 {continue}
            let format:Date.FormatStyle=scale.extent/Double(scale.zoom)>86400 ? .dateTime.month(.twoDigits).day(.twoDigits):.dateTime.hour(.twoDigits(amPM:.omitted)).minute(.twoDigits)
            let text=Text(m.frames[i].date.formatted(format)).font(.system(size:10,design:.monospaced)).foregroundColor(.secondary)
            let pos=max(18,min(scale.width-2,x))
            ctx.draw(text,at:CGPoint(x:pos,y:44))
            lastLabel=pos
        }
    }
    func strip(_ scale:TimeScale)->some View {
        Canvas {ctx,_ in draw(&ctx,scale)}.clipped().contentShape(Rectangle())
        .background(TimelinePan {delta in
            let bounded=(scale.origin+0.5)/scale.zoom
            center=max(0,min(1,bounded-delta/(scale.zoom*scale.width)))
        })
        .overlay(alignment:.topLeading){
            if let hover,m.frames.indices.contains(hover),drag==nil {
                let f=m.frames[hover]
                VStack(alignment:.leading,spacing:3){
                    Text(f.displayTitle).lineLimit(1).fontWeight(.medium)
                    if let point=f.git {Text((f.branch ?? "HEAD")+" · "+String(point.commit.prefix(9))).font(.caption.monospaced())}
                    Text(f.date.formatted(date:.abbreviated,time:.standard)+" · "+Language.fileCount(f.touched.count)).font(.caption).foregroundStyle(.secondary)
                }.frame(width:212,alignment:.leading).padding(9).background(.regularMaterial,in:RoundedRectangle(cornerRadius:10))
                    .shadow(color:.black.opacity(0.12),radius:6,y:2)
                    .offset(x:max(0,min(scale.width-214,scale.x(hover)-115)),y:-67).allowsHitTesting(false)
            }
        }
        .onContinuousHover {phase in
            if case .active(let p)=phase {hover=scale.nearest(p.x)} else if drag==nil {hover=nil}
        }
        .gesture(DragGesture(minimumDistance:0).onChanged{e in
            if NSEvent.modifierFlags.contains(.option) {
                if panning==nil {panning=center}
                center=max(0,min(1,(panning ?? center)-e.translation.width/(scale.zoom*scale.width)))
            } else {
                if abs(e.translation.width)>6 {drag=scale.nearest(e.startLocation.x)}
                hover=scale.nearest(e.location.x)
                if m.travel != nil,let hover,hover != m.index {m.scrubbing=true;m.pick(hover)}
            }
        }.onEnded {e in
            defer {panning=nil;drag=nil;hover=nil;m.scrubbing=false}
            if panning != nil {return}
            let i=scale.nearest(e.location.x)
            if m.travel==nil,let a=drag,a != i {
                m.anchor=min(i,a);m.pick(max(i,a));m.showPanel(.compare)
            } else {m.pick(i)}
        })
        .simultaneousGesture(MagnifyGesture().updating($factor){v,state,_ in state=v.magnification}
            .onEnded{v in zoom=min(200,max(1,zoom*v.magnification))})
    }
    var body:some View {
        VStack(spacing:1){
            HStack(spacing:6) {
                if m.frames.indices.contains(show) {
                    let f=m.frames[show]
                    Text(f.date.formatted(.dateTime.hour().minute().second().locale(Language.locale))).monospacedDigit()
                    Text(f.displayTitle).lineLimit(1).foregroundStyle(.primary)
                    Text("· "+Language.fileCount(f.touched.count)).lineLimit(1)
                }
                Spacer()
                if let a=m.anchor {Button("A  #\(a+1)  ×"){m.anchor=nil}.buttonStyle(.link)}
                Tool(m.frame?.starred==true ? "star.fill":"star",L("切换书签","Toggle bookmark")){m.favorite(m.index)}
                Tool("minus.magnifyingglass",L("缩小","Zoom out")){withAnimation(reduce ? nil:.snappy){zoom=max(1,zoom/2)}}.disabled(zoom<=1)
                Tool("plus.magnifyingglass",L("放大","Zoom in")){focus(m.index);withAnimation(reduce ? nil:.snappy){zoom=min(200,zoom*2)}}
                Text("\(m.index+1) / \(m.frames.count)").monospacedDigit()
            }.font(.callout).foregroundStyle(.secondary).frame(height:26)
            HStack(spacing:9) {
                Tool("chevron.left",L("上一条","Previous")){m.pick(m.index-1)}.keyboardShortcut("[").disabled(m.index==0)
                GeometryReader {geo in
                    strip(TimeScale(dates:dates,width:max(1,geo.size.width-16),zoom:max(1,min(200,zoom*factor)),center:center))
                }.frame(height:m.travel==nil ? 52:64).accessibilityElement().accessibilityLabel(L("时间轴","Timeline"))
                .accessibilityAdjustableAction{d in m.pick(m.index+(d == .increment ? 1:-1))}
                .help(L("拖出区间进行对比，捏合缩放，按住 Option 拖动平移","Drag a range to compare, pinch to zoom, Option-drag to pan"))
                Tool("chevron.right",L("下一条","Next")){m.pick(m.index+1)}.keyboardShortcut("]").disabled(m.index+1>=m.frames.count)
            }
        }.padding(.horizontal,18).padding(.vertical,6)
        .onChange(of:m.index){_,i in focus(i)}
        .onChange(of:m.book.root){_,_ in zoom=1;center=0.5;hover=nil}
    }
}

private struct TimelinePan:NSViewRepresentable {
    var pan:(CGFloat)->Void
    final class Surface:NSView {
        var pan:((CGFloat)->Void)?
        var monitor:Any?
        override func hitTest(_ point:NSPoint)->NSView? {nil}
        override func viewDidMoveToWindow(){
            super.viewDidMoveToWindow()
            if let monitor {NSEvent.removeMonitor(monitor);self.monitor=nil}
            guard window != nil else {return}
            monitor=NSEvent.addLocalMonitorForEvents(matching:.scrollWheel){[weak self] e in
                guard let self,let w=self.window,e.window===w,w.attachedSheet==nil,
                      self.bounds.contains(self.convert(e.locationInWindow,from:nil)),
                      e.scrollingDeltaX != 0 else {return e}
                self.pan?(e.scrollingDeltaX)
                return nil
            }
        }
        deinit {if let monitor {NSEvent.removeMonitor(monitor)}}
    }
    func makeNSView(context:Context)->Surface {Surface()}
    func updateNSView(_ v:Surface,context:Context){v.pan=pan}
}
