#!/bin/bash
# Produce a separate portable copy from a built app, leaving the original intact.
set -euo pipefail
if [[ $# != 1 || -e "$1/Rewind.app" ]]; then
    echo "Usage: ./script/portable.sh <destination without Rewind.app>" >&2
    exit 2
fi
mkdir -p "$1"
destination="$(cd "$1" && pwd -P)"
source "$(dirname "$0")/../env.sh"
app="$destination/Rewind.app"
ditto --norsrc --noextattr dist/Rewind.app "$app"
/usr/libexec/PlistBuddy -c 'Add :RewindPortable bool true' "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
[[ "$(env -u REWIND_HOME "$app/Contents/MacOS/Rewind" --print-vault)" == "$destination/Rewind Data/Vault" ]]
echo "Portable build ready"
