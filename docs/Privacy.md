# Privacy and storage

Rewind works without an account, analytics or a hosted model. Its default vault is local plaintext. A standard install uses Application Support. A portable app uses the adjacent Rewind Data folder. Developer overrides such as REWIND_HOME can redirect it. System-wide services, other apps and user commands manage their own files.

- **Recording** collects eligible saved text, project paths, file names, dates, changes, object hashes and optional Git information. Unsaved editor buffers are outside its scope. Review exclusions before the first capture. Filters can miss secrets.
- **Tasks** use local Codex session files or opt-in project hooks. A new project's intake starts with prompt saving unchecked. Existing preferences and older histories may contain prompts. Automatic discovery expands the recording scope. Inspect the selected session folder, pause recording or disconnect hooks from each project as needed.
- **Network** access is optional for checking public GitHub releases or a configured Sparkle feed and downloading updates. The server can see normal request metadata. Commands you run, editors and their extensions have separate network and filesystem access.
- **Sharing** an archive exposes historical code and relative paths. Archive checksums detect damage but do not authenticate authors. Keep archives on trusted storage. Inspect images, patches, CLI output and metadata before sharing.
- **Removal** can leave old vaults, hook backups, trials, exported files and external copies. Disconnect hooks, disable login launch, quit all instances and back up the vault before deleting an app. Use a mounted encrypted volume for sensitive data and keep its password separately.

## 隐私与存储

默认快照库和独立归档均为明文。常规安装使用系统应用支持目录，便携版使用旁边的 Rewind Data。收录内容包括符合规则的已保存文本、路径、修改时间和可选的 Git 信息。首次添加项目时默认不勾选保存指令。旧库、旧偏好和备份仍可能含有指令。排除规则可能漏掉敏感内容。

项目 Hook 和自动发现会扩大记录范围，请先检查项目与会话目录。应用没有遥测。开启更新会访问 GitHub 或发行方配置的 Sparkle 地址。主动执行的测试命令和其他客户端拥有各自的网络与文件权限。

归档保留历史文本与相对路径。校验只能发现损坏，无法证明来源可信。外发前先检查代码、命令行输出和截图。卸载前逐个解除 Hook、关闭登录项、退出并备份。原库、导出、试用副本和其他备份由你单独管理。敏感资料建议放在加密卷中。

## 1.2 controls

Discovery is off initially. If enabled, newly detected folders wait for approval by default. Review previously allowed projects separately. Snapshot titles, saved check commands and pre-upgrade copies can contain private information. Never put credentials in commands. Stored commands require explicit execution. The optional local MCP process exposes frame numbers and counts to its caller. A client may forward these data.

The optional encrypted archive wraps a temporary plaintext archive in an AES-256 disk image. The temporary directory is inside the vault. Crashes can leave remnants. Store the vault on an encrypted volume when required. Mount the image to access the archive and eject it when finished. The password is supplied to hdiutil through standard input. Keep it separately.

新发现的项目默认等待确认。命令、快照标题和升级副本可能包含敏感信息。删除历史后，隐藏的 .Upgrades 目录和已导出副本仍需单独检查。加密归档会在库内临时生成明文，异常中断时可能残留。使用后请推出已挂载的映像。

Verification stores a local summary and fingerprint in the vault. The app discards raw command output after analysis. Recovery drills create temporary plaintext copies. A crash may leave these copies behind. Redaction leaves migration backups, exported patches and separate worktrees intact.

验证会在快照库保存摘要和指纹，分析后丢弃原始命令输出。恢复演练会临时生成明文副本，异常退出可能留下文件。清理当前历史不会删除迁移备份、已导出的补丁和独立工作树。
