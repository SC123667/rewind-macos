#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# != 1 || ! "$1" =~ ^[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+$ ]]; then echo 'Usage: ./script/cask.sh owner/repository' >&2;exit 2;fi
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)
tag="${REWIND_TAG:-v$version}"
./script/channel.sh "$tag" >/dev/null
hash=$(shasum -a 256 "dist/Release/Rewind-$version-macOS-Universal.dmg" | cut -d' ' -f1)
cat <<RUBY
cask "rewind-ai" do
  version "$version"
  sha256 "$hash"

  url "https://github.com/$1/releases/download/$tag/Rewind-#{version}-macOS-Universal.dmg"
  name "Rewind"
  desc "Review and undo individual AI coding tasks"
  homepage "https://github.com/$1"

  depends_on macos: ">= :sequoia"

  app "Rewind.app"
  binary "#{appdir}/Rewind.app/Contents/Resources/rewind", target: "rewind-ai"
end
RUBY
