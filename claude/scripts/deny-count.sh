# shellcheck shell=bash
# Deny counter for the guard hooks (R-59, D-92). Source it; no side effects on load.
# deny_count <hook> <rule-id>: append "YYYY-MM-DD<TAB>hook<TAB>rule" to ${GUARD_DENY_FILE:-${CLAUDE_DIR:-~/.claude}/state/guard-denies.tsv} (no CLAUDE_DIR and no HOME: nothing written).
# Only fixed tokens ([a-z0-9-]+, else "invalid") are written, never command text (K-23). Never fails the caller.
deny_count() {
  local h=$1 r=$2 b=${CLAUDE_DIR:-${HOME:+$HOME/.claude}} f=${GUARD_DENY_FILE:-${b:+$b/state/guard-denies.tsv}} d=${GUARD_DENY_DATE:-}
  [ -n "$f" ] || return 0
  [[ $d =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || d=$(date +%F)
  [[ $h =~ ^[a-z0-9-]+$ ]] || h=invalid
  [[ $r =~ ^[a-z0-9-]+$ ]] || r=invalid
  { mkdir -p "$(dirname "$f")" && printf '%s\t%s\t%s\n' "$d" "$h" "$r" >>"$f"; } 2>/dev/null
  return 0
}
