#!/bin/bash
source "$(dirname "$0")/../env.sh"
which_example=${1:-}
tool="$PWD/dist/Rewind.app/Contents/Resources/rewind"
[[ -x "$tool" ]] || { echo 'First run ./build.sh';exit 2; }
box=$(mktemp -d "$REWIND_WORK_DIR/example-XXXXXXXX")
trap 'rm -rf "$box"' EXIT
export REWIND_HOME="$box/Vault"
project="$box/Aurora"
mkdir "$project" "$box/out"
run_rewind(){ "$tool" --json --project "$project" "$@"; }
case "$which_example" in
    overlapping-agents|selective-staging)
        ./test.sh >"$box/results"
        if [[ $which_example == overlapping-agents ]];then
            grep '^PASS overlap starts fully deselected' "$box/results"
            grep '^PASS overlap reported as uncertain' "$box/results"
        else
            grep '^PASS stage one hunk only' "$box/results"
            grep '^PASS same-file manual staged hunk survives' "$box/results"
            grep '^PASS overlap leaves index byte-identical' "$box/results"
        fi
        exit 0;;
    swift-project) name=Main.swift; good='import Darwin; exit(0)'; bad='import Darwin; exit(1)'; check='swift -module-cache-path "$HOME/cache" Main.swift';;
    python-project) name=value.py; good='value = 1';bad='value = 2'; check='python3 -B -m unittest -v'
        printf 'import unittest, value\nclass Check(unittest.TestCase):\n    def test_value(self): self.assertEqual(value.value, 1)\n' >"$project/test_value.py";;
    node-project) name=value.js;good='module.exports = 1';bad='module.exports = 2';check='node check.js'
        echo 'require("node:assert").strictEqual(require("./value.js"),1)' >"$project/check.js";;
    undo-one-task|keep-manual-edits|find-regression|recover-deleted-files)
        name=Main.swift; good='let number = 1'; bad='let number = 2';check='grep -q "number = 1" Main.swift';;
    *) echo 'See examples/README.md for case names'; exit 2;;
esac
printf '%s\n' "$good" >"$project/$name"
run_rewind init --confirm >/dev/null
printf '%s\n' "$bad" >"$project/$name"
run_rewind snapshot 'Change the calculation' >/dev/null
case "$which_example" in
    find-regression)
        echo 'let number = 3' > "$project/$name"
        run_rewind snapshot 'Third version' >/dev/null
        run_rewind bisect 1 3 --test "$check" --confirm |grep '"candidate":2';;
    recover-deleted-files)
        rm "$project/$name"
        run_rewind snapshot 'Remove a source file' >/dev/null
        run_rewind restore-file 1 "$name" --output "$box/out" --confirm
        grep -Fx "$good" "$box/out"/Rewind-*/Main.swift
        test ! -e "$project/$name";;
    keep-manual-edits)
        echo 'let title = "Polar Lights"' >"$project/Title.swift"
        run_rewind snapshot 'My new title' >/dev/null
        run_rewind verify 2 --test 'grep -q "number = 1" Main.swift && grep -q "Polar Lights" Title.swift' --confirm |grep '"after":true'
        grep -Fx "$bad" "$project/$name";;
    *)
        run_rewind undo 2 --preview
        run_rewind verify 2 --test "$check" --confirm |grep '"after":true'|grep '"before":false'
        grep -Fx "$bad" "$project/$name";;
esac
echo "PASS $which_example"
