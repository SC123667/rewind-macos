#!/bin/bash
# Optional publisher build. No network requests on normal source builds.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .work/sparkle-2.11.1
cd .work/sparkle-2.11.1
if [[ ! -f package.tar.xz ]]; then
    curl -fLsS --proto '=https' --retry 2 -o package.tmp https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-2.11.1.tar.xz
    mv package.tmp package.tar.xz
fi
echo 'd1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98  package.tar.xz' |shasum -a 256 -c -
tar xf package.tar.xz
