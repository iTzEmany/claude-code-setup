#!/usr/bin/env bash
# Shared Android devices: unlock without leaking the PIN, exclusive use, settings snapshot/restore.
# Usage:
#   device.sh approve-install <serial> [secs]  tap "Installa" on the MIUI adb-install dialog (run in background during an install)
#   device.sh unlock <serial>    PIN from ~/.config/pilot/pin/<serial> (mode 0600, else refused); never printed
#   device.sh take <serial> [pkg]  claim the device (fails if another live session holds it, or its lock is older than the TTL: reported as stale
#                                with its owner, never waited for); records owner pid, session and optional app package; a dead owner is reclaimed
#   device.sh preflight <serial> adb sees the device, PIN file exists with mode 0600 (never printed): prints OK or what is missing
#   device.sh foreground <serial> print the foreground app package
#   device.sh release <serial>   release it (only the holder)
#   device.sh free <serial>      exit 0 if free (or stale), else print the holder and exit 1
#   device.sh snapshot [--force] <serial>  save `settings list system|secure|global`; refused if a snapshot not yet restored exists (--force overwrites)
#   device.sh restore <serial>   rewrite only the values that changed (delete keys that did not exist); deletes the snapshot on success, keeps it and exits 1 if any adb call failed
# Env: PILOT_DEVICE_TTL (lock age in s before it is stale, default 7200), ADB (default adb), PILOT_DEVICE_STATE (snapshots), PILOT_PIN_DIR, CLAUDE_CODE_SESSION_ID (holder label).
set -uo pipefail
set +x 2>/dev/null # xtrace would show the PIN
ADB=${ADB:-adb}
lockdir=${XDG_RUNTIME_DIR:-/tmp}/claude-devices
statedir=${PILOT_DEVICE_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/pilot/device}
pindir=${PILOT_PIN_DIR:-$HOME/.config/pilot/pin}
die() { echo "device: $*" >&2; exit 1; }

holder_pid() { # the long-lived ancestor (claude) if any, else the parent shell
  local p=$PPID
  while [ "$p" -gt 1 ]; do
    [ "$(ps -o comm= -p "$p" 2>/dev/null)" = claude ] && { echo "$p"; return; }
    p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ') || break
    [ -n "$p" ] || break
  done
  echo "$PPID"
}

keyguard_showing() { # exit 0 only if the lock screen is up; unknown state counts as unlocked (never type blindly)
  "$ADB" -s "$1" shell dumpsys window policy 2>/dev/null | tr -d '\r' | grep -A3 KeyguardStateMonitor | grep 'mIsShowing=true' >/dev/null # no -q: SIGPIPE + pipefail made this flaky
}

unlock() {
  local f=$pindir/$1 mode pin
  [ -f "$f" ] || die "no PIN file $f"
  mode=$(stat -c %a "$f")
  [ "$mode" = 600 ] || die "$f has mode $mode, must be 600"
  pin=$(<"$f")
  "$ADB" -s "$1" shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1
  sleep 1 # the screen must be on before the swipe
  # Already unlocked: stop. Swiping and typing the PIN + ENTER on an open phone
  # lands in the app drawer search and launches random apps.
  if ! keyguard_showing "$1"; then echo "already unlocked: $1"; return 0; fi
  # Slow swipe (400 ms): MIUI ignores a fast swipe and never opens the PIN pad.
  "$ADB" -s "$1" shell input swipe 540 2000 540 700 400 >/dev/null 2>&1
  sleep 1
  "$ADB" -s "$1" shell input text "$pin" >/dev/null 2>&1
  "$ADB" -s "$1" shell input keyevent KEYCODE_ENTER >/dev/null 2>&1
  sleep 1
  if keyguard_showing "$1"; then echo "device: unlock failed on $1 (still locked)" >&2; return 1; fi
  echo "unlocked: $1"
}

# prints "<pid> <session>" of a live holder, nothing if free/stale
holder() {
  local f=$lockdir/$1.holder pid sess
  [ -f "$f" ] || return 0
  read -r pid sess <"$f"
  kill -0 "$pid" 2>/dev/null && echo "$pid $sess"
}

with_lock() { mkdir -p "$lockdir"; ( flock 9; "$2" "$1" "${3:-}" ) 9>"$lockdir/$1.lock"; }

foreground() { # package of the focused window, empty if unknown
  timeout 10 "$ADB" -s "$1" shell dumpsys window 2>/dev/null | tr -d '\r' | grep -E 'mCurrentFocus|mFocusedApp' |
    grep -oE '[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+/' | head -1 | tr -d /
}

preflight() {
  local f=$pindir/$1 miss=()
  [ "$("$ADB" -s "$1" get-state 2>/dev/null | tr -d '\r')" = device ] || miss+=("device $1 not connected via adb")
  if [ ! -f "$f" ]; then miss+=("PIN file $f missing")
  elif [ "$(stat -c %a "$f")" != 600 ]; then miss+=("PIN file $f must have mode 600"); fi
  [ ${#miss[@]} -eq 0 ] && { echo OK; return 0; }
  printf 'missing: %s\n' "${miss[@]}" >&2; return 1
}

take_() { # take_ <serial> [pkg]
  local h me f=$lockdir/$1.holder age fg; me=$(holder_pid)
  h=$(holder "$1")
  if [ -n "$h" ] && [ "${h%% *}" != "$me" ]; then
    fg=$(foreground "$1")
    echo "device $1 held by pid/session: $h${fg:+ (foreground app: $fg)}" >&2
    age=$(($(date +%s) - $(stat -c %Y "$f")))
    [ "$age" -gt "${PILOT_DEVICE_TTL:-7200}" ] && echo "device $1: that lock is STALE (${age}s old, TTL ${PILOT_DEVICE_TTL:-7200}s): ask owner ${h%% *} to release, do not tap in its app" >&2
    return 1
  fi
  echo "$me ${CLAUDE_CODE_SESSION_ID:-unknown} ${2:-}" >"$f"
}
release_() {
  local h; h=$(holder "$1")
  [ -z "$h" ] && { rm -f "$lockdir/$1.holder"; return 0; }
  [ "${h%% *}" = "$(holder_pid)" ] || { echo "device $1 held by $h, not you" >&2; return 1; }
  rm -f "$lockdir/$1.holder"
}
free_() { local h; h=$(holder "$1"); [ -z "$h" ] && return 0; echo "held by $h"; return 1; }

dump() { local ns; for ns in system secure global; do "$ADB" -s "$1" shell settings list "$ns" | tr -d '\r' | sed "s/^/$ns /" || return 1; done; } # pipefail: an adb failure fails the dump

snapshot() {
  [ "$2" = 1 ] || [ ! -f "$statedir/$1.settings" ] || die "snapshot for $1 exists and was not restored: run restore, or snapshot --force to overwrite"
  local tmp; mkdir -p "$statedir" && tmp=$(mktemp "$statedir/$1.XXXXXX") || die "cannot write $statedir"
  if ! dump "$1" >"$tmp" || [ ! -s "$tmp" ]; then rm -f "$tmp"; die "snapshot: adb failed or returned no settings, nothing saved"; fi
  mv "$tmp" "$statedir/$1.settings" && echo "snapshot: $(wc -l <"$statedir/$1.settings") settings saved"
}

restore() {
  local snap=$statedir/$1.settings cur ns kv key n=0 bad=0 badkeys=''
  [ -f "$snap" ] || die "no snapshot for $1"
  [ -s "$snap" ] || die "snapshot for $1 is empty: nothing restored (snapshot --force to replace it)"
  cur=$(mktemp); dump "$1" >"$cur" && [ -s "$cur" ] || { rm -f "$cur"; die "restore: cannot read the current settings, nothing changed"; }
  # changed or removed since the snapshot -> put back the old value
  while IFS= read -r line; do
    ns=${line%% *}; kv=${line#* }; key=${kv%%=*}
    grep -qxF -- "$line" "$cur" && continue
    # the device shell re-parses the string: quote the value (empty -> '')
    "$ADB" -s "$1" shell "settings put $ns $(printf %q "$key") $(printf %q "${kv#*=}")" && n=$((n + 1)) || { bad=$((bad + 1)); badkeys+=" $ns/$key"; }
  done <"$snap"
  # added since the snapshot -> delete
  while IFS= read -r line; do
    ns=${line%% *}; kv=${line#* }; key=${kv%%=*}
    awk -v k="$ns $key=" 'index($0,k)==1{f=1} END{exit !f}' "$snap" && continue
    "$ADB" -s "$1" shell settings delete "$ns" "$key" >/dev/null && n=$((n + 1)) || { bad=$((bad + 1)); badkeys+=" $ns/$key"; }
  done <"$cur"
  rm -f "$cur"; echo "restore: $n settings rewritten"
  [ "$bad" -eq 0 ] || die "restore: $bad adb calls failed (${badkeys:1:200}), snapshot kept; snapshot --force overwrites it"
  rm -f "$snap"
}

# MIUI asks "Vuoi installare quest'app?" (Nega / Installa) on every adb install.
# Run in background next to the install: waits up to $2 s (default 120) for that dialog
# and taps only the button whose text is exactly "Installa"; never taps anything else.
approve_install() {
  local end=$((SECONDS + ${2:-120})) xml b x1 y1 x2 y2
  while [ $SECONDS -lt $end ]; do
    xml=$("$ADB" -s "$1" exec-out uiautomator dump /dev/tty 2>/dev/null)
    b=$(printf '%s' "$xml" | grep -o '<node[^>]*text="Installa"[^>]*>' | grep -o 'bounds="[^"]*"' | head -1)
    if [ -n "$b" ]; then
      read -r x1 y1 x2 y2 < <(printf '%s' "$b" | grep -o '[0-9]\+' | tr '\n' ' ')
      "$ADB" -s "$1" shell input tap $(((x1 + x2) / 2)) $(((y1 + y2) / 2)) >/dev/null 2>&1
      echo "approve-install: tapped Installa on $1"; return 0
    fi
    sleep 2
  done
  echo "approve-install: no install dialog within ${2:-120}s" >&2; return 1
}

force=0; args=()
for a in "$@"; do if [ "$a" = --force ]; then force=1; else args+=("$a"); fi; done
set -- "${args[@]+"${args[@]}"}"
cmd=${1:-}; ser=${2:-}
[ -n "$ser" ] || { sed -n '2,14p' "$0" >&2; exit 2; }
case $cmd in
unlock) unlock "$ser" ;;
approve-install) approve_install "$ser" "${3:-120}" ;;
take) with_lock "$ser" take_ "${3:-}" ;;
preflight) preflight "$ser" ;;
foreground) foreground "$ser" ;;
release) with_lock "$ser" release_ ;;
free) free_ "$ser" ;;
snapshot) snapshot "$ser" "$force" ;;
restore) restore "$ser" ;;
*) sed -n '2,14p' "$0" >&2; exit 2 ;;
esac
