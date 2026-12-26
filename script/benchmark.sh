#!/bin/bash
source "$(dirname "$0")/../env.sh"
swiftc -swift-version 5 -O -target "$(uname -m)-apple-macos15.0" Sources/{Keep,TestReport,Proof,Chronicle,Lab,FieldKit,SafeStore,Index,Monitor,Management,HookSetup,Objects,Investigation,Paths,Privacy,History,Codex,Bridge,Restore,Selection,Recovery,Insights,Language}.swift Benchmarks/main.swift -o "$REWIND_WORK_DIR/benchmark"
"$REWIND_WORK_DIR/benchmark" "$@"
