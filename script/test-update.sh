#!/bin/bash
# Offline rehearsal. Ephemeral keys pass through pipes, never the Keychain.
source "$(dirname "$0")/../env.sh"
box="$(mktemp -d "$REWIND_WORK_DIR/update-XXXXXXXX")"
trap 'rm -rf "$box"' EXIT
./script/sparkle.sh
sdk="$REWIND_WORK_DIR/sparkle-2.11.1"
cp -R LICENSE Sources Info.plist Resources script build.sh env.sh "$box/"
mkdir -p "$box/.work/sparkle-2.11.1"
cp "$sdk/package.tar.xz" "$box/.work/sparkle-2.11.1/"
cd "$box"
swift -e 'import CryptoKit;import Foundation;let k=Curve25519.Signing.PrivateKey();print(k.rawRepresentation.base64EncodedString());print(k.publicKey.rawRepresentation.base64EncodedString())' | (
    read -r key
    read -r pub
    export REWIND_APPCAST=https://example.invalid/updates.xml REWIND_UPDATE_KEY="$pub"
    ./build.sh </dev/null
    codesign --verify --deep --strict dist/Rewind.app
    otool -L dist/Rewind.app/Contents/MacOS/Rewind |grep 'Sparkle.framework'
    test "$(plutil -extract SUPublicEDKey raw dist/Rewind.app/Contents/Info.plist)" = "$pub"
    ditto -c -k --keepParent dist/Rewind.app update.zip
    signature="$(printf '%s\n' "$key" | "$sdk/bin/sign_update" --ed-key-file - -p update.zip)"
    printf '%s\n' "$key" | "$sdk/bin/sign_update" --ed-key-file - --verify update.zip "$signature"
    echo "PASS Sparkle test archive signed and verified offline"
    printf 'changed' >>update.zip
    if printf '%s\n' "$key" | "$sdk/bin/sign_update" --ed-key-file - --verify update.zip "$signature" >/dev/null 2>&1;then exit 1;fi
    echo "PASS changed archive rejected"
)
