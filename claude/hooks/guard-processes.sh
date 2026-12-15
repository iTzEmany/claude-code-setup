#!/usr/bin/env bash
# PreToolUse hook (matcher Bash): deny pkill, killall, sleep N with N >= 300, tail -f /dev/null and timeout N>=300 around sleep/tail -f/cat/read (in any segment of a compound command),
# and kill of any pid that is not a descendant of this Claude session (GUARD_SESSION_PID overrides the session root, for tests).
# Also: a polling loop (until/while keyword plus a sleep word) must run under `timeout <duration> bash -c '...'` (an unbounded one keeps its agent listed for hours),
# and a subagent (agent_id set) may not run one with run_in_background (it outlives the report).
# Any error or non-match: exit 0 silently.
set -uo pipefail
. "$(dirname "$(readlink -f "$0")")/../scripts/deny-count.sh" 2>/dev/null || deny_count() { :; }
in=$(cat)
cmd=$(jq -r '.tool_input.command // empty' <<<"$in" 2>/dev/null) || exit 0
[ -n "$cmd" ] || exit 0
agent=$(jq -r '.agent_id // empty' <<<"$in" 2>/dev/null); bg=$(jq -r '.tool_input.run_in_background // false' <<<"$in" 2>/dev/null)
body=$(awk -f "$(dirname "$(readlink -f "$0")")/lib/strip-heredoc.awk" <<<"$cmd")
# shortcut: textual check; any `timeout DUR bash -c` anywhere bounds every loop in the command, and option arguments are matched loosely. Upgrade if it bites.
if tr ';&|(' '\n\n\n\n' <<<"$body" | grep -qE "(^|[\"'{]|\\$)[[:space:]]*(until|while)[[:space:]]" && grep -qE '(^|[^[:alnum:]_./-])sleep([[:space:]]|$)' <<<"$body"; then
  if [ -n "$agent" ] && [ "$bg" = true ]; then
    deny_count guard-processes bg-wait-loop
    jq -n '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:"Subagents wait in the foreground (Bash timeout up to 600000 ms) with a bounded loop; a background wait loop outlives your report. TaskStop your own jobs before reporting."}}'; exit 0
  fi
  if ! grep -qE '(^|[;&|(]|[[:space:]])timeout +(-[^ ]+ +([A-Z0-9]+[smhd]? +)?)*([0-9]+(\.[0-9]+)?[smhd]?) +(ba)?sh +-[a-z]*c( |$)' <<<"$body"; then
    deny_count guard-processes unbounded-loop
    jq -n '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:"Bound every wait loop: timeout <about 2x the estimate> bash -c '"'"'<loop>'"'"' (e.g. timeout 20m bash -c '"'"'until grep -qE \"^## .* (DEADLINE|STOPPED|END)\" <log>; do sleep 5; done'"'"'). An unbounded loop with a condition that never comes true keeps the agent listed for hours."}}'; exit 0
  fi
fi
# drop heredoc bodies (they are data), split on ; & | newline, then look at the first word of each segment
# (after env assignments / sudo [-u x] / env / nohup / shell keywords etc.)
# shortcut: ; & | inside quotes still split the command (a quoted "a; sleep 999" is denied), upgrade if it bites.
hit=$(printf '%s\n' "$body" | tr ';&|' '\n\n\n' | awk '
  function secs(n,   v, u) {
    if (n ~ /^(inf|infinity)$/) return 1e9
    if (n !~ /^[0-9]+(\.[0-9]+)?[smhd]?$/) return -1
    v = n + 0; u = substr(n, length(n))
    if (u == "m") v *= 60; else if (u == "h") v *= 3600; else if (u == "d") v *= 86400
    return v
  }
  { skipn = 0; tmo = 0
    for (i = 1; i <= NF; i++) {
      if (skipn > 0) { skipn--; continue }
      w = $i; sub(/^[({]+/, "", w)
      if (w == "") continue
      if (w ~ /^[A-Za-z_][A-Za-z0-9_]*=/ || w ~ /^(sudo|env|nohup|time|nice|exec|command|xargs|do|then|else|elif|!)$/) {
        if (w == "sudo" || w == "env") while (i < NF && $(i+1) ~ /^-/) { i++; if ($i ~ /^-[ugCghpRrTUt]$/) i++ }
        continue
      }
      sub(/.*\//, "", w)
      if (w == "timeout") { # timeout [opts] DURATION cmd: remember DURATION, keep looking at cmd
        while (i < NF && $(i+1) ~ /^-/) { i++; if ($i ~ /^-[sk]$/) i++ }
        if (i < NF) { i++; tmo = secs($i); if (tmo < 0) tmo = 0 }
        continue
      }
      if (w == "tail") { # tail -f /dev/null is a pure wait in any form; timeout >= 300 around tail -f too
        f = 0; nul = 0
        for (j = i + 1; j <= NF; j++) { if ($j ~ /^-[A-Za-z]*[fF]|^--follow/) f = 1; if ($j ~ /^\/dev\/null/ && $(j-1) !~ /^[0-9&]?>>?$/ && $j !~ /^[0-9&]?>/) nul = 1 }
        if (f && (nul || tmo >= 300)) { print "sleep"; exit }
      }
      if (tmo >= 300 && (w == "cat" || w == "read")) { # pure stdin wait only: no file argument
        fa = 0; for (j = i + 1; j <= NF; j++) if ($j !~ /^-/ && $j !~ /^[0-9&]?[<>]/ && $(j-1) !~ /^[0-9&]?[<>]+$/) fa = 1
        if (!fa) { print "sleep"; exit } }
      if (w == "kill") { l = "kill"; for (j = i + 1; j <= NF; j++) l = l " " $j; print l; next }
      if (w == "pkill" || w == "killall") { print w; exit }
      if (w == "sleep") {
        t = 0
        for (j = i + 1; j <= NF; j++) { n = $j; sub(/[)};]+$/, "", n); v = secs(n); if (v < 0) break; t += v }
        if (t >= 300 || tmo >= 300) { print "sleep"; exit }
      }
      break } }')
[ -n "$hit" ] || exit 0
if grep -qvE '^kill( |$)' <<<"$hit"; then
if grep -qx sleep <<<"$hit"; then deny_count guard-processes long-sleep; else deny_count guard-processes kill-by-name; fi
jq -n '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:"For your own jobs use TaskStop; for a port use ~/.claude/scripts/free-port.sh <port>; notifications wake you up by themselves."}}'
exit 0
fi
# kill segments: every target pid must descend from the session's claude process (the nearest claude ancestor of this hook).
root=${GUARD_SESSION_PID:-}
if [ -z "$root" ]; then
  p=$PPID
  while [ "${p:-0}" -gt 1 ]; do
    [ "$(cat "/proc/$p/comm" 2>/dev/null)" = claude ] && { root=$p; break; }
    p=$(sed 's/.*) //' "/proc/$p/stat" 2>/dev/null | cut -d' ' -f2); [ -n "$p" ] || break
  done
fi
[ -n "$root" ] || exit 0 # no claude ancestor (hook run outside Claude): allow
foreign() { # foreign <pid>: true if the pid exists and does not descend from $root
  local p=$1
  [ -d "/proc/$p" ] || return 1 # nonexistent: kill will just fail
  while [ "${p:-0}" -gt 1 ]; do
    p=$(sed 's/.*) //' "/proc/$p/stat" 2>/dev/null | cut -d' ' -f2) || return 1
    [ "$p" = "$root" ] && return 1
  done
  return 0
}
while read -r -a a; do
  dopts=0; sigdone=0; skip=0
  for x in "${a[@]:1}"; do
    x=${x%%[\)\}\;]*}
    if [ $skip = 1 ]; then skip=0; continue; fi
    case $x in
      --) dopts=1; continue ;;
      %*|*'$'*|*'`'*) continue ;; # job specs are the shell's own; shortcut: $!/$VAR/$(...) cannot be resolved statically, allowed
    esac
    if [ $dopts = 0 ]; then
      case $x in
        -s|-n|-q) sigdone=1; skip=1; continue ;;
        -l|-L) continue 2 ;;
        -*) if [ $sigdone = 0 ]; then sigdone=1; continue; fi ;;
      esac
    fi
    [[ ${x#-} =~ ^[0-9]+$ ]] || continue # not a pid (name, empty): kill will just fail
    if foreign "${x#-}"; then
      deny_count guard-processes foreign-pid
      jq -n '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:"That process belongs to another chat or to the user, not to this session. Do not stop it: a busy heavy queue (watch.sh) is waited for; if the wait is long, hand the work back saying \"verification queued behind a long command, log: <log>\". Your own jobs: TaskStop."}}'
      exit 0
    fi
  done
done <<<"$hit"
