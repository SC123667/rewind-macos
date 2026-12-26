# Rewind CLI 1.2

Use the executable inside Rewind.app/Contents/Resources. A Cask generated from this repository links the executable as rewind-ai to reduce naming conflicts. Substitute rewind-ai for rewind below when using that link. For portable use, call the portable app's executable. Run from the project directory or supply --project PATH. Keep output folders outside the project.

    rewind init
    rewind init --confirm
    rewind snapshot "Before refactoring"
    rewind --json status
    rewind history
    rewind diff 1 2
    rewind undo 2 --preview
    rewind keep 2 --output ../task-2.patch --confirm
    rewind risk 2
    rewind doctor
    rewind restore-file 2 Sources/App.swift --output ../copies --confirm
    rewind rescue 1 --output ../copies
    rewind archive --output ../First.rewind --confirm
    rewind archive --output ../Next.rewind --base ../First.rewind --confirm
    rewind recover ../Next.rewind --frame 1 --output ../copies --confirm

Review the intake before confirming. Quit the recorder using this vault for init and archive. While it runs, snapshot can request a capture of its active project. The recorder can refuse a request. After a timeout inspect history before retrying. Avoid sensitive titles. History numbers start at 1. Commands taking a history position also accept unique prefixes of at least six characters for a frame, task or commit, for example id:abc123. Use a number if a commit spans several frames.

Restore-file writes a separate copy under an existing parent directory. An archive is a plaintext directory. A base archive can supply unchanged objects for a new independent archive. Recovery creates Project and Vault in a new folder. Set REWIND_HOME to the new Vault for isolated inspection.

## Test commands

On a fresh six-frame Aurora sample, review the following checks before running them.

    rewind verify 4 --test "grep -q 'Color.indigo' Palette.swift && grep -q 'Polar Lights' Palette.swift" --confirm
    rewind bisect 3 6 --test 'grep -q "refreshInterval = 180" Forecast.swift' --repeat 2 --timeout 60 --confirm

Verify refuses ambiguous plans. Use the app to review or change individual hunks. A test can access other files and the network with your privileges. Each attempt uses a new text copy. Dependencies may be missing. An exit of 0 indicates success and 1 normally indicates failure. Other results, timeouts, detected environment errors and inconsistent repeats can interrupt the check. Use --linear if results can alternate. The CLI exits with 0 on command success and 2 on error, including a failing proposed check. Verify reports before and after booleans when both checks finish. JSON may contain source or paths. Errors go to stderr.

Pass --config /path/to/limits.json explicitly to verify or bisect. Only numeric limits are read. Command-line options override them. Keep repeats between 1 and 5 and timeout between 1 and 600 seconds. No test command is loaded from the repository.

    {"repeats":2,"timeout":120}

## Editors and shell

With completion initialized in zsh and rewind on PATH, inspect the output of rewind completion and use it in the current shell.

    source <(rewind completion)

For VS Code or Cursor, merge this task into your workspace tasks.json only if you want a manual snapshot command. Replace the executable path with your own. Keep machine-specific paths private.

    {
      "version": "2.0.0",
      "tasks": [{
        "label": "Rewind snapshot",
        "type": "process",
        "command": "/Applications/Rewind.app/Contents/Resources/rewind",
        "args": ["--project", "${workspaceFolder}", "snapshot", "Before refactor"],
        "problemMatcher": []
      }]
    }

## Optional MCP statistics

Run rewind --project PATH mcp --confirm as a local stdio process for a trusted client. The caller can use history_count and recent_counts without arguments. The latter reports at most 12 frame numbers and touched-path counts. There is no tool for reading code, file paths or prompts, selecting a different project, running commands or applying edits. The client can share the returned statistics. Stop the process to disconnect.

在项目目录使用内置工具。初始化先预检，再确认。记录器运行时只接受当前项目的快照请求。撤销只预览，单文件恢复另存副本。测试命令有当前账号权限，终端输出可能含路径和代码。命令行归档为明文，可在桌面端另选加密映像。

## Extract and check

`keep` exports the forward change from the historical baseline to the task endpoint. Choose a new file outside the project. Review with `git apply --stat` and `git apply --check` in the intended checkout. Use the app to narrow the selection, test it or stage after confirmation. A separate trial branch starts at HEAD and carries unstaged changes. Use `git diff --cached` to inspect all staged changes before committing.

Pass `--assets` to verify or bisect only when you trust the recorded Git resources. Capture covers selected text, project metadata and lockfiles. Prepare dependencies separately. Recognized summaries are derived from the first 64 KiB of combined output. Missing counts leave an exit-code comparison. A changed test definition or reduced count calls for manual review even if the command passed. The CLI may return a nonzero status with `after=true` when the check cannot establish a reliable result.
