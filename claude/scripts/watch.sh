#!/usr/bin/env bash
# Runs a long command with an ESTIMATE written beforehand: at 2x the estimate writes a diagnosis ("DEADLINE" line),
# at 3x stops the command with all its children ("STOPPED" line, exit 124). So a stuck command never becomes an endless wait.
#
# Usage: watch.sh [--heavy] <estimate with unit: 90s | 10m | 1h> <log file> -- <command> [args...]
# Ex.:   watch.sh --heavy 12m <scratchpad>/check.log -- npm test
#
# --heavy (builds, tests, anything using a lot of CPU or RAM): one heavy command at a time on the whole PC (two if MemAvailable >= 8 GiB, see below), even across
# subagents and chats; a SECOND concurrent slot is taken only if MemAvailable >= 8 GiB at that moment (WATCH_MEMINFO=<file> overrides /proc/meminfo, for tests).
# If no slot is free it waits, printing project/command/elapsed/estimate of each holder (the wait does not count toward the estimate).
# Nested call (WATCH_HEAVY already set by a parent heavy watch): no second lock, so no deadlock.
# Before starting, if MemAvailable < 2 GB it prints "WAITING for memory: <top 3 processes by RSS>" and waits (up to 3x the estimate).
# ANDROID_HOME defaults to ~/Android/Sdk when that folder exists.
#
# The command's output goes to the log; on stdout (and in the log, prefixed "## ") only status lines:
#   START, WAITING, DEADLINE, STOPPED, END   (old Italian names: INIZIO, ATTESA, SCADENZA, FERMATO, FINE)
# For Claude Code: run it with run_in_background (the notification arrives at the end). To be woken already at 2x, a 2nd background Bash
#   that exits by itself (never tail -F: it stays open for nothing):  timeout 20m bash -c 'until grep -qE "^## .* (DEADLINE|STOPPED|END)" <log>; do sleep 5; done'  (bounded: guard-processes.sh denies an unbounded loop)
set -uo pipefail

usage() {
  sed -n '2,20p' "$0" >&2
  exit 2
}

secs() { # 90s | 10m | 1h -> seconds; a bare number is rejected ("2" meant 2m and stopped the command after 6 s)
  local v=$1
  case $v in
  *h) v=${v%h} m=3600 ;;
  *m) v=${v%m} m=60 ;;
  *s) v=${v%s} m=1 ;;
  *) return 1 ;;
  esac
  [[ $v =~ ^[0-9]+$ ]] && [ "$v" -gt 0 ] || return 1
  echo $((v * m))
}

heavy=0
[ "${1:-}" = "--heavy" ] && heavy=1 && shift
[ $# -ge 3 ] || usage
est=$(secs "$1") || {
  echo "invalid estimate: $1 (the unit is required: 90s, 10m, 1h)" >&2
  exit 2
}
log=$2
shift 2
[ "${1:-}" = "--" ] && shift
[ $# -gt 0 ] || usage
[ -n "${WATCH_HEAVY:-}" ] && heavy=0 # already inside a heavy command: no second lock

mkdir -p "$(dirname "$log")" && exec 8>>"$log" || exit 2
# One log per command: two watches on the same file would mix their outputs.
flock -n 8 || {
  echo "log busy, held by another live watch: $log (use one name per task)" >&2
  exit 2
}
[ -s "$log" ] && cp -f "$log" "$log.1" # keep the previous run (one generation), under the flock
: >"$log"
say() {
  local m
  m="## $(date +%T) $*"
  echo "$m"
  echo "$m" >>"$log"
}
human() { printf '%dm%02ds' $(($1 / 60)) $(($1 % 60)); }

memfile=${WATCH_MEMINFO:-/proc/meminfo} # override for tests
memkb() { awk '/^MemAvailable:/ {print $2}' "$memfile" 2>/dev/null; }
if [ "$heavy" -eq 1 ]; then
  base="${XDG_RUNTIME_DIR:-/tmp}/claude-heavy"
  slots=("$base.lock" "$base.2.lock") # slot 2 only when MemAvailable >= 8 GiB at acquire time
  proj=$(basename "$(git rev-parse --show-toplevel 2>/dev/null || pwd)")
  try_slots() { # sets lock and fd 9 on success
    local i m
    for i in 0 1; do
      if [ "$i" -eq 1 ]; then m=$(memkb); [[ ${m:-} =~ ^[0-9]+$ ]] && [ "$m" -ge 8388608 ] || continue; fi
      exec 9>"${slots[$i]}"
      flock -n 9 && { lock=${slots[$i]}; return 0; }
    done
    return 1
  }
  show_holders() { # .who: "<start epoch> <estimate s> [project] <command>", written by whoever holds the slot
    local l t0 st cmd
    for l in "${slots[@]}"; do
      read -r t0 st cmd <"$l.who" 2>/dev/null && [[ $t0 =~ ^[0-9]+$ && $st =~ ^[0-9]+$ ]] || continue
      flock -n 7 7>"$l" 2>/dev/null && continue # slot not held: stale .who
      say "WAITING behind: $cmd (started at $(date -d "@$t0" +%T), elapsed $(human $(($(date +%s) - t0))), estimate $(human "$st"), ~$(human $((t0 + st > $(date +%s) ? t0 + st - $(date +%s) : 0))) left); I start as soon as a slot is free"
    done
  }
  # FIFO: waiters take a ticket and only the oldest live one may grab a slot, so a session that keeps
  # queueing heavy jobs cannot starve the others (flock alone hands the slot to whoever polls first)
  qdir=$base.queue; mkdir -p "$qdir"
  ticket=$qdir/$(date +%s%N)-$$; : >"$ticket"
  trap 'rm -f "$ticket"' EXIT
  first_in_queue() {
    local t p
    [ -e "$ticket" ] || { mkdir -p "$qdir"; : >"$ticket"; } # ticket removed by someone else (observed): recreate it, same name keeps its place
    for t in "$qdir"/*; do # the one judge of tickets «<epoch-ns>-<pid>»: kept only while that pid runs watch.sh (dead or reused pid: dropped)
      [ -e "$t" ] && [ "$t" != "$ticket" ] || continue # own ticket is live by definition
      p=${t##*-}
      [[ $p =~ ^[0-9]+$ ]] && { tr '\0' ' ' <"${PILOT_PROC:-/proc}/$p/cmdline"; } 2>/dev/null | grep -q 'watch\.sh' || rm -f "$t"
    done
    [ "$(ls "$qdir" | sort | head -1)" = "${ticket##*/}" ]
  }
  if ! { first_in_queue && try_slots; }; then
    show_holders
    long=0
    for l in "${slots[@]}"; do
      read -r t0 st _ <"$l.who" 2>/dev/null && [[ $t0 =~ ^[0-9]+$ && $st =~ ^[0-9]+$ ]] && [ $(($(date +%s) - t0)) -gt $((3 * st)) ] && long=1
    done
    [ "$long" -eq 1 ] && say "LONG WAIT: a holder is past 3x its estimate (likely hung): do not stop it; hand back saying \"queued behind <holder>, log: $log\". Otherwise keep waiting"
    until first_in_queue && try_slots; do sleep 2; done
  fi
  rm -f "$ticket"
  echo "$(date +%s) $est [$proj] $*" >"$lock.who"
fi

# memory gate: MemAvailable < 2 GB -> wait (up to 3x the estimate) instead of starting
mem=$(memkb)
if [[ ${mem:-} =~ ^[0-9]+$ ]] && [ "$mem" -lt 2097152 ]; then
  say "WAITING for memory: $(ps -eo rss=,comm= --sort=-rss | head -3 | awk '{printf "%s(%d MB) ", $2, $1/1024}')"
  w0=$(date +%s)
  while mem=$(memkb) && [[ ${mem:-} =~ ^[0-9]+$ ]] && [ "$mem" -lt 2097152 ] && [ $(($(date +%s) - w0)) -lt $((3 * est)) ]; do sleep 5; done
  say "memory wait over after $(human $(($(date +%s) - w0))): MemAvailable $((${mem:-0} / 1024)) MB; starting"
fi
[ "$heavy" -eq 1 ] && export WATCH_HEAVY=1 # before setsid: nested watch calls skip the heavy lock
[ -d "$HOME/Android/Sdk" ] && export ANDROID_HOME=${ANDROID_HOME:-$HOME/Android/Sdk}

say "START estimate $(human "$est"), diagnosis at $(human $((2 * est))), stop at $(human $((3 * est))): $*"
start=$(date +%s)
# setsid: the command leads its own process group, so at 3x it stops with all its children (cargo, rustc, cmake, gradle...)
setsid "$@" 8>&- 9>&- >>"$log" 2>&1 & # 9>&-: the lock stays with this script, not with child daemons (gradle...) that survive
pid=$!

warned=0
step=$((est >= 50 ? 5 : 1)) # polling step: fine for short estimates
while kill -0 "$pid" 2>/dev/null; do
  sleep "$step"
  kill -0 "$pid" 2>/dev/null || break
  el=$(($(date +%s) - start))
  if [ "$warned" -eq 0 ] && [ "$el" -ge $((2 * est)) ]; then
    warned=1
    say "DEADLINE 2x passed ($(human "$el"), estimate $(human "$est")): diagnosis below; the command goes on until 3x"
    {
      echo "## command processes (time, CPU %, memory KB):"
      ps --sid "$pid" -o etime=,pcpu=,rss=,args= 2>/dev/null | cut -c1-160 | head -8 | sed 's/^/##   /'
      echo "## log size: $(stat -c %s "$log") bytes; last lines of the command:"
      grep -v '^## ' "$log" | tail -n 8 | cut -c1-200 | sed 's/^/##   /'
    } | tee -a "$log"
  fi
  if [ "$el" -ge $((3 * est)) ]; then
    say "STOPPED at 3x ($(human "$el")): the command did not finish in time; last lines:"
    grep -v '^## ' "$log" | tail -n 15 | cut -c1-200 | sed 's/^/##   /' | tee -a "$log"
    kill -TERM -- -"$pid" 2>/dev/null
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      kill -0 "$pid" 2>/dev/null || break
      sleep 1
    done
    kill -KILL -- -"$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    exit 124
  fi
done
wait "$pid"
rc=$?
el=$(($(date +%s) - start))
say "END exit $rc in $(human "$el") (estimate $(human "$est")); last lines:"
grep -v '^## ' "$log" | tail -n 15 | cut -c1-200 | sed 's/^/##   /'
exit "$rc"
