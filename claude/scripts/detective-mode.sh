#!/usr/bin/env bash
# detective-mode.sh on|off|status: per-session marker that arms hooks/detective-guard.sh (read-only investigation).
# Content: `owner proc-<pid>-<start>` (lib.sh process_key; first line, omitted when no claude ancestor) then the ISO time; health.sh removes a marker whose owner is dead. The guard only reads the mtime.
# Marker: ${DETECTIVE_MARK_DIR:-/tmp/claude-<uid>/detective}/<CLAUDE_CODE_SESSION_ID>; the guard refreshes it on every judged call (idle timeout) and ignores one idle longer than DETECTIVE_MAX_AGE_MIN (default 120) min or dated in the future.
set -uo pipefail
. "$(dirname "$(readlink -f "$0")")/lib.sh" || exit 2
id=${CLAUDE_CODE_SESSION_ID:-}
[ -n "$id" ] || { echo "detective-mode: CLAUDE_CODE_SESSION_ID is not set" >&2; exit 2; }
dir=${DETECTIVE_MARK_DIR:-/tmp/claude-$(id -u)/detective}
m=$dir/$id
case ${1:-} in
  on) mkdir -p "$dir" && { k=$(process_key) && echo "owner $k"; date -Iseconds; } >"$m" && echo "detective guard: on ($id)" ;;
  off) rm -f "$m" 2>/dev/null; [ ! -e "$m" ] || { echo "detective guard: could not remove $m" >&2; exit 1; }; echo "detective guard: off" ;;
  status)
    [ -f "$m" ] || { echo "detective guard: off"; exit 0; }
    age=$(( ($(date +%s) - $(stat -c %Y "$m")) / 60 ))
    if [ "$age" -lt 0 ] || [ "$age" -gt "${DETECTIVE_MAX_AGE_MIN:-120}" ]; then echo "detective guard: off (idle >2h)"; else echo "detective guard: on (${age} min)"; fi ;;
  *) echo "usage: detective-mode.sh on|off|status" >&2; exit 2 ;;
esac
