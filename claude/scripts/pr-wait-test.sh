#!/usr/bin/env bash
# Self-test for pr-wait.sh with a gh stub (no network).
set -u
d=$(dirname "$(readlink -f "$0")"); fail=0
mkdir -p "/tmp/claude-$UID"; t=$(mktemp -d "/tmp/claude-$UID/pw.XXXX"); mkdir "$t/bin"
cat >"$t/bin/gh" <<STUB
#!/usr/bin/env bash
echo "stderr noise" >&2 # must never end up in the JSON
case "\$1 \$2" in
"pr view") case "\$*" in *baseRefName*) echo main ;; *) echo x >>$t/views
  st=OPEN; [ -f $t/merged ] && st=MERGED
  ck='[{"name":"ci","status":"COMPLETED","conclusion":"SUCCESS","startedAt":"2026-01-01T00:00:00Z"}]'; [ -f $t/nochecks ] && ck='[]'
  [ -f $t/red ] && ck='[{"name":"ci","status":"COMPLETED","conclusion":"FAILURE","detailsUrl":"https://github.com/o/r/actions/runs/123/job/1"}]'
  echo "{\"state\":\"\$st\",\"mergeable\":\"MERGEABLE\",\"mergeStateStatus\":\"CLEAN\",\"autoMergeRequest\":null,\"statusCheckRollup\":\$ck,\"headRefName\":\"b\",\"headRefOid\":\"abc\",\"isDraft\":false}" ;; esac ;;
"pr merge") echo "views at merge: \$(wc -l <$t/views)" >>$t/merge.log; touch $t/merged ;;
"run view") for i in \$(seq 1 100); do echo "log line \$i"; [ \$i = 10 ] && printf 'Expected: 2\nReceived: 3\n(fail) adds\n'; done ;;
*) exit 1 ;;
esac
STUB
chmod +x "$t/bin/gh"
export PATH=$t/bin:$PATH PR_REPO=o/r XDG_RUNTIME_DIR=$t PR_WAIT_POLL=0
chk() { [ "$1" = "$2" ] || { echo "FAIL: $3 (got '$1', want '$2')"; fail=1; }; }
reset() { rm -f "$t/views" "$t/merged" "$t/merge.log" "$t/nochecks" "$t/red"; }

reset; out=$("$d/pr-wait.sh" --merge 7 2>&1); chk $? 0 "merge rc"
grep -q 'RESULT MERGED' <<<"$out" || { echo "FAIL: not merged: $out"; fail=1; }
chk "$(grep -c 'stderr noise' <<<"$out")" 0 "gh stderr not in output on success"
chk "$(cut -d: -f2 "$t/merge.log" | tr -d ' ')" 2 "merge only after 2 green polls"

reset; out=$("$d/pr-wait.sh" 7 2>&1); chk $? 0 "no-automerge rc"
grep -q 'RESULT GREEN_NO_AUTOMERGE' <<<"$out" || { echo "FAIL: $out"; fail=1; }
chk "$(wc -l <"$t/views")" 2 "2 polls before GREEN_NO_AUTOMERGE"

reset; touch "$t/nochecks"; out=$(PR_WAIT_NOCHECK=0 "$d/pr-wait.sh" --merge 7 2>&1); chk $? 4 "no CI + --merge rc"
grep -q 'no CI runs on this PR' <<<"$out" || { echo "FAIL: diagnosis: $out"; fail=1; }
grep -q 'RESULT STOPPED' <<<"$out" || { echo "FAIL: not STOPPED"; fail=1; }
[ -f "$t/merge.log" ] && { echo "FAIL: merged without CI"; fail=1; }

reset; touch "$t/red"; out=$("$d/pr-wait.sh" 7 2>&1); chk $? 1 "red rc"
grep -q 'Received: 3' <<<"$out" || { echo "FAIL: failing assertion hidden: $out"; fail=1; }
grep -q 'log line 100' <<<"$out" || { echo "FAIL: log tail missing"; fail=1; }

rm -rf "$t"; [ $fail -eq 0 ] && echo "pr-wait-test: OK"; exit $fail
