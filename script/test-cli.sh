#!/bin/bash
source "$(dirname "$0")/../env.sh"
box="$(mktemp -d "$REWIND_WORK_DIR/cli-XXXXXXXX")"
trap 'rm -rf "$box"' EXIT
export REWIND_HOME="$box/Vault"
project="$box/Project 试用"
mkdir "$project" "$box/Recovered"
tool="$PWD/dist/Rewind.app/Contents/Resources/rewind"
call_rewind(){ "$tool" --project "$project" --json "$@"; }
echo 'let number = 1' >"$project/Main.swift"
call_rewind init |grep -q '"requiresConfirmation":true'
call_rewind init --confirm |grep -q '"frame":1'
for n in 2 3 4 5 6; do
    echo "let number = $n" >"$project/Main.swift"
    call_rewind snapshot "Revision $n" | grep -q "\"frame\":$n"
done
call_rewind status |grep -q '"changed":0'
call_rewind verify 6 --test 'grep -q "number = 5" Main.swift' --confirm --repeat 2 |grep -q '"after":true'
echo '{"repeats":2,"timeout":5}' >"$box/limits.json"
call_rewind verify 6 --config "$box/limits.json" --test 'grep -q "number = 5" Main.swift' --confirm |grep -q '"after":true'
call_rewind keep 6 --output "$box/selection.patch" --confirm |grep -q '"staged":false'
grep -q '^+let number = 6' "$box/selection.patch"
if call_rewind keep 6 --output "$box/selection.patch" --confirm 2>/dev/null; then exit 1; fi
call_rewind risk 3 |grep -q '"review"'
call_rewind restore-file 4 Main.swift --output "$box/Recovered" --confirm |grep -q directory
grep -q 'number = 4' "$box/Recovered"/Rewind-*/Main.swift
call_rewind completion |grep -q compdef
call_rewind mcp --confirm >"$box/statistics" <<'JSON'
{"jsonrpc":"2.0","id":1,"method":"initialize"}
{"jsonrpc":"2.0","method":"notifications/initialized"}
{"jsonrpc":"2.0","id":2,"method":"tools/list"}
{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"history_count"}}
{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"recent_counts"}}
{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"undo"}}
JSON
grep -q '6 frames' "$box/statistics"
grep -q 'touched paths' "$box/statistics"
grep -q '32602' "$box/statistics"
if grep -Eq 'Main.swift|let number|Project 试用' "$box/statistics"; then exit 1;fi
call_rewind history |grep -q '"frame":6'
call_rewind doctor |grep -q '"damaged":0'
call_rewind diff 1 2 |grep -q 'Main.swift'
call_rewind undo 2 --preview |grep -q 'Main.swift'
call_rewind bisect 1 6 --test 'grep -Eq "= [123]$" Main.swift' --confirm |grep -q '"candidate":4'
call_rewind rescue 3 --output "$box/Recovered" |grep -q directory
grep -q 'number = 3' "$box/Recovered"/Rewind-*/Main.swift
call_rewind archive --output "$box/Example.rewind" --confirm |grep -q '"frames":6'
grep -q 'number = 6' "$project/Main.swift"
mv "$project" "$box/Original"
mv "$REWIND_HOME" "$box/Detached"
call_rewind recover "$box/Example.rewind" --frame 2 --output "$box/Recovered" --confirm |grep -q directory
grep -q 'number = 2' "$box/Recovered"/Recovered-*/Project/Main.swift
echo 'PASS packaged CLI · keep, no-clobber, read-only MCP, verify, risk, restore-file, completion, JSON, init, snapshot, status, history, doctor, diff, preview, bisect, rescue, archive, recover'
