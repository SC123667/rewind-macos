#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in ""|--verify) ;; *) echo 'Usage: ./script/build_and_run.sh [--verify]' >&2; exit 2;; esac
./build.sh
# Keep the development app separate from the user's actual history and session logs.
source ./env.sh
app="$PWD/dist/Rewind.app"
swift -e '
import AppKit
let path=CommandLine.arguments.last!
for app in NSRunningApplication.runningApplications(withBundleIdentifier:"org.rewindapp.Rewind") where app.bundleURL?.path==path {
    guard app.terminate() else {exit(2)}
    for _ in 0..<80 where !app.isTerminated {RunLoop.current.run(until:Date().addingTimeInterval(0.1))}
    if !app.isTerminated {exit(3)}
}' "$app"
open -n --env "REWIND_HOME=$REWIND_HOME" --env "REWIND_SESSIONS_DIR=$REWIND_SESSIONS_DIR" --env "TMPDIR=$TMPDIR" --env "HOME=$HOME" --env "CFFIXED_USER_HOME=$HOME" "$app"
if [[ "${1:-}" == "--verify" ]]; then
    for ((attempt=0; attempt<60; attempt++)); do
        if [[ -s "$REWIND_HOME/active.json" ]] && ps -axo comm= | grep -Fx "$app/Contents/MacOS/Rewind"; then
            echo "Development app and isolated vault ready"
            exit 0
        fi
        sleep 0.5
    done
    echo "Timed out waiting for Rewind and its isolated vault" >&2
    exit 1
fi
