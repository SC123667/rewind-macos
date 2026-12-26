#!/bin/bash
source "$(dirname "$0")/../env.sh"
python3 -B script/soak.py dist/Rewind.app/Contents/MacOS/Rewind "$1"
