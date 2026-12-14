#!/usr/bin/env bash
# Self-test of risk-map.sh: a temp repo, one commit changing covered, uncovered and non-code lines, a fake lcov.
set -u
S=$(cd "$(dirname "$0")" && pwd)/risk-map.sh
t=$(mktemp -d); trap '~/.claude/scripts/cleanup.sh via "$t" >/dev/null 2>&1' EXIT
cd "$t" && git init -q && git config user.email t@t && git config user.name t
printf 'a\nb\nc\nd\ne\n' >src.py; echo x >README.md; git add . && git commit -qm base
printf 'a\nB\nC\nd\nE\nF\n' >src.py; echo y >README.md; git commit -qam change
# lines 2,3 covered; 5 uncovered; 6 not executable (absent from DA); absolute SF path
printf 'SF:%s/src.py\nDA:1,1\nDA:2,3\nDA:3,1\nDA:4,1\nDA:5,0\nend_of_record\n' "$t" >lcov.info
out=$("$S" lcov.info HEAD)
fail=0
check() { grep -qxF "$1" <<<"$out" || { echo "FAIL: missing line: $1"; fail=1; }; }
check 'src.py: 5'
check 'src.py: 2-3'
check 'README.md'
check 'Opus review: no'
echo "x = 1" >login.py; git add . && git commit -qm auth
out2=$("$S" lcov.info HEAD); grep -qxF 'Opus review: yes (login.py)' <<<"$out2" || { echo "FAIL: opus yes: $(tail -1 <<<"$out2")"; fail=1; }
echo 'password = 1' >>src.py; git commit -qam pw
out2=$("$S" lcov.info HEAD); grep -qxF 'Opus review: yes (src.py)' <<<"$out2" || { echo "FAIL: opus diff match: $(tail -1 <<<"$out2")"; fail=1; }
printf 'export const author = 1;\nconst token = 2;\n' >ui.ts; git add . && git commit -qm ts
out2=$("$S" lcov.info HEAD); grep -qxF 'Opus review: no' <<<"$out2" || { echo "FAIL: JS export/author/token flagged: $(tail -1 <<<"$out2")"; fail=1; }
sha=$(git rev-parse HEAD)
[ "$("$S" lcov.info HEAD~1..HEAD)" = "$("$S" lcov.info "$sha")" ] || { echo "FAIL: range and sha differ"; fail=1; }
"$S" missing.info HEAD 2>/dev/null && { echo "FAIL: missing lcov accepted"; fail=1; }
u=$("$S" 2>&1); rc=$?
[ $rc -eq 2 ] && grep -q "Usage: risk-map.sh" <<<"$u" && grep -q "lcov comes from.*vitest" <<<"$u" && grep -q "cargo llvm-cov" <<<"$u" || { echo "FAIL: usage output (rc=$rc): $u"; fail=1; }
[ $fail -eq 0 ] && echo "risk-map-test: OK"
exit $fail
