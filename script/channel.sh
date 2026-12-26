#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)
tag=$1
if [[ "$tag" == "v$version" ]]; then
    echo stable
elif [[ "$tag" =~ -(beta|rc)\.[1-9][0-9]*$ ]] && [[ "$tag" == "v$version$BASH_REMATCH" ]]; then
    echo preview
else
    echo "Expected v$version or a matching numbered beta/rc tag" >&2
    exit 2
fi
