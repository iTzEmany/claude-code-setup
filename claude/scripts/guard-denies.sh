#!/usr/bin/env bash
# Counts of guard denies per hook and rule, most first, from the deny counter file (R-60, D-92).
# guard-denies.sh [--days N] [--now YYYY-MM-DD]   (default 30 days, today)
set -u
days=30; now=$(date +%F)
while [ $# -gt 0 ]; do
  case $1 in
    --days) [ $# -ge 2 ] || exit 2; days=$2; shift 2 ;;
    --now) [ $# -ge 2 ] || exit 2; now=$2; shift 2 ;;
    *) echo "usage: guard-denies.sh [--days N] [--now YYYY-MM-DD]" >&2; exit 2 ;;
  esac
done
[[ $days =~ ^[0-9]+$ ]] || { echo "bad --days" >&2; exit 2; }
now=$(date -d "$now" +%F) || exit 2
from=$(date -d "$now -$days days" +%F) || exit 2
b=${CLAUDE_DIR:-${HOME:+$HOME/.claude}} f=${GUARD_DENY_FILE:-${b:+$b/state/guard-denies.tsv}}
[ -n "$f" ] || { echo "guard-denies: HOME and CLAUDE_DIR are unset, no deny file to read" >&2; exit 1; }
out=$(awk -F'\t' -v from="$from" -v now="$now" 'NF == 3 && $1 > from && $1 <= now { c[$2 "\t" $3]++ } END { for (k in c) print c[k] "\t" k }' "$f" 2>/dev/null | sort -t$'\t' -k1,1nr -k2,2 -k3,3)
[ -n "$out" ] || { echo "no guard denies in the last $days days"; exit 0; }
echo "guard denies, last $days days (count, hook, rule):"
printf '%s\n' "$out"
