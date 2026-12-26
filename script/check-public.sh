#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Inspect the index so untracked development data never enters the archive.
git show :LICENSE | grep -Fx 'SPDX-License-Identifier: LicenseRef-MITNC-1.0' >/dev/null
git show :docs/LICENSE.txt | cmp - <(git show :LICENSE)
failed=0
while IFS= read -r -d '' f; do
  case "$f" in
    .work/*|.codex/*|.cursor/*|.env*|Vault/*|Backups/*|Recovered/*|dist/*|*.sqlite*|*.backup|*.dmg|*.patch|*.jsonl|*.log|*.pem|*.key|*.p12|*.command|*auth.json|*hooks.json)
      echo "Unexpected private or generated file: $f" >&2
      failed=1;;
  esac
  if [[ -L "$f" ]]; then echo "Unexpected symlink: $f" >&2; failed=1; fi
done < <(git ls-files -z)
if git grep --cached -IlE '(/Users/[^/[:space:]]+/|/Volumes/[^/]+/|BEGIN [A-Z ]*PRIVATE KEY|gh[pousr]_[a-zA-Z0-9]{30,}|sk-[a-zA-Z0-9_-]{30,})' -- '*.swift' '*.sh' '*.py' '*.html' '*.plist' '*.yml' '*.md' ':(exclude)script/check-public.sh'; then
    echo 'Check staged files for private paths or credentials.' >&2
    failed=1
fi
exit "$failed"
