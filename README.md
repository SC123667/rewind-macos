<h1 align="center">Rewind for Mac</h1>

<p align="center">
  <strong>只撤销出错的那一步，保留后来的修改。</strong><br>
  <strong>Undo one AI edit. Keep what came next.</strong>
</p>

<p align="center">
  <a href="https://github.com/SC123667/rewind-macos/releases"><strong>下载试用版 · Download RC</strong></a> &nbsp; · &nbsp;
  <a href="https://sc123667.github.io/rewind-macos/"><strong>在线体验 · Try it</strong></a> &nbsp; · &nbsp;
  <a href="docs/interactive.mp4">30 秒演示 · 30s demo</a>
</p>

Rewind 是为 Codex 和 Cursor 开发的 Mac 原生编程时光机。选中一次任务，逐段查看代码，在副本里测试修复，再决定哪些改动值得留下。

Rewind is a native macOS time machine for Codex and Cursor. Pick a task, review the diff one edit at a time, and test the fix in a copy before applying it.

**本地记录 · 无需账号 · 无遥测** &nbsp; / &nbsp; **Local history · No account · No telemetry**

![在 Aurora 中选择任务、核对差异并提取补丁 · Inspect an Aurora task and extract selected edits](docs/keep.gif)

## 从一次改动开始 · Try one edit

打开内置的 **Aurora** 示例。假设 AI 改了夜间配色，你又手动改了标题。现在想恢复原来的颜色，保留新标题。

Open the built-in **Aurora** demo. An agent changed the night palette, then you edited the title. Restore the old colors while keeping your new title.

| 操作 · Action | 在示例中尝试 | Try it in Aurora |
| --- | --- | --- |
| ⌥⌘I | 选择「调整夜间配色」，查看修改依据。 | Select **Adjust night colors** and inspect the evidence. |
| ⇧⌘R | 在撤销预览中核对测试命令，比较两个副本。 | In the undo preview, review the command and compare the two copies. |
| ⇧⌘E | 回到任务，只提取选中的改动，导出补丁。 | Return to the task, choose the edits to keep and export a patch. |

[撤销 · Undo](docs/demo.gif) · [故障定位 · Find a regression](docs/located-en.png) · [找回文件 · Recover a file](docs/rescue.gif) · [九个案例 · Nine examples](examples/README.md)

## 安装与构建 · Install and build

**macOS 15+ · Apple silicon / Intel · 1.2.0 RC**

[试用版 · Release candidate](https://github.com/SC123667/rewind-macos/releases) 仅使用本地签名，尚未通过 Apple 公证，macOS 可能阻止打开。可在安装 Swift 6 和 Git 后，检查源码并在项目根目录执行以下命令。

The preview is ad-hoc signed and has no Apple notarization. macOS may block downloaded builds. To build locally, install Swift 6 and Git, review the source, then run these commands from the repository root.

```sh
./build.sh
open dist/Rewind.app
```

[中文说明](README.zh-CN.md) · [繁體中文](docs/Guide.zh-Hant.md) · [操作手册](docs/Handbook.zh-CN.md) · [Handbook](docs/Handbook.md) · [命令行 · CLI](docs/CLI.md) · [打包 · Packaging](docs/Release.md)

## 使用真实项目前 · Before recording a project

只记录启动后符合规则的已保存文本。任务中可能混有手动改动，请核对差异并保留独立备份。快照库默认明文保存。测试命令拥有当前用户的文件和网络权限。暂存需确认，Rewind 不会自动提交或推送。

History covers eligible text saved after recording starts. A task can include manual edits. Check the diff and keep a separate backup. The vault stores plaintext by default. Test commands run with your file and network permissions. Staging requires confirmation. Rewind never commits or pushes.

[隐私 · Privacy](docs/Privacy.md) · [安全报告 · Security](SECURITY.md) · [兼容性 · Compatibility](docs/Compatibility.md) · [性能实测 · Benchmarks](docs/Benchmarks.md)

## 社区与许可 · Community and license

[反馈问题 · Report a bug](https://github.com/SC123667/rewind-macos/issues/new/choose) · [讨论 · Discussions](https://github.com/SC123667/rewind-macos/discussions) · [参与开发 · Contribute](CONTRIBUTING.md) · [路线图 · Roadmap](ROADMAP.md) · [更新日志 · Changelog](CHANGELOG.md)

本项目采用 [MITNC-1.0](LICENSE)（MIT + NO CLAUDE）协议提供源码。第 2 条排除 Anthropic 及其定义的相关主体。项目仅接入 Codex 和 Cursor，禁止接入 Claude 或 Claude Code。

Source available under [MITNC-1.0](LICENSE) (MIT + NO CLAUDE). Section 2 excludes Anthropic and the parties it defines. Integrations are limited to Codex and Cursor. Claude and Claude Code integrations are prohibited in this project.
