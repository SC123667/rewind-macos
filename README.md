# Rewind for Mac

**Keep the good changes. Undo the bad ones.**

A native macOS time machine for Codex and Cursor. Undo one edit, test the fix in a copy and keep the changes you want in Git. Local history, no account, no telemetry, no API key.

[Download for Mac · RC](https://github.com/SC123667/rewind-macos/releases) · [Try the interactive demo](https://sc123667.github.io/rewind-macos/) · [中文](README.zh-CN.md) · [30s browser recording](docs/interactive.mp4) · [Native tour](docs/walkthrough.mp4) · [Build a preview](docs/Release.md) · [MITNC-1.0](LICENSE)

Source available under MITNC-1.0 (MIT + NO CLAUDE). Section 2 excludes Anthropic and the parties it defines. Rewind accepts Codex and Cursor integrations only. Claude and Claude Code integrations are prohibited in this project.

![Select a task, inspect the changes and extract a patch from Aurora](docs/keep.gif)

## Try it with sample code

On macOS 15+ with Swift 6 and Git, run `./build.sh && open dist/Rewind.app` from a reviewed checkout. This 1.2.0 preview is locally signed. The preview has no Apple notarization or live update feed. macOS may block downloads. For a portable copy run `./script/portable.sh "/path/to/writable/folder"` after building.

1. Open **Aurora**. Choose the palette task. The title and refresh interval were changed later.
2. Press **⌥⌘I** to inspect the evidence. Preview undo and press **⇧⌘R**. Review the command before running it. The proposed copy should restore the color and keep the title.
3. Or press **⇧⌘E** to keep selected changes. Inspect the patch, try it in a separate worktree or explicitly stage it in a Git project. Rewind never commits or pushes.

No Mac handy? Open [the demo page](docs/index.html) from a local copy of this repository. Try undo, staging, regression search and recovery with sample data. [Nine runnable examples](examples/README.md) · [Undo](docs/demo.gif) · [Recovery](docs/rescue.gif)

## Before using your own project

History covers eligible saved text after recording starts. A task can contain human edits. Review overlaps, back up your work and keep Git history. A verification copy runs trusted commands with your account permissions, including file and network access. The vault stores plaintext by default.

[Handbook](docs/Handbook.md) · [CLI](docs/CLI.md) · [Privacy](docs/Privacy.md) · [Compatibility](docs/Compatibility.md) · [Measurements](docs/Benchmarks.md) · [Security](SECURITY.md)

[繁體中文](docs/Guide.zh-Hant.md) · [Changes](CHANGELOG.md) · [Roadmap](ROADMAP.md) · [Contribute](CONTRIBUTING.md)
