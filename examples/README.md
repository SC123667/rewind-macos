# Rewind examples

Build with `./build.sh` on macOS first. Run the commands below from the repository root. Each uses a disposable folder and isolated history. Review before running. Python and Node examples require their respective runtimes. Git and concurrent task cases use the native test suite and show the matching assertions. Those two cases take longer.

- [Preview a rollback](undo-one-task/README.md) · `./examples/run.sh undo-one-task`
- [Protect a later edit](keep-manual-edits/README.md) · `./examples/run.sh keep-manual-edits`
- [Stage one hunk](selective-staging/README.md) · `./examples/run.sh selective-staging`
- [Locate a failure](find-regression/README.md) · `./examples/run.sh find-regression`
- [Rescue a file](recover-deleted-files/README.md) · `./examples/run.sh recover-deleted-files`
- [Review overlapping tasks](overlapping-agents/README.md) · `./examples/run.sh overlapping-agents`
- [Run Swift](swift-project/README.md) · `./examples/run.sh swift-project`
- [Run unittest](python-project/README.md) · `./examples/run.sh python-project`
- [Run Node](node-project/README.md) · `./examples/run.sh node-project`
