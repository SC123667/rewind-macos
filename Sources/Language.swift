import Foundation

enum Language:String,CaseIterable {
    case system,zh,en
    var title:String {
        switch self {
        case .system:return L("跟随系统","System")
        case .zh:return "简体中文"
        case .en:return "English"
        }
    }
    static var locale:Locale {Locale(identifier:english ? "en_US":"zh_CN")}
    static func fileCount(_ n:Int)->String {L("\(n) 个文件",n==1 ? "1 file":"\(n) files")}
    static var current:Language = .system
    static var english:Bool {
        current == .en || (current == .system && !(Locale.preferredLanguages.first ?? "en").hasPrefix("zh"))
    }
    static func load(_ h:History) {
        current=(try? String(contentsOf:h.home.child("language.txt"),encoding:.utf8)).flatMap(Language.init(rawValue:)) ?? .system
    }
}
func L(_ zh:String,_ en:String)->String {Language.english ? en:zh}
extension Frame {
    var displayTitle:String {
        if let t=turn,t.id != "example",t.id != "exampleRefresh" {
            let name=t.prompt.isEmpty ? t.clientName+L(" 任务"," task"):t.short
            return kind=="任务起点" ? L("开始 · ","Start · ")+name:name
        }
        if kind=="自动",Language.english,let sep=title.range(of:" 等 ",options:.backwards),title.hasSuffix(" 个文件") {
            return tr(String(title[..<sep.lowerBound]))+" · "+Language.fileCount(touched.count)
        }
        return ["示例","起点","恢复","自动","开始"].contains(kind) ? tr(title):title
    }
}

// Keep stored titles, event keys, raw enum values and user content independent
// of the display language, including vaults created by earlier releases.
private let strings:[String:String] = [
    "写入前":"Before applying changes", "建立极光主题":"Create Aurora theme", "调整夜间配色":"Adjust night colors", "加入城市列表":"Add city list",
    "设置预报刷新间隔":"Set forecast refresh interval", "更新窗口标题":"Rename window", "提高预报刷新频率":"Refresh forecasts more often",
    "示例":"Demo", "示例项目":"Demo project", "演示指令":"Example prompt", "示例项目 · 查看真实快照":"Demo project · Saved snapshots",
    "关于 Rewind":"About Rewind", "隐藏 Rewind":"Hide Rewind", "退出 Rewind":"Quit Rewind", "编辑":"Edit",
    "剪切":"Cut", "复制":"Copy", "粘贴":"Paste", "全选":"Select All", "窗口":"Window", "最小化":"Minimize",
    "打开快照目录":"Open vault", "继续全部记录":"Resume recording", "暂停全部记录":"Pause recording", "显示主窗口":"Show Rewind",
    "保存快照":"Save snapshot", "记录一轮…":"Start interval…", "菜单栏快照":"Menu bar snapshot", "记录中 · ":"Recording · ",
    "Rewind · 代码时光机":"Rewind · Code history", "Codex 日志 · ":"Codex logs · ", "Cursor · 已启用":"Cursor · On", "Cursor · 暂停":"Cursor · Paused",
    "已暂停":"Paused", "已排除":"Excluded", "已关闭":"Off", "当前项目":"Current project", "正在连接":"Connecting", "未开启":"Off",
    "正在检查":"Checking", "设置":"Settings", "多项目监听中":"Listening to projects", "等待 Hook":"Waiting for hook", "监听中":"Listening",
    "正在打开快照目录":"Opening vault", "此项目已排除":"Project excluded", "请先在任务 → 隐私中移除该目录的排除规则。":"Remove the folder exclusion in Tasks → Privacy first.",
    "选择项目":"Choose project", "打开项目…":"Open project…", "打开示例 · Aurora":"Open Aurora demo", "打开项目":"Open project",
    "在访达中查看当前项目":"Show project in Finder", "搜索记录或文件":"Search history or files", "搜索":"Find", "历史记录":"History",
    "立即重新扫描":"Rescan now", "保存命名快照":"Save named snapshot", "未找到相关记录":"No matching snapshots",
    "快照目录":"Vault", "范围与限制":"Coverage and limits", "显示或隐藏侧栏":"Toggle sidebar", "记录一轮":"Start interval", "结束本轮":"End interval",
    "从现在开始标记一轮修改，结束后可查看整轮差异":"Mark a start point and review the entire interval later",
    "此快照没有新变化":"No changes", "显示方式":"View", "并排":"Side by side", "统一":"Unified", "并排对比或统一差异":"Side by side or unified",
    "提取所选文件":"Export selected file", "还原整个快照到副本":"Export snapshot copy", "查看快照范围":"Show coverage", "更多恢复方式":"More recovery options",
    "自动记录":"Recording", "继续全部项目":"Resume all projects", "暂停全部项目":"Pause all projects", "任务 · ":"Tasks · ", " · 当前项目 ":" · Project ",
    "当前源码":"Current", "恢复副本":"Proposed", "修改前":"Before", "修改后":"After", "读取中":"Loading", "没有文件变化":"No file changes",
    "正在读取快照…":"Loading snapshots…", "选择一个源码文件夹开始记录":"Choose a source folder to start recording", "打开示例":"Open demo",
    "记录一轮修改":"Record an interval", "例如：重构登录页":"Refactor sign-in", "取消":"Cancel", "开始记录":"Start recording",
    "先保存起点。等 AI 完成后点「结束本轮」，就能一起预览或试撤期间的全部改动，包含你手动保存的修改。":"Save a starting point. Choose End interval to review or undo all changes during this interval, including manual edits.",
    "例如：导出功能正常":"Export works", "保存":"Save", "手动快照":"Manual snapshot", "快照覆盖范围":"Snapshot coverage", "知道了":"Got it",
    "操作未完成":"Could not complete operation", "好":"OK", "任务记录":"Task recording", "来源":"Source", "隐私":"Privacy",
    "选择会话目录":"Choose sessions folder", "找不到 Rewind 程序":"Rewind executable unavailable", "Codex 桌面端":"Codex Desktop",
    "自动记录其他项目":"Record other projects automatically",
    "开启后，将按桌面端的工作目录自动保存其他项目的任务指令和源码快照。切换监听范围或目录会中断当前跟踪。":"Save prompts and snapshots from other desktop projects. Changing the scope or folder interrupts active tracking.",
    "会话目录":"Sessions", "选择…":"Choose…", "默认":"Default", "识别方式":"Mode", "只读监听":"Follow logs", "同步 Hook":"Sync hook", "关闭":"Close",
    "Aurora 仅展示示例。打开项目后可设置该项目的记录方式。":"Aurora is a demo. Open a project to configure tracking.",
    "只读监听对应目录的新任务。日志可能延迟，起点有差异时会采用此前快照并标记。":"Follow new tasks in this folder. Late starts may use a previous snapshot and will be marked.",
    "将复制的三项配置合并到项目的 .codex/hooks.json，并在 Codex 中审核授权。开始和停止时最多等待 10 秒，未收到确认会放行。桌面端仍可通过日志记录，按任务去重。":"Merge the three entries into .codex/hooks.json and review them in Codex. Hooks wait up to 10 seconds. Desktop events are deduplicated by task.",
    "停止关联此项目的 Codex 任务。Cursor、普通文件快照和手动记录使用各自的设置。":"Stop matching Codex tasks for this project. Other recording options remain independent.",
    "记录当前项目的 Cursor 任务":"Record Cursor tasks for this project", "请先打开一个真实项目。":"Open a project first.", "连接 Cursor Agent":"Connect Cursor Agent",
    "1. 复制下方配置，合并到项目的 .cursor/hooks.json，保留其他已有命令。":"1. Merge the configuration into .cursor/hooks.json and keep existing commands.",
    "2. 打开上方开关并应用。让 Rewind 保持选中这个项目，在 Cursor 中提交任务。":"2. Enable recording and apply. Keep this project selected while starting a task.",
    "3. 任务结束后，在时间轴查看指令和本轮差异。切换项目会中断跟踪。":"3. Review the task on the timeline. Switching projects interrupts tracking.",
    "仅支持单目录工作区。请选择明确的模型，自动路由或未标明模型的任务会跳过。":"Single-folder workspaces only. Choose a specific model. Automatic and unidentified models are skipped.",
    "指令和源码在快照目录明文保存。同期手动编辑也可能计入任务差异。":"Prompts and code are stored as plaintext. Task changes may include manual edits.",
    "新任务只记录时间和源码差异，不保存指令。源码快照仍为明文。":"New tasks omit prompts. Source snapshots remain plaintext.",
    "已复制":"Copied", "复制 ":"Copy ", " Hook 配置":" hook config", "包含此电脑的程序及存储路径，请勿提交到仓库":"Contains local paths. Keep out of source control.",
    "应用":"Apply", "原始指令":"Prompt", "任务重叠":"Overlapping tasks", "记录此任务时已关闭指令保存。":"Prompt saving was disabled.", "未捕获有效用户指令":"No prompt captured",
    "按任务时间范围对比，可能包含其他进程或手动编辑。":"This interval can include edits by you or other tools.",
    "排除所选文件夹":"Exclude folders", "保存任务指令":"Save task prompts", "所有项目共用。设置只影响新记录，不删除已有历史。":"Applies to future captures in all projects. Existing history is kept.",
    "排除的文件夹":"Excluded folders", "排除当前项目":"Exclude this project", "添加…":"Add…", "还没有排除的文件夹":"No excluded folders", "移除排除规则":"Remove exclusion",
    "不再记录所选文件夹及其子目录，恢复副本也会跳过这些文件。项目内可用 .rewindignore 细分规则。":"Excluded folders and their contents are skipped during capture and recovery. Use .rewindignore for finer control.",
    "记录中":"Recording", "起点":"Baseline", "手动":"Manual", "自动":"Automatic", "恢复":"Recovery", "整轮":"Interval", "开始":"Start",
    "任务起点":"Task start", "监听中断":"Tracking interrupted", "已中断":"Interrupted", "已结束":"Completed", "日志监听":"Local logs",
    "开始保护":"Initial snapshot", "本轮任务":"Manual interval", "新增":"Added", "修改":"Modified", "删除":"Deleted",
    "恢复备份":"Restore backup", "恢复中断的写入":"Recover interrupted operation", "撤销这一轮":"Undo task", "提取此文件":"Export file", "还原整个快照":"Export snapshot",
    "无内容变化":"Unchanged", "超出前 50 项，仅列出路径":"Load to preview", "无法读取版本差异":"Unable to read diff",
    "三方合并不可用，请检查 Xcode 命令行工具。":"Merge unavailable. Check Xcode Command Line Tools.", "请先选择快照":"Choose a snapshot first.",
    "找不到所选文件":"Selected file unavailable.", "起点之前没有版本":"No earlier version.", "写入校验失败":"Write verification failed.",
    "有冲突或没有可导出的文件。":"Resolve conflicts or select files to export.", "导出路径异常":"Invalid export path.",
    "预览后项目已有变动。请重新生成预览。":"Project changed. Generate a new preview.", "排除规则已变化，请重新预览。":"Exclusions changed. Review again.",
    "非法的文件路径":"Invalid file path.", "无法安全分段，请按文件恢复。":"Cannot split this file safely. Restore the whole file.",
    "文件已变化、路径不安全或没有写入权限。请检查项目后重试。":"Check for a changed file, unsafe path, missing parent folder or denied permission.",
    "当前项目没有可恢复的备份。":"No backup available for this project.", "上次写入后文件又有编辑，已阻止覆盖。":"Later edits detected. Restore blocked.",
    "写入中断。请在记录诊断中检查备份，再恢复。":"Write interrupted. Check your backup under Health before restoring.",
    "另一个恢复操作正在进行。":"Another restore is in progress.", "请先恢复上次中断的写入。":"Recover the interrupted operation first.",
    "请先结束正在记录的任务。":"Finish recording the active task first.", "没有可应用的变化":"No changes to apply.",
    "此版本没有可溯源的文件。":"No file to trace in this revision.", "溯源支持最多 5,000 行。":"Trace supports up to 5,000 lines.",
    "无法安全读取 .rewindignore，已停止扫描。请使用不超过 64 KiB 的普通 UTF-8 文件。":"Invalid .rewindignore. Use a regular UTF-8 file up to 64 KiB.",
    "此项目已排除，未记录任何新内容。":"Excluded project. No new captures.", "请检查 .rewindignore。最多 512 条规则，不支持 ! 或 **。":"Check .rewindignore. Up to 512 rules. ! and ** are unsupported.",
    "记录达到上限，未保存本次任务。":"History full. Task was not saved.", "找不到任务起点":"Missing task baseline.",
    "无法读取 Codex 会话目录":"Codex sessions unavailable.", "历史记录与项目不匹配":"History belongs to a different project.",
    "已达 1,500 个快照，暂停记录。历史仍可读取。":"Recording paused at 1,500 snapshots. History remains available.",
    "快照内容校验失败，已停止。":"Snapshot integrity check failed.", "快照所在的卷未挂载。":"Vault volume disconnected.",
    "快照目录不可用，请检查 REWIND_HOME。":"Vault unavailable. Check REWIND_HOME.", "找不到这一轮的起始版本":"Missing starting snapshot.",
    "文件正在更新，稍后重试。":"File is changing. Try again.", "无效的快照索引":"Invalid snapshot index.",
    "无法确认文件位置":"Cannot verify file location.", "无法读取目录":"Cannot read directory.",
    "没有找到可保护的 UTF-8 源码或文本。":"No supported UTF-8 text files found.", "目录过大，请选一个较小的源码目录。":"Choose a smaller folder.",
    "请选一个独立的源码目录，并确认它仍然可访问。":"Select an accessible source folder outside the vault.",
    "超过试用版限制（5,000 个文本文件或 128 MiB），请选较小的源码目录。":"Select a smaller folder with up to 5,000 files or 128 MiB."
]
func tr(_ s:String)->String {
    guard Language.english else {return s}
    if let match=strings[s] {return match}
    for (prefix,label) in [("上次检查  ","Checked  "),("部分项目未记录 · ","Some projects skipped · "),("读取失败，请重试：","Read failed · "),("开始 · ","Start · "),("修改 ","Modified "),("删除 ","Deleted "),("新增 ","Added ")] where s.hasPrefix(prefix) {
        return label+String(s.dropFirst(prefix.count))
    }
    return s.replacingOccurrences(of:" · 等待 Hook",with:" · Waiting for hook")
        .replacingOccurrences(of:" · Hook 已连接",with:" · Hook connected")
        .replacingOccurrences(of:" · 日志延迟，使用上一快照",with:" · Late start, previous snapshot")
        .replacingOccurrences(of:" · 中途接入",with:" · Joined late")
        .replacingOccurrences(of:"日志监听",with:"Local logs")
        .replacingOccurrences(of:"Codex 桌面端",with:"Codex Desktop")
}
