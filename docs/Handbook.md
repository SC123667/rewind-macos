# Rewind for Mac · Handbook

## Terminal

The app bundles the CLI. Run the following from your project with the path to your own copy of the app. Quit the recorder using the same vault before `init` or `archive`. The recorder accepts snapshot requests for the current project. Frame numbers start at 1.

```sh
rewind="/Applications/Rewind.app/Contents/Resources/rewind"
"$rewind" init
"$rewind" init --confirm
"$rewind" --json status
"$rewind" snapshot "Before refactoring"
"$rewind" history
"$rewind" diff 1 2
"$rewind" undo 2 --preview
"$rewind" doctor
```

[Copy, archive and test commands](CLI.md). CLI output can contain source code and paths.

## Choosing a tool

| Your goal | Start with |
| --- | --- |
| Reverse a published commit with a new commit | [Git revert](https://git-scm.com/docs/git-revert) |
| Revisit a checkpoint inside Cursor | [Cursor checkpoints](https://cursor.com/changelog/0-44-x) |
| Index agent sessions alongside Git commits | [Entire CLI](https://github.com/entireio/cli) |
| Inspect saved edits across local tasks and try undoing individual hunks | Rewind |

## Recording and recovery

- **Projects.** Review eligible and skipped paths before adding a folder. Suspected secrets and prompt capture start unchecked in this review. Pin a folder to keep watching after you switch. Pause individual folders in Projects. Editor discovery is a separate opt-in. Newly discovered folders wait for review by default.
- **Undo.** A file mentioned in a patch event can still have manual edits. Unreported task files, intervening saves and multiple separate edits need inspection. Task attribution is an estimate. A new commit invalidates a pending write.
- **Rescue.** Browse a snapshot or its deleted files when the original folder is offline. Verify objects before exporting. Relinking copies the timeline to a folder with matching file fingerprints and leaves task integrations off. Inspect the destination before using it.
- **Try version.** Make a separate text copy or register a detached Git worktree at a captured commit. The worktree shares repository metadata. Missing assets and dependencies can appear as deletions. Use Git to remove linked worktrees. Commands require confirmation and run with your account privileges.
- **Git.** Compare a recorded file with recent commits, review tracked file status and identify commit boundaries in the timeline. New untracked files can still appear in Rewind history.
- **Privacy.** Audit historical text, remove a prompt or erase a path and exclude it. Other projects, existing exports, user labels and external copies can retain the same content. Export warnings use heuristics.
- **Updates.** Login launch and automatic GitHub checks are off by default. Tag builds include the repository name. Other local builds can supply it manually. Optional Sparkle builds support signed updates and a beta channel. The default build uses manual installation.

![Browse saved files in Rescue](rescue-en.png)

## Select just one hunk

You need macOS 15 or later, Apple silicon or Intel, and Xcode Command Line Tools with Swift 6 and Git. Choose English, Simplified Chinese or the system default from the globe menu. The demo works offline without an editor, an account, or a Git repository.

In a packaged build, choose **Try Aurora demo**. A standard app uses Application Support. A portable copy keeps the vault beside the app by default. Back up an older vault before opening it. The first migration keeps the old JSON and only updates SQLite going forward.

From the source directory run

```sh
./build.sh
open dist/Rewind.app
```

1. In **Aurora**, select **Adjust night colors** → **Undo task**. The comparison shows the current file and the proposed result.
2. In **Hunks**, keep both changes checked for a full undo, or clear the glow change to undo only the colors. Return to **Diff** to see the selection.
3. Choose **Export copy** to inspect the result separately. The later title *Polar Lights* and the 90-second refresh interval should survive.
4. Try **Apply to project** in the demo and confirm. Choose **Restore backup** in the bottom bar to reverse the last write.

![Choose the independent color and glow edits in the demo](hunks-en.png)

## Find the change

Search for `refreshInterval` with **⇧⌘F**. The demo shows 180 becoming 90. Click a match to reopen the task. Search compares lines containing your text in saved versions. Show more in batches of 100. Filter by source or path, group by file, or use a regular expression. Function mode looks for edits inside common named Swift, Python, Rust and JavaScript declarations. It uses simple brace and indentation rules. Strings, comments, unusual declarations and renames can confuse it. A local SQLite trigram index is built on demand for longer queries.

![Find a change across snapshots](search-en.png)

Right-click the last working snapshot to mark **A** and choose the first failing snapshot as **B**. Dragging a time range also opens **Compare**. Use **⇧⌘D** for two snapshots or the working tree. Export a forward Git patch for A → B, or review selective undo against today’s files. Check the patch in a separate checkout with `git apply --check` first. Only recorded text is represented. An interval gives clues about a regression, never proof of its cause.

Git keeps the commits you choose to share. An editor checkpoint belongs to that editor’s workflow. Rewind records saved text between commits and lets you inspect an older task against subsequent edits without changing your branch or index.

## Review and recover

- **Timeline.** Hover for details, click to jump, pinch to zoom, and pan horizontally or Option-drag. ⌘[ and ⌘] step through history. Mark favorites with the star. Height reflects file count. Overlapping intervals use up to three lanes.
- **Trace.** Open a changed file, then click a line’s source to revisit its snapshot. Attribution follows matching lines through up to 80 file revisions and 5,000 lines. A question mark flags uncertainty. Repeated lines, delayed logs and concurrent edits can mislead. Task association does not prove authorship.
- **Health.** Check the latest snapshot’s unique content objects, pending changes, recording status, session folder, hook state and last backup. This runs a fresh scan and may store eligible blobs. It checks the latest snapshot only.
- **Conflicts.** Resolve each file with **Keep current**, **Use pre-task file**, or independent hunks where available. Taking a whole pre-task file can discard later edits. Added and deleted files are selected as units. The split view supports inline highlights, change navigation, text search and collapsible context. Hunk previews can be shortened. Overlaps, uncertain boundaries and branch changes require explicit selection. Selection uses complete bytes. Use an export to inspect large changes.
- **Writing.** Save editor buffers and stop other writers first. Rewind checks saved content again, journals before/after references under `Backups`, and replaces eligible files individually. It refuses active tasks, stale previews, unsafe paths and unsupported writes. Missing subdirectories can be recreated. Exact, unique moves are paired. Whole-snapshot and single-file exports stay separate. A failure triggers a rollback attempt. Check **Health** after an interruption. Restore refuses to overwrite subsequent edits to affected files.
- **Limits.** Multi-file writes are not atomic. Disconnected disks, simultaneous writers and abrupt termination can leave partial results. Use **Backups** to inspect earlier operations or extract saved files. Journals depend on the vault’s object store. Existing POSIX permission bits are preserved for replacements. A missing file without recorded permissions is created with mode 0600. Extended attributes, ACLs and other metadata are outside the recovery model. Keep Git and independent backups.

Use **Open project** or drop a folder into the window. File events trigger captures in the selected project. Rewind reconciles about every minute, with eight-second polling when the event stream is unavailable. Press ⌘S for a named snapshot. **Start interval** and **End interval** mark a manual comparison. Close the window to continue recording in the menu bar. Quit with ⌘Q.

## Connect Codex

Click **Tasks** at the bottom of the window and choose **Codex**. The demo starts with cross-project discovery switched off.

| Option | Scope |
| --- | --- |
| Follow logs | Follows new log events matching the selected project, including compatible CLI sessions. This is the default for a folder you open. |
| Record other projects automatically | Opt in to automatic discovery of other Codex Desktop projects under the current home directory or mounted volumes. |
| Sync hook | Adds a synchronous checkpoint for the selected project. Choose **Set up hook** to preview the project configuration. |
| Off | Stops task association for that project. Periodic file snapshots still run for the selected directory. |

After confirmation Rewind merges its commands into the project’s `.codex/hooks.json`, backs up an existing file and checks the saved bytes. **Disconnect** removes matching commands. The manual copy option is also available. Review the commands in Codex before trusting them. Regenerate them if you move the app or vault. Generated commands contain local paths and should stay private. Rewind leaves global Codex configuration untouched.

Log association is best effort. A delayed event can miss the earliest change. Rewind marks late starts and overlapping turns. Changes made by people or other tools within the same interval may appear together. The integration depends on the observed local Codex JSONL format and may need updates as Codex evolves. A synchronous request times out after about ten seconds without blocking the rest of the session indefinitely.

## Connect Cursor Agent

Cursor uses project hooks and can run alongside Codex. Its switch is separate and off by default. Rewind does not open Cursor's chat database.

1. Open a real project folder in Rewind. Click **Tasks → Cursor**, choose **Set up hook**.
2. Review and confirm the proposed merge in the local `.cursor/hooks.json` for that project. Preserve existing commands. Keep the generated file private and regenerate it after moving the app or vault.
3. Approve the command in the client when prompted and keep that project selected or pinned. Use a single-folder Cursor workspace and select a specific model. Run a task and look for **Cursor** in the timeline.

The adapter uses the [Cursor hook protocol](https://cursor.com/docs/agent/hooks) with `beforeSubmitPrompt`, `stop` and `sessionEnd`. It waits up to four seconds for a checkpoint and lets prompt submission continue if recording is unavailable. Switching away from an unpinned project interrupts its Cursor tracking. Multiple workspace roots and missing or automatic model identifiers are skipped.

Only Codex and Cursor are supported. Events identifying Claude or Anthropic are excluded, including known model aliases. This filter uses reported metadata. An editor may not reveal its backend. Ordinary file snapshots and concurrent task intervals can still contain changes made by any process.

## Choose what to record

![Privacy settings](privacy-en.png)

Open **Tasks → Privacy**. These settings apply to all projects in the same vault.

- Turn off **Save task prompts** to keep task boundaries and code differences without saving new prompt text. This also suppresses the prompt before a synchronous request is written to disk.
- Choose **Exclude this project** or **Add…** to exclude entire folders, including their descendants. This prevents new captures and omits those paths from future exports of older snapshots. Folder paths are stored in local preferences. Changing a rule does not erase existing history.
- Place a UTF-8 `.rewindignore` file in the root of a project for file-level exclusions. These rules cover scans and recovery exports. They do not redact prompts.

```text
# Ignore any folder named private
private/
# Ignore only this top-level file
/local.json
# Ignore matching files under config
config/*.local.json
```

Matching is case-insensitive. Bare names match any component. A leading slash anchors to the project root. Patterns containing a path separator are relative to the root. Use `*` and `?` within one component. A trailing slash is optional. Negation and `**` are unsupported. Invalid, oversized or linked rule files stop the scan. The limits are 512 patterns and 64 KiB.

## Data and privacy

Open **Storage** to see the vault breakdown, tracked files, skipped paths, possible secrets and a counts-only diagnostic report. The list omits hidden entries and the contents of excluded folders. Rewind handles common nested `.gitignore` rules including wildcards, directory exclusions and exceptions. Check results before use. Global Git excludes and full Git pattern semantics are outside this preview.

The vault-wide policy trims ordinary automatic snapshots in the selected project. Bookmarks, task boundaries, manual saves, legacy indexes and backup references can keep usage above the soft budget. Erasing a project removes its history and backups and excludes it. Disconnect installed hooks separately. Exports stay on disk.

- **Local plaintext.** The vault stores project paths, supported file contents, and, when enabled, up to 65,536 characters of each captured user instruction. Rewind reads local session events and does not copy entire session logs. There is no telemetry or upload service.
- **Coverage.** Up to 25,000 supported UTF-8 files, 512 MiB per full scan and 2 MiB per file. Hidden paths, links, some credential-like filenames, dependencies, packages and unsupported formats are skipped. See [History.swift](../Sources/History.swift) for the actual rules. Filters cannot remove secrets embedded in ordinary source code.
- **Recovery.** Exports contain recorded text files. Binary assets, permissions, dependencies and other skipped files need a separate backup. Review any trial command before confirming. Rewind does not rewrite Git history. Keep Git and regular backups.
- **Retention.** Pause stops polling across projects. Quitting stops recording. Existing data stays on disk until removed. **Vault** opens the vault in Finder. Keep it outside public repositories.

### Encrypted storage

Pause recording, quit other instances and keep a backup. In Privacy create a macOS AES-256 sparse bundle, then open it in Finder. Secure the passphrase separately. Standard builds can optionally save a copy in Keychain. Select the mounted volume in **Copy and switch vault**, restart and reconfigure project hooks. Quit before ejecting and unlock before launch. The original vault remains at its old location. Export folders and the live hook queue are excluded from migration. Changing only the destination is separate from copying an existing vault.

### Paths

| Purpose | Default | Override |
| --- | --- | --- |
| Vault | `~/Library/Application Support/Rewind/Vault` | `REWIND_HOME` |
| Session logs | `~/.codex/sessions` | Choose **Sessions** in the app, or set `REWIND_SESSIONS_DIR` or `CODEX_HOME` |

Use absolute paths. A session directory chosen in the app takes precedence, followed by `REWIND_SESSIONS_DIR`, then `CODEX_HOME/sessions`. Choose **Change vault** in Storage and relaunch. The explicit environment override takes precedence. Existing data is not migrated.

```sh
open --env "REWIND_HOME=$HOME/RewindData" dist/Rewind.app
```

### Portable build

After building, run `./script/portable.sh "/path/to/empty/folder"`. The separate app uses `Rewind Data/Vault` next to itself unless `REWIND_HOME` is set. Use a private, writable location outside source control. Move the app and its data together. Project paths are absolute. Regenerate local hooks if you move the app or vault.

## Build and test

```sh
./test.sh
./build.sh --universal
```

See [release packaging](Release.md) for DMG, ZIP, signing and Cask generation. The universal build includes arm64 and x86_64. Builds are ad-hoc signed for local development and have not been notarized. See [CONTRIBUTING.md](../CONTRIBUTING.md) for an isolated development launch and fixture tests.

Rewind is an independent project. Both integrations are optional.
