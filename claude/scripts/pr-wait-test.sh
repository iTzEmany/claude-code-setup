#!/usr/bin/env bash
# Self-test for pr-wait.sh with a gh stub (no network).
set -u
d=$(dirname "$(readlink -f "$0")"); fail=0
mkdir -p "/tmp/claude-$UID"; t=$(mktemp -d "/tmp/claude-$UID/pw.XXXX"); mkdir "$t/bin"
cat >"$t/bin/gh" <<STUB
#!/usr/bin/env bash
echo "stderr noise" >&2 # must never end up in the JSON
case "\$1 \$2" in
"pr view") case "\$*" in *baseRefName*) echo main ;; *"--json title"*) [ -f $t/notitle ] && exit 1; if [ -f $t/title ]; then cat $t/title; else echo "My title"; fi ;; *) echo x >>$t/views
  st=OPEN; [ -f $t/merged ] && st=MERGED
  ck='[{"name":"ci","status":"COMPLETED","conclusion":"SUCCESS","startedAt":"2026-01-01T00:00:00Z"}]'; [ -f $t/nochecks ] && ck='[]'
  [ -f $t/red ] && ck='[{"name":"ci","status":"COMPLETED","conclusion":"FAILURE","detailsUrl":"https://github.com/o/r/actions/runs/123/job/1"}]'
  echo "{\"state\":\"\$st\",\"mergeable\":\"MERGEABLE\",\"mergeStateStatus\":\"CLEAN\",\"autoMergeRequest\":null,\"statusCheckRollup\":\$ck,\"headRefName\":\"b\",\"headRefOid\":\"abc\",\"isDraft\":false}" ;; esac ;;
"pr merge") echo "views at merge: \$(wc -l <$t/views)" >>$t/merge.log; touch $t/merged ;;
"run view") for i in \$(seq 1 100); do echo "log line \$i"; [ \$i = 10 ] && printf 'Expected: 2\nReceived: 3\n(fail) adds\n'; done ;;
*title*) echo "My title" ;;
*) exit 1 ;;
esac
STUB
chmod +x "$t/bin/gh"
export PATH=$t/bin:$PATH PR_REPO=o/r XDG_RUNTIME_DIR=$t PR_WAIT_POLL=0
chk() { [ "$1" = "$2" ] || { echo "FAIL: $3 (got '$1', want '$2')"; fail=1; }; }
reset() { rm -f "$t/views" "$t/merged" "$t/merge.log" "$t/nochecks" "$t/red" "$t/notitle" "$t/title"; }

reset; out=$("$d/pr-wait.sh" --merge 7 2>&1); chk $? 0 "merge rc"
grep -q 'RESULT MERGED' <<<"$out" || { echo "FAIL: not merged: $out"; fail=1; }
chk "$(grep -c 'stderr noise' <<<"$out")" 0 "gh stderr not in output on success"
chk "$(cut -d: -f2 "$t/merge.log" | tr -d ' ')" 2 "merge only after 2 green polls"

reset; out=$("$d/pr-wait.sh" 7 2>&1); chk $? 0 "no-automerge rc"
grep -q 'RESULT GREEN_NO_AUTOMERGE' <<<"$out" || { echo "FAIL: $out"; fail=1; }
chk "$(wc -l <"$t/views")" 2 "2 polls before GREEN_NO_AUTOMERGE"
grep -qE '^[0-9:]+ PR #7 "My title": ' <<<"$out" || { echo "FAIL: title in lines: $out"; fail=1; }

# sanitising: quote, backslash, CR, leading newline, NUL, multibyte > 80 chars
reset; printf '\n\r\nA "q" \\b\r\0 c\nsecond line\n' >"$t/title"; out=$("$d/pr-wait.sh" 7 2>&1)
grep -qE '^[0-9:]+ PR #7 "A q b c": ' <<<"$out" || { echo "FAIL: sanitised title: $out"; fail=1; }
grep -q 'second line' <<<"$out" && { echo "FAIL: second title line shown"; fail=1; }
grep -q 'ignored null' <<<"$out" && { echo "FAIL: NUL warning"; fail=1; }
reset; printf '%s\n' "$(printf 'è%.0s' $(seq 1 100))" >"$t/title"; out=$("$d/pr-wait.sh" 7 2>&1)
iconv -f UTF-8 -t UTF-8 <<<"$out" >/dev/null 2>&1 || { echo "FAIL: invalid UTF-8 in output"; fail=1; }
grep -qE "^[0-9:]+ PR #7 \"(è){80}\": " <<<"$out" || { echo "FAIL: 80-char cut: $out"; fail=1; }
reset; printf -- '-n dash\n' >"$t/title"; out=$("$d/pr-wait.sh" 7 2>&1)
grep -qE '^[0-9:]+ PR #7 "-n dash": ' <<<"$out" || { echo "FAIL: dash title: $out"; fail=1; }
# the previous wait is stopped with the title in the line
reset; mkdir -p "$t/claude-pr-wait/o_r"; sleep 30 & echo $! >"$t/claude-pr-wait/o_r/7.pid"
out=$("$d/pr-wait.sh" 7 2>&1); wait $! 2>/dev/null
grep -qE '^[0-9:]+ PR #7 "My title": stopped the previous wait' <<<"$out" || { echo "FAIL: previous-wait line: $out"; fail=1; }

reset; touch "$t/notitle"; out=$("$d/pr-wait.sh" 7 2>&1); chk $? 0 "no title rc"
grep -qE '^[0-9:]+ PR #7: ' <<<"$out" || { echo "FAIL: bare PR #7: $out"; fail=1; }
grep -q 'RESULT GREEN_NO_AUTOMERGE' <<<"$out" || { echo "FAIL: no-title RESULT: $out"; fail=1; }

reset; touch "$t/nochecks"; out=$(PR_WAIT_NOCHECK=0 "$d/pr-wait.sh" --merge 7 2>&1); chk $? 4 "no CI + --merge rc"
grep -q 'no CI runs on this PR' <<<"$out" || { echo "FAIL: diagnosis: $out"; fail=1; }
grep -q 'RESULT STOPPED' <<<"$out" || { echo "FAIL: not STOPPED"; fail=1; }
[ -f "$t/merge.log" ] && { echo "FAIL: merged without CI"; fail=1; }

reset; touch "$t/red"; out=$("$d/pr-wait.sh" 7 2>&1); chk $? 1 "red rc"
grep -q 'Received: 3' <<<"$out" || { echo "FAIL: failing assertion hidden: $out"; fail=1; }
grep -q 'log line 100' <<<"$out" || { echo "FAIL: log tail missing"; fail=1; }

# gh down: 5 failures then STOPPED rc 5 (own stub dir, PATH first)
mkdir "$t/nogh"; printf '#!/usr/bin/env bash\nexit 1\n' >"$t/nogh/gh"; chmod +x "$t/nogh/gh"
reset; out=$(PATH=$t/nogh:$PATH "$d/pr-wait.sh" 7 2>&1); chk $? 5 "gh down rc"
grep -qE 'gh not responding \(5/5\)' <<<"$out" || { echo "FAIL: gh down: $out"; fail=1; }
grep -q 'RESULT STOPPED' <<<"$out" || { echo "FAIL: gh down not STOPPED"; fail=1; }

# repo unresolved: three causes (gh stub: auth status / repo view behaviour by env files)
mkdir "$t/g2"; cat >"$t/g2/gh" <<G2
#!/usr/bin/env bash
case "\$1 \$2" in
"auth status") [ -f $t/noauth ] && exit 1; exit 0 ;;
"repo view") [ -f $t/netdown ] && echo 'error connecting to api.github.com: dial tcp: lookup api.github.com: no such host' >&2; [ -f $t/notfound ] && echo 'GraphQL: Could not resolve to a Repository with the name x/y' >&2; exit 1 ;;
*) exit 1 ;;
esac
G2
chmod +x "$t/g2/gh"
runnorepo() { PATH=$t/g2:$PATH PR_REPO= "$d/pr-wait.sh" 7 2>&1; }
rm -f "$t/noauth" "$t/netdown"; touch "$t/noauth"; out=$(runnorepo); chk $? 5 "noauth rc"
grep -q 'gh is not logged in: run gh auth login' <<<"$out" || { echo "FAIL: noauth: $out"; fail=1; }
grep -q 'RESULT STOPPED' <<<"$out" || { echo "FAIL: noauth not STOPPED"; fail=1; }
rm -f "$t/noauth"; touch "$t/netdown"; out=$(runnorepo)
grep -q 'cannot reach GitHub (network)' <<<"$out" || { echo "FAIL: network: $out"; fail=1; }
rm -f "$t/netdown"; out=$(runnorepo)
grep -q 'cannot find the GitHub repo.*PR_REPO' <<<"$out" || { echo "FAIL: other: $out"; fail=1; }
# network text with auth failing -> network; "Could not resolve to a Repository" with auth ok -> repo message; no gh -> not installed
touch "$t/noauth" "$t/netdown"; out=$(runnorepo)
grep -q 'cannot reach GitHub (network)' <<<"$out" || { echo "FAIL: net before auth: $out"; fail=1; }
rm -f "$t/noauth" "$t/netdown"; touch "$t/notfound"; out=$(runnorepo)
grep -q 'cannot find the GitHub repo' <<<"$out" || { echo "FAIL: not-found treated as network: $out"; fail=1; }
rm -f "$t/notfound"
mkdir "$t/empty"; ln -s "$(command -v bash)" "$t/empty/bash"; for c in dirname cat mktemp rm grep date; do ln -s "$(command -v $c)" "$t/empty/$c"; done
out=$(PATH=$t/empty PR_REPO= "$t/empty/bash" "$d/pr-wait.sh" 7 2>&1)
grep -q 'gh is not installed' <<<"$out" || { echo "FAIL: not installed: $out"; fail=1; }
# mid-run: 5 failures with auth gone adds the hint
touch "$t/noauth"; reset; out=$(PATH=$t/g2:$PATH "$d/pr-wait.sh" 7 2>&1); chk $? 5 "midrun rc"
grep -q 'STOPPED: gh is not logged in' <<<"$out" || { echo "FAIL: midrun hint: $out"; fail=1; }

rm -rf "$t"; [ $fail -eq 0 ] && echo "pr-wait-test: OK"; exit $fail
