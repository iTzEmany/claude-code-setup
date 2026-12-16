#!/usr/bin/env bash
# Self-test for context.sh precompact / end (fake HOME, fake repo, fake transcript, fake /proc; no clock asserts).
set -u
d=$(dirname "$(readlink -f "$0")"); fail=0
chk() { [ "$1" = "$2" ] || { echo "FAIL: $3 (got '$1', want '$2')"; fail=1; }; }
has() { grep -qF -- "$2" <<<"$1" || { echo "FAIL: $3 (got '$1', want '$2')"; fail=1; }; }
T=$(mktemp -d) && trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
C=$d/context.sh
export HOME=$T/h PILOT_DIR=$T/state PILOT_PROC=$T/proc DETECTIVE_MARK_DIR=$T/det XDG_RUNTIME_DIR=$T/run
mkdir -p "$HOME" "$PILOT_DIR/handoff" "$PILOT_PROC" "$DETECTIVE_MARK_DIR" "$XDG_RUNTIME_DIR/claude-heavy.queue" "$XDG_RUNTIME_DIR/claude-devices"
R=$T/repo; git init -q -b feat/x "$R"; echo a >"$R/a.txt"
TP=$T/t.jsonl
{
  echo '{"type":"user","message":{"content":"first request"}}'
  echo '{"type":"assistant","message":{"content":[{"type":"text","text":"ok"}]}}'
  echo '{"type":"user","message":{"content":"the LAST typed message"}}'
  echo '{"type":"user","isMeta":true,"message":{"content":"meta noise"}}'
  echo '{"type":"user","message":{"content":[{"type":"tool_result","content":"x"}]}}'
  echo '{"type":"user","message":{"content":"<task-notification>done</task-notification>"}}'
} >"$TP"
in=$(jq -nc --arg t "$TP" --arg c "$R" '{session_id:"s1",transcript_path:$t,cwd:$c,trigger:"auto"}')
H=$PILOT_DIR/handoff/s1.mechanical.md

out=$(bash "$C" precompact <<<"$in"); chk $? 0 "precompact exit"
[ "${#out}" -lt 10000 ] && [ -n "$out" ] || { echo "FAIL: instructions size"; fail=1; }
has "$out" "next concrete action" "instructions"
case $out in *'"decision"'*) echo "FAIL: block decision"; fail=1 ;; esac
f=$(cat "$H"); has "$f" "Mechanical handoff (PreCompact auto," "header"; has "$f" "No open goal" "goal line"
has "$f" "Branch: feat/x" "branch"; has "$f" "?? a.txt" "status"; has "$f" "the LAST typed message" "last user msg"
case $f in *"meta noise"*) echo "FAIL: meta read"; fail=1 ;; esac
[ "$(wc -c <"$H")" -le 4000 ] || { echo "FAIL: size"; fail=1; }
# open goal file
echo "status: IN_PROGRESS" >"$T/goal.md"; mkdir -p "$PILOT_DIR/.sessions"; echo "$T/goal.md" >"$PILOT_DIR/.sessions/s1"
bash "$C" precompact <<<"$in" >/dev/null; has "$(cat "$H")" "$T/goal.md" "goal path"
# start/compact re-injects it
ctx=$(bash "$C" start <<<"$(jq -nc --arg t "$TP" --arg c "$R" '{session_id:"s1",transcript_path:$t,cwd:$c,source:"compact"}')" | jq -r .hookSpecificOutput.additionalContext)
has "$ctx" "Mechanical handoff" "start re-injects"
chkbad() { case $1 in *"next concrete action"*) ;; *) echo "FAIL: $2 no instructions"; fail=1 ;; esac; case $1 in *'"decision"'*) echo "FAIL: $2 decision"; fail=1 ;; esac; }
# a model-written handoff is never touched, whatever its age; start puts back both
M=$PILOT_DIR/handoff/s1.md; echo "model handoff" >"$M"; touch -d '1 hour ago' "$M"
bash "$C" precompact <<<"$in" >/dev/null; chk "$(cat "$M")" "model handoff" "old model handoff kept"
ctx=$(bash "$C" start <<<"$(jq -nc --arg t "$TP" --arg c "$R" '{session_id:"s1",transcript_path:$t,cwd:$c,source:"compact"}')" | jq -r .hookSpecificOutput.additionalContext)
has "$ctx" "model handoff" "start: model file"; has "$ctx" "Mechanical handoff written" "start: both"
# array content, text items only
printf '%s\n' '{"type":"user","message":{"content":[{"type":"text","text":"array typed"}]}}' >>"$TP"
bash "$C" precompact <<<"$in" >/dev/null; has "$(cat "$H")" "array typed" "array content"
# size caps (input far above 1500 / 4000), stale tmp removed
printf '%s\n' "$(jq -nc --arg x "$(head -c 9000 /dev/zero | tr '\0' q)" '{type:"user",message:{content:$x}}')" >>"$TP"
for i in $(seq 30); do echo "?? f$i" ; done >/dev/null; for i in $(seq 30); do : >"$R/file$i"; done
: >"$H.tmp"; bash "$C" precompact <<<"$in" >/dev/null
[ "$(wc -c <"$H")" -le 4001 ] || { echo "FAIL: 4000 cap"; fail=1; }
[ "$(grep -c '^?? ' "$H")" -le 20 ] || { echo "FAIL: 20 lines"; fail=1; }
[ "$(tail -1 "$H" | wc -c)" -le 1501 ] || { echo "FAIL: 1500 cap"; fail=1; }
[ ! -e "$H.tmp" ] || { echo "FAIL: tmp left"; fail=1; }
# sid traversal / newline: nothing created or removed outside
mkdir -p "$T/outside"; : >"$T/det/../victim"
for bad in '../victim' 'a/b' $'a\nb' '../../esc'; do
  out=$(bash "$C" precompact <<<"$(jq -nc --arg s "$bad" --arg c "$R" '{session_id:$s,cwd:$c,reason:"logout"}')"); chk $? 0 "bad sid exit"; chkbad "$out" badsid
  bash "$C" end <<<"$(jq -nc --arg s "$bad" '{session_id:$s,reason:"logout"}')"
done
[ -e "$T/victim" ] || { echo "FAIL: victim removed"; fail=1; }
[ -z "$(find "$T" -name 'esc*' -o -name '*mechanical.md' -newer "$H" | head -1)" ] || { echo "FAIL: file escaped"; fail=1; }
# prune: mechanical handoffs older than 7 days go, fresh ones and model handoffs stay
HD=$PILOT_DIR/handoff; : >"$HD/oldm.mechanical.md"; : >"$HD/oldx.md"; : >"$HD/oldx.used.md"; : >"$HD/freshm.mechanical.md"
: >"$HD/recentm.mechanical.md"; touch -d "3 days ago" "$HD/recentm.mechanical.md"
touch -d 2020-01-01 "$HD/oldm.mechanical.md" "$HD/oldx.md" "$HD/oldx.used.md"
bash "$C" precompact <<<"$in" >/dev/null
[ ! -e "$HD/oldm.mechanical.md" ] && [ -e "$HD/freshm.mechanical.md" ] && [ -e "$HD/recentm.mechanical.md" ] && [ -e "$HD/oldx.md" ] && [ -e "$HD/oldx.used.md" ] && [ -e "$HD/s1.mechanical.md" ] || { echo "FAIL: mechanical prune"; fail=1; }
# broken inputs: exit 0, no decision, instructions still printed
out=$(bash "$C" precompact <<<"garbage {"); chk $? 0 "garbage exit"; chkbad "$out" garbage
out=$(bash "$C" precompact </dev/null); chk $? 0 "empty exit"; chkbad "$out" empty
out=$(bash "$C" precompact <<<"$(jq -nc --arg c "$R" '{session_id:"s2",transcript_path:"/nonexistent",cwd:$c}')"); chk $? 0 "no transcript exit"; chkbad "$out" notranscript
has "$(cat "$PILOT_DIR/handoff/s2.mechanical.md")" "Branch: feat/x" "handoff without transcript"
mkdir "$T/nojq"; for x in bash env dirname readlink cat; do ln -s "$(command -v $x)" "$T/nojq/$x"; done
out=$(PATH=$T/nojq bash "$C" precompact <<<"$in"); chk $? 0 "nojq exit"; chkbad "$out" nojq
chmod 500 "$PILOT_DIR/handoff"
out=$(bash "$C" precompact <<<"$(jq -nc --arg c "$R" '{session_id:"s3",cwd:$c}')"); chk $? 0 "unwritable exit"; chkbad "$out" unwritable
chmod 700 "$PILOT_DIR/handoff"

# end: only this session's marker, tickets untouched; device locks untouched
# fake process tree: claude 100 -> bash 200 -> watch.sh 300 ; foreign claude 101 -> watch.sh 301
mkp() { mkdir -p "$PILOT_PROC/$1"; echo "$2" >"$PILOT_PROC/$1/comm"; echo "$1 ($2) S $3 1 1 0 0 0 0 0 0 0 0 0 0 0 0 0 1234 0" >"$PILOT_PROC/$1/stat"; }
mkp 100 claude 1; mkp 200 bash 100; mkp 300 bash 200; mkp 101 claude 1; mkp 301 bash 101; mkp 400 bash 300
: >"$DETECTIVE_MARK_DIR/A"; : >"$DETECTIVE_MARK_DIR/B"
Q=$XDG_RUNTIME_DIR/claude-heavy.queue; : >"$Q/1-300"; : >"$Q/2-301"; : >"$XDG_RUNTIME_DIR/claude-devices/<PHONE_SERIAL>.lock"
# the hook's parent (this wrapper bash) is registered in the fake proc tree as a child of claude 100
out=$(bash -c 'mkdir -p "$PILOT_PROC/$$"; echo bash >"$PILOT_PROC/$$/comm"; echo "$$ (bash) S 100 1 1 0 0 0 0 0 0 0 0 0 0 0 0 0 1234 0" >"$PILOT_PROC/$$/stat"; bash "$0" end <<<"{\"session_id\":\"A\",\"reason\":\"logout\"}"' "$C"); chk $? 0 "end exit"
[ ! -e "$DETECTIVE_MARK_DIR/A" ] && [ -e "$DETECTIVE_MARK_DIR/B" ] || { echo "FAIL: markers"; fail=1; }
[ -e "$XDG_RUNTIME_DIR/claude-devices/<PHONE_SERIAL>.lock" ] || { echo "FAIL: device lock touched"; fail=1; }
[ -e "$Q/1-300" ] && [ -e "$Q/2-301" ] || { echo "FAIL: end touched queue tickets (watch.sh judges them)"; fail=1; }
[ -n "$out" ] && { echo "FAIL: end printed"; fail=1; }
# reasons clear/resume: nothing removed
for r in clear resume; do
  : >"$Q/3-300"; : >"$DETECTIVE_MARK_DIR/C"
  bash -c 'mkdir -p "$PILOT_PROC/$$"; echo bash >"$PILOT_PROC/$$/comm"; echo "$$ (bash) S 100 1 1 0 0 0 0 0 0 0 0 0 0 0 0 0 1234 0" >"$PILOT_PROC/$$/stat"; bash "$0" end <<<"{\"session_id\":\"C\",\"reason\":\"$1\"}"' "$C" "$r"
  [ -e "$Q/3-300" ] && [ -e "$DETECTIVE_MARK_DIR/C" ] || { echo "FAIL: $r removed things"; fail=1; }
done
# clear ignores another session's mechanical handoff: not injected, not renamed
M=$PILOT_DIR/handoff/other.mechanical.md; echo "MECH-OTHER" >"$M"
out=$(bash "$C" start <<<"$(jq -nc --arg c "$R" '{session_id:"new1",source:"clear",cwd:$c}')")
[[ $out != *MECH-OTHER* ]] || { echo "FAIL: clear injected a mechanical handoff"; fail=1; }
[ -f "$M" ] || { echo "FAIL: clear renamed a mechanical handoff"; fail=1; }
exit $fail
