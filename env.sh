#!/bin/bash
# Keep the test home and build caches separate from the normal app.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
export REWIND_WORK_DIR="$(pwd -P)/.work"
export HOME="$REWIND_WORK_DIR/home"
# Some Swift drivers trap on long or multibyte temporary paths. In that case
# keep the caller's temporary location (or use the platform default).
candidate="$REWIND_WORK_DIR/tmp/"
if [[ ${#candidate} -lt 80 ]] && ! printf '%s' "$candidate" | LC_ALL=C grep -q '[^ -~]'; then
    export TMPDIR="$candidate"
else
    export TMPDIR="${TMPDIR:-$(getconf DARWIN_USER_TEMP_DIR)}"
fi
export CFFIXED_USER_HOME="$HOME" XDG_CACHE_HOME="$REWIND_WORK_DIR/cache"
export CLANG_MODULE_CACHE_PATH="$REWIND_WORK_DIR/modules" SWIFT_MODULECACHE_PATH="$REWIND_WORK_DIR/modules"
export REWIND_HOME="$REWIND_WORK_DIR/test-vault" CODEX_HOME="$HOME/.codex"
export REWIND_SESSIONS_DIR="$CODEX_HOME/sessions"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
mkdir -p "$HOME" "$TMPDIR" "$XDG_CACHE_HOME" "$CLANG_MODULE_CACHE_PATH" "$REWIND_SESSIONS_DIR"
