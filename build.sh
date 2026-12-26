#!/bin/bash
source "$(dirname "$0")/env.sh"
stage="$(mktemp -d "$REWIND_WORK_DIR/build-XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Rewind.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" dist
architectures=("$(uname -m)")
case "${1:-}" in
  --universal) architectures=(arm64 x86_64) ;;
  "") ;;
  *) echo "Usage: ./build.sh [--universal]" >&2; exit 2 ;;
esac
flags=(-O)
if [[ -n "${REWIND_APPCAST:-}" ]]; then
    [[ "$REWIND_APPCAST" =~ ^https://[a-zA-Z0-9./_-]+$ && "${REWIND_UPDATE_KEY:-}" =~ ^[A-Za-z0-9+/]{43}=$ ]] || { echo 'Supply HTTPS appcast and EdDSA public key';exit 2; }
    ./script/sparkle.sh
    sdk="$PWD/.work/sparkle-2.11.1"
    flags+=(-F "$sdk" -framework Sparkle -Xlinker -rpath -Xlinker '@executable_path/../Frameworks')
    mkdir -p "$app/Contents/Frameworks"
    ditto --noextattr "$sdk/Sparkle.framework" "$app/Contents/Frameworks/Sparkle.framework"
    cp "$sdk/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE"
fi
files=()
for arch in "${architectures[@]}"; do
    swiftc -j 6 -swift-version 5 -target "$arch-apple-macos15.0" "${flags[@]}" Sources/*.swift -o "$stage/$arch"
    files+=("$stage/$arch")
done
lipo -create "${files[@]}" -output "$app/Contents/MacOS/Rewind"
cp Info.plist "$app/Contents/"
info="$app/Contents/Info.plist"
if [[ -n "${REWIND_REPOSITORY:-}" ]]; then
    [[ "$REWIND_REPOSITORY" =~ ^[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+$ ]] || exit 2
    plutil -insert RewindRepository -string "$REWIND_REPOSITORY" "$info"
fi
if [[ -n "${REWIND_APPCAST:-}" ]]; then
    plutil -insert SUFeedURL -string "$REWIND_APPCAST" "$info"
    plutil -insert SUPublicEDKey -string "$REWIND_UPDATE_KEY" "$info"
    plutil -insert SUEnableAutomaticChecks -bool false "$info"
    plutil -insert SUVerifyUpdateBeforeExtraction -bool true "$info"
fi
cp script/rewind "$app/Contents/Resources/"
cp LICENSE "$app/Contents/Resources/LICENSE"
cp Resources/Rewind.icns "$app/Contents/Resources/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
if [[ -e dist/Rewind.app ]]; then mv dist/Rewind.app "$stage/previous.app"; fi
mv "$app" dist/
lipo -archs dist/Rewind.app/Contents/MacOS/Rewind
echo 'Built dist/Rewind.app'
