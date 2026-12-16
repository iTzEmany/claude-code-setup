#!/usr/bin/env bash
# Self-test for health.sh and the health line of context.sh start (fake repo, fake HOME, PATH without jq; no time assertions).
set -u
d=$(dirname "$(readlink -f "$0")"); fail=0
chk() { [ "$1" = "$2" ] || { echo "FAIL: $3 (got '$1', want '$2')"; fail=1; }; }
has() { grep -qF -- "$2" <<<"$1" || { echo "FAIL: $3 (got '$1', want '$2')"; fail=1; }; }
T=$(mktemp -d) && trap 'rm -rf "$T"' EXIT
REAL_PATH=$PATH
# PATH without jq: symlinks to the tools health.sh and install.sh need
mkdir "$T/nojq"
for x in bash env dirname readlink cmp grep cat mktemp ls find sort tr cut sed head tail rm date git python3 wc; do
  p=$(command -v "$x") && ln -s "$p" "$T/nojq/$x"
done

new() { # fresh fake repo + linked fake ~/.claude in $T/n; sets R, H, CLAUDE_DIR
  PATH=$REAL_PATH
  n=$((${n:-0} + 1)); B=$T/$n; R=$B/repo; H=$B/home; mkdir -p "$R/claude/systemd" "$R/claude/agents" "$R/claude/hooks" "$R/claude/skills/s" "$H/.claude"
  cp "$d/../../install.sh" "$R/"; cp -r "$d" "$R/claude/scripts"; rm -rf "$R/claude/scripts/__pycache__"
  : >"$R/claude/systemd/claude-evals.timer"; : >"$R/claude/systemd/claude-evals.service"
  echo rules >"$R/claude/CLAUDE.md"; printf '#!/bin/sh\n' >"$R/claude/hooks/h.sh"; chmod +x "$R/claude/hooks/h.sh"
  echo '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"$HOME/.claude/hooks/h.sh"}]}]}}' >"$R/claude/settings.json"
  export HOME=$H CLAUDE_DIR=$H/.claude PILOT_DIR=$B/state PATH=$REAL_PATH
  export SYSTEMD_USER_DIR=$B/units XDG_CONFIG_HOME=$B/xdg # install.sh must never reach the live ~/.config/systemd
  export PILOT_PROC=$B/fp DETECTIVE_MARK_DIR=$B/det XDG_RUNTIME_DIR=$B/run # never the real /tmp markers and queues
  mkdir -p "$PILOT_PROC" "$DETECTIVE_MARK_DIR" "$XDG_RUNTIME_DIR/claude-heavy.queue" "$XDG_RUNTIME_DIR/claude-devices"
  mkdir -p "$B/fs"; printf '#!/bin/sh\necho "$@" >>"%s/calls"\nfor x in $FAKE_RELOAD; do echo "$x"; done\n[ -z "$FAKE_SLEEP" ] || sleep "$FAKE_SLEEP"\n' "$B" >"$B/fs/systemctl"; chmod +x "$B/fs/systemctl"
  export SYSTEMCTL=$B/fs/systemctl FAKE_RELOAD=no FAKE_SLEEP= # never the host systemctl
  "$R/install.sh" >/dev/null
  rm -f "$B/calls"
  mkdir -p "$SYSTEMD_USER_DIR/timers.target.wants"; ln -s "$SYSTEMD_USER_DIR/claude-evals.timer" "$SYSTEMD_USER_DIR/timers.target.wants/claude-evals.timer" # what `systemctl --user enable` does
}
run() { bash "$R/claude/scripts/health.sh"; }

new; chk "$(run)" "" "healthy: no output"
chk "$(run | wc -l)" 0 "healthy: no line"

new; rm "$CLAUDE_DIR/skills/s"; out=$(run)
chk "$(wc -l <<<"$out")" 1 "one line"; has "$out" "⚠ setup: 1 links missing" "missing link named"; has "$out" "$R/install.sh" "fix command"
new; rm "$CLAUDE_DIR/skills/s" "$CLAUDE_DIR/agents"; has "$(run)" "2 links missing" "counts links"
new; printf '#!/bin/sh\n' >"$R/claude/hooks/new.sh"; has "$(run)" "1 links missing" "new unlinked hook counts"

new; echo '{"hooks":{}}' >"$R/claude/settings.json"; out=$(run)
chk "$(wc -l <<<"$out")" 1 "settings: one line"; has "$out" "settings differ" "settings drift named"; has "$out" "install.sh settings diff" "settings fix"

new; rm "$R/claude/hooks/h.sh" "$CLAUDE_DIR/hooks/h.sh" 2>/dev/null; out=$(run)
has "$out" "hook not found: h.sh" "dangling hook named"
new; sed -i 's#\$HOME/.claude/hooks/h.sh#~/.claude/hooks/gone.py arg#' "$R/claude/settings.json"; cp "$R/claude/settings.json" "$CLAUDE_DIR/settings.json"
has "$(run)" "hook not found: gone.py" "tilde hook, with args, named"

new; rm "$CLAUDE_DIR/skills/s"; echo '{"hooks":{}}' >"$R/claude/settings.json"; out=$(run)
chk "$(wc -l <<<"$out")" 1 "two problems: one line"; has "$out" "links missing" "two: links"; has "$out" "settings differ" "two: settings"

new; export PATH=$T/nojq; out=$(run)
chk "$(wc -l <<<"$out")" 1 "no jq: one line"; has "$out" "jq missing" "jq named"; has "$out" "sudo apt install jq" "jq fix"
rm "$R/claude/hooks/h.sh" "$CLAUDE_DIR/hooks/h.sh"; has "$(run)" "hook not found: h.sh" "no jq: hooks still checked (python3)"

new; export PATH=$T/nojq; "$R/install.sh" --check >/dev/null; chk $? 1 "install --check exits 1 without jq"
has "$("$R/install.sh" --check)" "jq" "install --check names jq"

# behaviour evals: failed case named, passing result silent
new; mkdir -p "$CLAUDE_DIR/state/evals"; echo '{"cases":[{"name":"a","passed":true},{"name":"b","passed":false},{"name":"c","passed":false}]}' >"$CLAUDE_DIR/state/evals/last.json"
out=$(run); chk "$(wc -l <<<"$out")" 1 "evals: one line"; has "$out" "behaviour evals failed (b,c)" "evals: names"; has "$out" "python3 -I ~/.claude/scripts/evals.py" "evals: fix"
echo '{"cases":[{"name":"a","passed":true}]}' >"$CLAUDE_DIR/state/evals/last.json"; chk "$(run)" "" "evals: all passed, silent"
echo '{"cases":[{"name":"a","passed":false,"skipped":true}]}' >"$CLAUDE_DIR/state/evals/last.json"; out=$(run); [[ $out != *"evals failed"* ]] || { echo "FAIL: skipped counted as failed"; fail=1; }
echo '{"cases":[],"error":"claude not found: x"}' >"$CLAUDE_DIR/state/evals/last.json"; has "$(run)" "behaviour evals error (claude not found: x)" "evals: error result"
touch -d "20 days ago" "$CLAUDE_DIR/state/evals/last.json"; out=$(run); has "$out" "behaviour evals not run for 20 days" "evals: stale"; has "$out" "systemctl --user start claude-evals.service" "evals: stale fix"
echo '{"cases":[{"name":"a","passed":false,"skipped":true},{"name":"b","passed":false,"skipped":true}]}' >"$CLAUDE_DIR/state/evals/last.json"
out=$(run); has "$out" "2 eval cases skipped (budget)" "evals: skips reported"; has "$out" "evals.py --budget 3.6" "evals: skip fix"
touch -d "20 days ago" "$CLAUDE_DIR/state/evals/last.json"; rm "$SYSTEMD_USER_DIR/timers.target.wants/claude-evals.timer" # disabled: unit link stays
[[ $(run) != *"behaviour evals"*"eval cases"* && $(run) != *"not run for"* && $(run) != *skipped* ]] || { echo "FAIL: timer disabled (unit link kept), still nagging"; fail=1; }
echo '{"cases":[],"error":"x"}' >"$CLAUDE_DIR/state/evals/last.json"; has "$(run)" "behaviour evals error (x)" "evals: error still reported without timer"
echo 'garbage' >"$CLAUDE_DIR/state/evals/last.json"; has "$(run)" "health check evals failed" "evals: unreadable result reported"

# lib.sh unloadable: no marker deleted, check reported
new; rm "$R/claude/scripts/lib.sh" "$CLAUDE_DIR/scripts/lib.sh" 2>/dev/null; printf 'owner proc-9999-1\n' >"$DETECTIVE_MARK_DIR/dead"
out=$(run); [ -f "$DETECTIVE_MARK_DIR/dead" ] || { echo "FAIL: marker deleted without lib.sh"; fail=1; }; has "$out" "health check markers failed" "no lib.sh: reported"

# not a link: repo checks skipped, no crash
new; rm "$CLAUDE_DIR/CLAUDE.md"; echo x >"$CLAUDE_DIR/CLAUDE.md"; chk "$(run)" "" "unlinked CLAUDE.md: skipped"

# context.sh start
new; rm "$CLAUDE_DIR/skills/s"; in='{"session_id":"s1","source":"startup","cwd":"'$B'"}'
out=$(bash "$R/claude/scripts/context.sh" start <<<"$in"); chk $? 0 "context exit"
has "$(jq -r .hookSpecificOutput.additionalContext <<<"$out")" "⚠ setup: 1 links missing" "jq present: line inside additionalContext"
new; in='{"session_id":"s1","source":"startup","cwd":"'$B'"}'
out=$(bash "$R/claude/scripts/context.sh" start <<<"$in"); has "$out" "Reply to the user in Italian" "healthy: normal message"
has "$(jq -r .hookSpecificOutput.additionalContext <<<"$out")" "Telegram" "healthy: telegram line kept"; [[ $out != *"⚠"* ]] || { echo "FAIL: healthy context has a warning"; fail=1; }
new; export PATH=$T/nojq; out=$(bash "$R/claude/scripts/context.sh" start <<<"$in"); rc=$?
chk $rc 0 "no jq: exit 0"; has "$out" "⚠ setup: jq missing" "no jq: plain line"; chk "$(wc -l <<<"$out")" 1 "no jq: one plain line"

# hooks: working forms are never flagged (K-17), broken ones are named
hk() { python3 -c 'import json,sys; print(json.dumps({"hooks":{"Stop":[{"hooks":[{"type":"command","command":sys.argv[1]}]}]}}))' "$1" >"$CLAUDE_DIR/settings.json"; }
PATH=$REAL_PATH; mkdir -p "$T/sp dir"; printf '#!/bin/sh\n' >"$T/sp dir/x.sh"; chmod +x "$T/sp dir/x.sh"
new; mkdir -p "$H/bin"; printf '#!/bin/sh\n' >"$H/bin/ok.sh"; chmod +x "$H/bin/ok.sh"; printf '#!/bin/sh\n' >"$H/bin/noexec.sh"; printf 'x' >"$H/bin/s.py"
for c in '"$HOME/bin/ok.sh" a' "\"$T/sp dir/x.sh\" a" 'FOO=1 BAR=2 $HOME/bin/ok.sh' '${CLAUDE_PLUGIN_ROOT}/h.sh' '$CLAUDE_PROJECT_DIR/h.sh x' \
  '~/bin/ok.sh' '${HOME}/bin/ok.sh' 'bash -c "echo $X"' 'sh ~/bin/ok.sh' 'python3 $HOME/bin/s.py a' 'python3 -c pass' 'python3 relative/x.py' 'ls' ; do
  hk "$c"; out=$(run); [[ $out != *"hook not found"* ]] || { echo "FAIL: false alarm on: $c ($out)"; fail=1; }
done
python3 -c 'import json; print(json.dumps({"hooks":{"Stop":[{"hooks":[{"type":"command","command":5},{"type":"x"}]}]}}))' >"$CLAUDE_DIR/settings.json"
[[ $(run) != *"hook not found"* ]] || { echo "FAIL: non-string command flagged"; fail=1; }
hk 'python3 $HOME/bin/gone.py a'; has "$(run)" "hook not found: gone.py" "missing script behind python3"
hk '$HOME/bin/noexec.sh'; has "$(run)" "hook not found: noexec.sh" "non-executable hook flagged"
hk 'FOO=1 "$HOME/bin/gone.sh"'; has "$(run)" "hook not found: gone.sh" "quoted + env prefix, missing, flagged"
hk 'nonexistent-cmd-xyz'; has "$(run)" "hook not found: nonexistent-cmd-xyz" "bare missing command flagged"
out=$(run); has "$out" "fix the hook path in ~/.claude/settings.json (see: $R/install.sh settings diff)" "dangling hook fix text"
# two dangling hooks share one fix: printed once
python3 -c 'import json; print(json.dumps({"hooks":{"Stop":[{"hooks":[{"type":"command","command":"/nope/a.sh"},{"type":"command","command":"/nope/b.sh"}]}]}}))' >"$CLAUDE_DIR/settings.json"
out=$(run); has "$out" "hook not found: a.sh · hook not found: b.sh" "two hook problems"; chk "$(grep -o 'fix the hook path' <<<"$out" | wc -l)" 1 "shared fix printed once"

# a managed path that is a real file: named, fix says move aside
new; rm "$CLAUDE_DIR/agents"; mkdir "$CLAUDE_DIR/agents"; out=$(run)
has "$out" "1 managed paths are real files" "NOT LINK named"; has "$out" "move $CLAUDE_DIR/agents aside, then $R/install.sh" "NOT LINK fix"
has "$(PATH=$REAL_PATH "$R/install.sh" --check --quiet)" "notlink agents" "quiet notlink line"
new; echo '{"hooks":{}}' >"$R/claude/settings.json"; has "$(run)" "install.sh settings diff, then settings pull or push" "settings fix text"

# CLAUDE.md linked into a dir without install.sh: repo checks skipped, hooks still checked
new; mkdir -p "$B/bare/claude"; echo r >"$B/bare/claude/CLAUDE.md"; rm "$CLAUDE_DIR/CLAUDE.md"; ln -s "$B/bare/claude/CLAUDE.md" "$CLAUDE_DIR/CLAUDE.md"
chk "$(run)" "" "no install.sh next to CLAUDE.md: skipped"
hk '/nope/a.sh'; out=$(run); has "$out" "hook not found: a.sh" "no repo: hooks still checked"; has "$out" "(see: install.sh settings diff)" "no repo: bare command, no placeholder"; [[ $out != *"<repo>"* ]] || { echo "FAIL: placeholder"; fail=1; }

# context.sh start, clear with a handoff: health line sits right after the Telegram line
new; rm "$CLAUDE_DIR/skills/s"; in='{"session_id":"s1","source":"clear","cwd":"'$B'"}'
mkdir -p "$B/state"; hd=$(PILOT_DIR=$B/state bash -c '. "$0/lib.sh"; pilot_dir "$1"' "$R/claude/scripts" "$B")/handoff; mkdir -p "$hd"; echo "HANDOFF-BODY" >"$hd/old.md"
ctx=$(jq -r .hookSpecificOutput.additionalContext <<<"$(bash "$R/claude/scripts/context.sh" start <<<"$in")")
has "$ctx" "HANDOFF-BODY" "clear: handoff present"
chk "$(grep -n 'setup:' <<<"$ctx" | cut -d: -f1)" "$(( $(grep -n 'Telegram' <<<"$ctx" | head -1 | cut -d: -f1) + 1 ))" "health line right after Telegram line"
[ "$(grep -n 'setup:' <<<"$ctx" | cut -d: -f1)" -lt "$(grep -n 'HANDOFF-BODY' <<<"$ctx" | cut -d: -f1)" ] || { echo "FAIL: health after handoff"; fail=1; }

# stale markers (R-63): fake /proc, fresh dirs from new(), nothing real touched
new
fp() { # fp <pid> <comm> <start> [cmdline]
  mkdir -p "$PILOT_PROC/$1"; echo "$2" >"$PILOT_PROC/$1/comm"
  echo "$1 ($2) S 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 $3 19" >"$PILOT_PROC/$1/stat"
  printf '%s\0' ${4:-$2} >"$PILOT_PROC/$1/cmdline"
}
fp 4242 claude 777; fp 5555 bash 50000 "bash /x/watch.sh true"; fp 6666 bash 5 "sleep 9"; fp 7777 vim 777
echo "btime 99999999" >"$PILOT_PROC/stat" # wall clock stepped: must not matter
D=$DETECTIVE_MARK_DIR; Q=$XDG_RUNTIME_DIR/claude-heavy.queue; V=$XDG_RUNTIME_DIR/claude-devices
printf 'owner proc-9999-1\nt\n' >"$D/dead"; printf 'owner proc-4242-777\nt\n' >"$D/live"
printf 'owner proc-4242-778\nt\n' >"$D/reused"; printf 'old\n' >"$D/noowner"
printf 'owner proc-7777-777\nt\n' >"$D/notclaude"       # pid alive, start equal, comm not claude
printf 'owner proc-9999\nt\n' >"$D/m1"; printf 'owner proc-9999-1-2\nt\n' >"$D/m2"; printf 'owner proc-x-1\nt\n' >"$D/m3"; : >"$D/empty"
: >"$Q/1200000000000-9999"            # dead pid
: >"$Q/1200000000000-6666"            # live pid, not watch.sh (reused)
: >"$Q/1200000000000-5555"            # live watch.sh, btime shifted: kept
echo "9999 sess" >"$V/dead1.holder"; echo "4242 sess" >"$V/live1.holder"
out=$(run)
chk "$(ls "$D" | tr '\n' ' ')" "empty live m1 m2 m3 noowner " "markers: dead, reused, not-claude removed; malformed kept"
chk "$(ls "$V" | tr '\n' ' ')" "dead1.holder live1.holder " "phone locks untouched"
chk "$out" "⚠ setup: phone dead1 locked by a dead session → ~/.claude/scripts/device.sh restore dead1 ; ~/.claude/scripts/device.sh release dead1" "one line for the dead phone lock only"
chk "$(ls "$Q" | wc -l)" 3 "tickets untouched (watch.sh judges them)"
rm "$PILOT_PROC/stat" "$PILOT_PROC/4242/stat"; printf 'owner proc-4242-777\n' >"$D/nostart"; run >/dev/null # missing btime / stat: no crash
chk "$(ls "$D" | grep -c nostart)" 0 "missing start field: dead, removed"
# evals units on disk newer than systemd's copy: only when the timer is enabled, one systemctl call
new; rm "$SYSTEMD_USER_DIR/timers.target.wants/claude-evals.timer"
FAKE_RELOAD=yes; chk "$(run)" "" "units: timer not enabled, silent"; [ ! -e "$B/calls" ] || { echo "FAIL: systemctl called without timer link"; fail=1; }
: >"$SYSTEMD_USER_DIR/timers.target.wants/claude-evals.timer"
out=$(run); has "$out" "evals unit changed on disk" "units: NeedDaemonReload yes named"; has "$out" "systemctl --user daemon-reload" "units fix command"
has "$(cat "$B/calls")" "show claude-evals.service claude-evals.timer -p NeedDaemonReload --value" "units: one show call"
FAKE_RELOAD=no; chk "$(run)" "" "units: NeedDaemonReload no, silent"; FAKE_RELOAD="no  yes"; has "$(run)" "evals unit changed on disk" "units: yes on the second unit"
FAKE_RELOAD=yes FAKE_SLEEP=30; SECONDS=0; run >/dev/null; [ $SECONDS -lt 5 ] || { echo "FAIL: hung systemctl not cut by timeout ($SECONDS s)"; fail=1; }
unset SYSTEMCTL FAKE_RELOAD FAKE_SLEEP
# rule ledger: a due row is counted, a fresh one is not
new; mkdir -p "$R/bin" "$R/docs"; cp "$d/../../bin/remeasure.py" "$R/bin/"
printf '| Rule | M | C | B | T | I |\n|---|---|---|---|---|---|\n| D-1 | m | `true` | 1 | 0 | 14 |\n| D-2 | m | `true` | 1 | 0 | 14 |\n' >"$R/docs/rule-metrics.md"
mkdir -p "$CLAUDE_DIR/state"; printf '{"D-2":{"last_run":"%s","last_value":"1"}}' "$(date -u +%F)" >"$CLAUDE_DIR/state/rule-metrics.json"
out=$(run); has "$out" "1 rule measures due" "due ledger row named"; has "$out" "bin/remeasure.py" "rules fix command"
printf '{"D-1":{"last_run":"2999-01-01"},"D-2":{"last_run":"2999-01-01"}}' >"$CLAUDE_DIR/state/rule-metrics.json"; chk "$(run)" "" "no row due: silent"
echo '| D-3 | broken |' >>"$R/docs/rule-metrics.md"; has "$(run)" "health check rules failed" "malformed ledger row reported"

# a check that crashes is reported, not hidden (copy of health.sh with a failing check injected)
new; cp "$R/claude/scripts/health.sh" "$R/claude/scripts/lib.sh" "$T/"; sed -i 's/^CHECKS=(/chk_boom() { return 1; }\nCHECKS=(chk_boom /' "$T/health.sh"
has "$(bash "$T/health.sh")" "health check boom failed" "crashing check is reported"

# HOME unset: a missing hook target is still reported
new; rm "$R/claude/hooks/h.sh" "$CLAUDE_DIR/hooks/h.sh"; hk '/nope/gone.sh'; has "$(env -u HOME bash "$R/claude/scripts/health.sh")" "hook not found: gone.sh" "no HOME: hooks still checked"

[ $fail = 0 ] && echo "health-test: ok"
exit $fail
