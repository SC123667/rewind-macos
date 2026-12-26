#!/bin/bash
source "$(dirname "$0")/env.sh"
swiftc -j 6 -swift-version 5 -target "$(uname -m)-apple-macos15.0" Sources/{Keep,TestReport,Proof,Chronicle,Lab,FieldKit,SafeStore,Index,Panels,HookSetup,Management,Monitor,Investigation,Objects,Paths,Privacy,History,Timeline,Studio,Changes,Code,Codex,Bridge,Restore,Selection,Recovery,Insights,Language}.swift Tests/*.swift -o "$REWIND_WORK_DIR/tests"
"$REWIND_WORK_DIR/tests"
