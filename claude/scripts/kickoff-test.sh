#!/usr/bin/env bash
# Self-test for kickoff.sh (state dir faked with PILOT_DIR).
set -u
d=$(dirname "$(readlink -f "$0")"); fail=0
chk() { [ "$1" = "$2" ] || { echo "FAIL: $3 (got '$1', want '$2')"; fail=1; }; }
t=$(mktemp -d) && trap 'rm -rf "$t"' EXIT
export HOME=$t PILOT_DIR=$t/state CLAUDE_CODE_SESSION_ID=s1
unset CLAUDE_PROJECT_DIR
k() { (cd "$t" && "$d/kickoff.sh" "$@"); }

f=$(k start); chk "$f" "$t/state/kickoff/status.md" "start prints the state file"
[ -f "$f" ] || { echo "FAIL: state file not created"; fail=1; }
chk "$(grep -c '^status: IN_PROGRESS' "$f")" 1 "new file is IN_PROGRESS"
chk "$(k start)" "$f" "start again resumes the same file"
chk "$(grep -c 'resumed from session' "$f")" 1 "resume is logged"
chk "$(ls "$t/state/kickoff" | wc -l)" 1 "resume creates no second file"

k close DONE >/dev/null; chk "$(grep '^status:' "$f")" "status: DONE" "close DONE"
k close CANCELLED >/dev/null; chk "$(grep '^status:' "$f")" "status: CANCELLED" "close CANCELLED"
k close BOGUS >/dev/null 2>&1; chk $? 1 "close with a bad status fails"
k status | grep -q "^$f$" && k status | grep -q '^status: CANCELLED' || { echo "FAIL: status prints path and status"; fail=1; }
k bogus 2>/dev/null; chk $? 2 "unknown command exits 2"

echo marker >>"$f"
f2=$(k new); chk "$f2" "$f" "new recreates the state file"
chk "$(grep -c marker "$f")" 0 "new file is fresh"
chk "$(ls "$t/state/kickoff" | wc -l)" 2 "new archives the previous one"
grep -l marker "$t"/state/kickoff/status-*.md >/dev/null || { echo "FAIL: archive lacks old content"; fail=1; }

r=$(k refactor start); chk "$r" "$t/state/refactor/status.md" "refactor uses its own file"
k refactor close DONE >/dev/null
chk "$(grep '^status:' "$f")" "status: IN_PROGRESS" "refactor does not touch the kickoff file"
chk "$(grep '^status:' "$r")" "status: DONE" "refactor close applies to its own file"
[ $fail -eq 0 ] && echo "kickoff-test: OK"; exit $fail
