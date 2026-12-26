#!/bin/bash
source "$(dirname "$0")/../env.sh"
if [[ "$#" == 0 ]]; then dist/Rewind.app/Contents/MacOS/Rewind --render;else [[ "$1" == --reuse ]];fi
swift script/Tour.swift "$REWIND_WORK_DIR/Preview" "$PWD/docs/walkthrough.mp4"
