# Rewind for Mac

**留下有用的改动，只撤销出错的部分。**

为 Codex 和 Cursor 开发的 Mac 原生编程时光机。逐段挑选改动，在副本里验证，再决定撤销、导出或暂存。历史保存在本机，无需账号和 API Key，无遥测。

[下载 Mac 试用版](https://github.com/SC123667/rewind-macos/releases) · [在线体验](https://sc123667.github.io/rewind-macos/) · [English](README.md) · [30 秒网页操作录屏](docs/interactive.mp4) · [原生界面导览](docs/walkthrough.mp4) · [打包指南](docs/Release.md) · [MITNC-1.0](LICENSE)

本项目按 MITNC-1.0（MIT + NO CLAUDE）协议提供源码。第 2 条排除 Anthropic 及其定义的相关主体。项目仅接入 Codex 和 Cursor，禁止接入 Claude 和 Claude Code。

![从任务中选择并提取修改](docs/keep.png)

## 先用示例试一次

在 macOS 15 或更新版本安装 Swift 6 和 Git。检查源码后，在仓库根目录执行 `./build.sh && open dist/Rewind.app`。1.2.0 为本地签名试用版，尚未公证。构建后可用 `./script/portable.sh "/path/to/writable/folder"` 创建便携版。

1. 打开 **Aurora**，选择调整夜间配色的任务。后面的任务还改过标题和刷新间隔。
2. 按 **⌥⌘I** 查看任务详情。在撤销预览中按 **⇧⌘R**，核对命令后运行。检查副本是否恢复原配色，同时保留新标题。
3. 想留下部分改动时按 **⇧⌘E**。核对补丁，可导出到新文件，在独立 Git 工作树试用，或确认后暂存。Rewind 不会自动提交或推送。

也可下载源码后打开[离线演示网页](docs/index.html)，用模拟数据体验选择性撤销、暂存、定位异常和找回文件。[九个可运行案例](examples/README.md) · [撤销动图](docs/demo.gif) · [找回文件](docs/rescue.gif)

## 接入真实项目前

只能恢复开始记录后收录的已保存文本。任务中可能混入手动修改，务必逐段检查，保留 Git 历史和独立备份。快照库默认明文。验证命令拥有当前用户的文件和网络权限，只执行可信项目中的可信命令。

[操作手册](docs/Handbook.zh-CN.md) · [命令行](docs/CLI.md) · [隐私](docs/Privacy.md) · [兼容性](docs/Compatibility.md) · [性能](docs/Benchmarks.md) · [安全报告](SECURITY.md)

[繁體中文](docs/Guide.zh-Hant.md) · [更新日志](CHANGELOG.md) · [路线图](ROADMAP.md) · [参与开发](CONTRIBUTING.md)
