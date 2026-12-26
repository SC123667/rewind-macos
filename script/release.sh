#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "$#" in
  0) ./build.sh --universal ;;
  1) [[ "$1" == --package-only ]] || exit 2 ;;
  *) exit 2 ;;
esac
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)
app=dist/Rewind.app
[[ "$version" == "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")" ]]
lipo "$app/Contents/MacOS/Rewind" -verify_arch arm64 x86_64
cmp LICENSE "$app/Contents/Resources/LICENSE"
codesign --verify --strict "$app"
mkdir -p .work dist/Release
stage=$(mktemp -d "$PWD/.work/package-XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/image"
copy="$stage/image/Rewind.app"
ditto --norsrc --noextattr "$app" "$copy"
base="Rewind-$version-macOS-Universal"
sign=${REWIND_SIGN_ID:-}
profile=${REWIND_NOTARY_PROFILE:-}
if [[ -n "$profile" && -z "$sign" ]]; then echo 'Developer ID required for notarization' >&2;exit 1;fi
if [[ -n "$sign" ]]; then
    framework="$copy/Contents/Frameworks/Sparkle.framework"
    if [[ -d "$framework" ]]; then
        sparkleVersion="$framework/Versions/B"
        for helper in "$sparkleVersion"/XPCServices/*.xpc "$sparkleVersion/Autoupdate" "$sparkleVersion/Updater.app" "$framework"; do
            codesign --force --timestamp --options runtime --sign "$sign" "$helper"
        done
    fi
    codesign --force --timestamp --options runtime --sign "$sign" "$copy"
    codesign --verify --deep --strict "$copy"
else
    echo 'Local ad-hoc preview. No Developer ID or notarization.'
fi
notarize() {
    xcrun notarytool submit "$1" --keychain-profile "$profile" --wait
    xcrun stapler staple "$2"
    xcrun stapler validate "$2"
}
if [[ -n "$profile" ]]; then
    ditto -c -k --keepParent "$copy" "$stage/submission.zip"
    notarize "$stage/submission.zip" "$copy"
fi
codesign --verify --strict "$copy"
ditto -c -k --keepParent --norsrc --noextattr "$copy" "$stage/$base.zip"
ln -s /Applications "$stage/image/Applications"
hdiutil create -quiet -fs HFS+ -format UDZO -volname Rewind -srcfolder "$stage/image" "$stage/$base.dmg"
if [[ -n "$sign" ]]; then codesign --timestamp --sign "$sign" "$stage/$base.dmg";fi
if [[ -n "$profile" ]]; then notarize "$stage/$base.dmg" "$stage/$base.dmg";fi
hdiutil verify -quiet "$stage/$base.dmg"
mv "$stage/$base.zip" "$stage/$base.dmg" dist/Release/
cd dist/Release
shasum -a 256 "$base.zip" "$base.dmg" >SHA256SUMS
shasum -a 256 -c SHA256SUMS
