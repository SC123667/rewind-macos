# Contributing to Rewind

## Project scope · 项目范围

Contributions are distributed under [MITNC-1.0](LICENSE). The supported languages are English and Chinese. Keep integrations limited to Codex and Cursor. Do not add Claude or Claude Code integrations, or remove the source filters and exclusion tests.

贡献内容采用 [MITNC-1.0](LICENSE) 协议。仅维护中文和英文，客户端限 Codex 和 Cursor。禁止接入 Claude 或 Claude Code，保留相关来源过滤及排除测试。

Use macOS 15 or newer and Xcode Command Line Tools with Swift 6. The app is built directly with Swift, AppKit and SwiftUI. There are no third-party Swift dependencies.

## Local checks

- Run `./test.sh` for filesystem, recovery, hook, session routing and portability tests. Fixtures are synthetic. A private test home and build caches live under `.work/`.
- Use `./script/build_and_run.sh --verify` for an isolated development launch. It rebuilds and reopens the checkout's app with a test vault and empty session directory. Quit the development copy before launching normally.
- With a built app and a desktop session, run `./script/test-cursor.sh`. It replays synthetic Cursor events through the actual GUI and hook executable in a disposable vault. It uses Python 3 and does not launch Cursor or touch editor settings.
- Run `./build.sh --universal` for both CPU architectures. Check with `lipo dist/Rewind.app/Contents/MacOS/Rewind -verify_arch arm64 x86_64`.
- Run `./script/check-public.sh` after staging changes. It checks the Git index for unexpected files and local paths. Always inspect the diff too. Keep generated hook JSON, histories and real session data private.
- To regenerate preview images, run `bash -c 'source ./env.sh && dist/Rewind.app/Contents/MacOS/Rewind --render'` from a graphical session. Inspect the generated demo in `.work/Preview/` before using it in documentation.

## Code map

| File | Responsibility |
| --- | --- |
| Sources/Paths.swift | Runtime paths, discovery boundaries, per-vault settings |
| Sources/Privacy.swift | Directory exclusions, prompt retention and project ignore rules |
| Sources/History.swift | Scanning, content-addressed storage and project indexes |
| Sources/Codex.swift | Incremental JSONL reading, turn boundaries and project routing |
| Sources/Bridge.swift | Client-specific hook generation, request and acknowledgement |
| Sources/Restore.swift | Diff, three-way merge and recovery export |
| Sources/Selection.swift, Sources/Preview.swift | Byte-preserving hunk selection and conflict decisions |
| Sources/Recovery.swift | Preflight, journal, file swaps, rollback and restore |
| Sources/Insights.swift, Sources/Review.swift | Line attribution and health checks |
| Sources/Language.swift | Interface language and display of legacy labels |
| Sources/Studio.swift | Serial history queue, app state and recording lifecycle |

For bug reports, include the macOS version, CPU architecture, steps using an artificial project and the expected result. When reporting a parser problem, create a minimal synthetic JSONL example in the test code. Never paste real credentials, prompts or proprietary code.

## Project tools

FieldKit.swift handles Git reads and recovery copies. Station.swift owns the project, rescue, trial, Git, privacy and update views. SafeStore.swift contains history redaction, vault copying and image creation.

- Run `./script/benchmark.sh --stress` to include mixed histories. After a build, `./script/soak.sh 60` checks ten pinned folders in a temporary vault for at least one minute. Supply 86400 for a day on an awake test Mac. The script requires Python 3 and a graphical session.
- Set `REWIND_DISK_TEST=1` for the optional encrypted image test. It creates an empty temporary image with a random passphrase and never stores it in Keychain.

- Run `./script/benchmark.sh` for the independent file and history fixtures. Report the platform, filesystem and cold versus warm behavior. See [the measurement notes](docs/Benchmarks.md).
- Run `./script/demo.sh` after a local build to regenerate the three native Aurora GIFs using ImageIO. Verify that only demo source and generic labels are visible.
- In a graphical session, run `bash -c 'source ./env.sh && dist/Rewind.app/Contents/MacOS/Rewind --render --large-history'` for the large timeline check. The `--test-menu` flag checks recording with a closed window in an isolated workspace.
- Review [packaging](docs/Release.md) and [security](SECURITY.md) before sharing artifacts.

SQLite transactions and shared file maps live in Index.swift. Monitor.swift handles FSEvents. Objects.swift packs larger text objects. Investigation.swift manages search and interval proposals. Workbench.swift hosts the range, search, storage and recovery views. HookSetup.swift edits project configuration, while Management.swift implements retention and backup review.

## Good first issues

- Add a synthetic mixed-edit example to Tests/OneTests.swift and assert both the proposed removal and surviving code.
- Check the keyboard focus order in Travel at 880 × 530 and report the tab sequence with Reduce Motion on.
- Check the English and Chinese quick starts in a fresh checkout using only Aurora images.

Use the good first issue label when opening these tasks on GitHub. For design questions, start a Discussion with a small made-up timeline and describe what should survive. Avoid real paths, prompts and vaults.

Run ./script/test-cli.sh and ./script/test-cursor.sh after building. Both use synthetic projects. Run ./script/tour.sh after a UI change. A reviewer should check each caption against its rendered image.

## Good first issues

- Add a synthetic adjacent-edit case with repeated lines to Tests/ReleaseEleven.swift. Confirm ambiguous lines stay unchecked.
- Check command search with Unicode filenames, combining accents and two equal project names.
- Test keyboard focus in the compact window and describe the VoiceOver announcements.
- Review the Traditional Chinese quick start using only Aurora.

For an example gallery, submit invented cases with an expected result and one reproducible check. Include no client logs. After Discussions opens, use Ideas for feature requests and vote with reactions.

## First contributions · 首次参与

Try [an example](examples/README.md). Good first issues include a synthetic failing test summary, a keyboard-only Aurora walkthrough or a translation fix. Include the platform and the smallest invented input that reproduces the behavior. Use the private reporting route in [SECURITY.md](SECURITY.md) for sensitive issues.

从[可执行案例](examples/README.md)开始，适合首次参与的任务包括增加测试报告样例、核对纯键盘操作和改进翻译。提交前运行 `./test.sh`，暂存拟公开的文件后运行 `./script/check-public.sh`。只提交虚构数据，勿上传真实对话、路径或快照库。安全问题请按[安全说明](SECURITY.md)私下报告。
