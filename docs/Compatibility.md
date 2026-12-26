# Testing Rewind 1.2

| Configuration | Evidence for the local candidate |
| --- | --- |
| macOS 26.3.1 on Apple silicon | Native build, rendering, closed-window menu recording, CLI and simulated editor events |
| macOS 15, Intel | Deployment target and universal binary slice. Hardware and hosted CI runs pending |
| Codex and Cursor | Isolated protocol replay only. Use the demo before enabling any hooks |
| Swift packages, npm, pytest, Cargo, Go and Xcode projects | File-based command suggestions. Review commands, choose a scheme or destination if necessary and prepare dependencies |
| Other project layouts | Supply a trusted custom command |
| Automatic updates | Optional Sparkle build and offline signature rehearsal with a temporary key. The modified archive was rejected. No feed enabled in the standard candidate |

## Reproducible examples

Try these independently on a fresh Aurora project. Record the check result before applying changes.

| Question | Action | Expected result |
| --- | --- | --- |
| Can I undo the palette without losing the new title? | Verify frame 4 with the sample command in the undo preview | Current copy fails, proposed copy passes |
| When did the refresh interval change? | Check frames 3 through 6 for refreshInterval = 180 | Frame 5 passes and frame 6 fails |
| Can I export a file from a previous version? | Export Palette.swift from frame 4 in Rescue | A separate file contains the saved palette |

These fixtures are synthetic. For field reports, recreate the observation using invented files. Include the client version, OS, architecture, expected behavior, observed behavior and any relevant timing. Keep original paths, prompts, logs and screenshots private.

See [the executable examples](../examples/README.md) for Swift, Python, Node.js, Git and overlapping tasks. Report parsing is heuristic. Summary counts cannot establish that the same test cases ran.
