#!/bin/bash
# Check only packages produced by the local release script.
source "$(dirname "$0")/../env.sh"
case "${1:-}" in --preview|--public) ;; *) echo 'Use --preview or --public' >&2; exit 2;; esac
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
base="Rewind-$version-macOS-Universal"
out="$PWD/dist/Release"
box=$(mktemp -d "$REWIND_WORK_DIR/preflight-XXXXXXXX")
mounted=false
cleanup() {
    if $mounted; then hdiutil detach "$mount" >/dev/null || return 1; fi
    rm -rf "$box"
}
trap cleanup EXIT
(cd "$out"; shasum -a 256 "$base.zip" "$base.dmg" >"$box/expected"; diff -u "$box/expected" SHA256SUMS)
ditto -x -k "$out/$base.zip" "$box"
dmg="$out/$base.dmg"
hdiutil verify -quiet "$dmg"
hdiutil attach -readonly -nobrowse -noautoopen -plist "$dmg" >"$box/info.plist"
mount=$(python3 -B -c 'import plistlib, sys; data=plistlib.load(open(sys.argv[1],"rb")); print(next(x["mount-point"] for x in data["system-entities"] if "mount-point" in x))' "$box/info.plist")
mounted=true
test "$(readlink "$mount/Applications")" = /Applications
for app in "$box/Rewind.app" "$mount/Rewind.app";do
    cmp LICENSE "$app/Contents/Resources/LICENSE"
    codesign --verify --deep --strict "$app"
    test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$version"
    lipo "$app/Contents/MacOS/Rewind" -verify_arch arm64 x86_64
done
diff -qr "$box/Rewind.app" "$mount/Rewind.app"
echo 'PASS universal ZIP and DMG contents, signatures, version and checksums'
if [[ $1 == --public ]]; then
    codesign -dv --verbose=4 "$box/Rewind.app" 2>&1 | grep '^Authority=Developer ID Application:' || {
        echo 'Public release blocked. Developer ID Application signature required.' >&2; exit 1;
    }
    codesign --verify --strict "$dmg"
    xcrun stapler validate "$dmg"
    xcrun stapler validate "$box/Rewind.app"
    spctl --assess --type execute --verbose "$box/Rewind.app"
    spctl --assess --type open --context context:primary-signature --verbose "$dmg"
    echo 'PASS distribution checks. Still test the downloaded build on a clean Mac.'
fi
