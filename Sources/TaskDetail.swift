import SwiftUI
struct TaskDetail:View {
    @ObservedObject var m:Studio
    var body:some View {
        VStack(spacing:0){
            HStack{
                Text(L("任务详情","Inspector")).font(.headline)
                Spacer()
                Tool("xmark",L("关闭详情","Hide inspector")){m.details=false}
            }.padding(.horizontal,16).frame(height:52)
            Divider()
            if let frame=m.frame {
                ScrollView{
                    VStack(alignment:.leading,spacing:13) {
                        Text(frame.displayTitle).font(.title3.weight(.semibold)).textSelection(.enabled)
                        Text(frame.date.formatted()).font(.callout).foregroundStyle(.secondary)
                        LabeledContent(L("来源","Source"),value:frame.turn?.clientName ?? tr(frame.kind))
                        LabeledContent(L("位置","Snapshot"),value:"#\(m.index+1)")
                        LabeledContent(L("涉及文件","Files"),value:"\(frame.touched.count)")
                        if let git=frame.git {LabeledContent("Git",value:String(git.commit.prefix(8)))}
                        if let t=frame.turn {
                            Divider()
                            Text(L("修改依据","Attribution")).font(.headline)
                            Text(t.overlap ? L("存在重叠任务","Overlapping tasks"):L("有补丁证据的文件","Files with patch evidence")+" · \(t.evidence?.count ?? 0)").font(.callout)
                            Text(L("任务区间可能包含手动修改。请在片段列表中核对。","Manual changes may overlap. Review individual hunks.")).foregroundStyle(.secondary).font(.callout)
                        }
                        if !m.alerts.isEmpty {
                            Divider()
                            ForEach(m.alerts.prefix(5)){note in Text(note.label).font(.callout).foregroundStyle(.orange)}
                        }
                        if let last=m.lastCheck,last.0==frame.id {
                            Text(L("上次检查 · ","Last check · ")+last.1).font(.callout)
                        }
                        Divider()
                        Text(L("修改文件","Changed files")).font(.headline)
                        ForEach(frame.touched.prefix(60),id:\.self){path in
                            Button{m.read(path)}label:{Text(path).lineLimit(1).truncationMode(.middle).foregroundStyle(path==m.path ? Color.accentColor:Color.primary)}.buttonStyle(.plain).help(path)
                        }
                        if frame.touched.count>60 {Button(L("查看全部文件","All files")){m.fileNavigator=true}}
                    }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
                }
                Divider()
                VStack(spacing:9) {
                    Button{m.tryRestore(.undo)}label:{Text(L("预览并验证撤销","Preview and verify")).frame(maxWidth:.infinity)}.buttonStyle(.borderedProminent)
                    Button{m.extract()}label:{Text(L("提取修改…","Keep edits…")).frame(maxWidth:.infinity)}
                }.disabled(m.index==0 || frame.kind=="任务起点").padding(14)
            }
        }.background(.regularMaterial)
    }
}

struct LessonBar:View {
    @ObservedObject var m:Studio
    var body:some View {
        HStack(spacing:12) {
            Image(systemName:"lightbulb").foregroundStyle(Color.accentColor)
            VStack(alignment:.leading,spacing:3) {
                Text(L("保留新标题，只撤销配色","Keep the new title. Undo the palette.")).fontWeight(.semibold)
                Text(L("预览后按 ⇧⌘R，核对并运行命令。比较两份副本。","In the preview press ⇧⌘R, review the command and compare copies.")).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button(L("开始","Start")){m.pick(3);m.tryRestore(.undo);m.lesson=false}
            Tool("xmark",L("跳过","Skip")){m.lesson=false}
        }.padding(14).background(Color.accentColor.opacity(0.065))
    }
}
