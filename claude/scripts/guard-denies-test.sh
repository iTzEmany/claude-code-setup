#!/usr/bin/env bash
# Self-test for scripts/guard-denies.sh and deny_count (scripts/deny-count.sh). No real clock: --now and GUARD_DENY_DATE are injected.
set -u
d=$(dirname "$(readlink -f "$0")"); fail=0
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export GUARD_DENY_FILE=$tmp/state/g.tsv
o=$("$d/guard-denies.sh" --days 30 --now 2026-12-15); [ "$o" = "no guard denies in the last 30 days" ] || { echo "FAIL missing file: $o"; fail=1; }
mkdir -p "$tmp/state"
printf '%s\t%s\t%s\n' 2026-12-14 guard-processes long-sleep 2026-12-10 guard-processes long-sleep 2026-12-01 agent-model-guard no-model \
  2026-11-15 detective-guard read-only 2026-11-16 detective-guard read-only 2026-12-16 detective-guard read-only >"$GUARD_DENY_FILE"
echo garbage >>"$GUARD_DENY_FILE"
o=$("$d/guard-denies.sh" --days 30 --now 2026-12-15)
exp=$'guard denies, last 30 days (count, hook, rule):\n2\tguard-processes\tlong-sleep\n1\tagent-model-guard\tno-model\n1\tdetective-guard\tread-only'
[ "$o" = "$exp" ] || { echo "FAIL counts: $o"; fail=1; }
o=$("$d/guard-denies.sh" --days 3 --now 2026-12-15); case $o in *"long-sleep"*) ;; *) echo "FAIL 3 days: $o"; fail=1 ;; esac
[[ $o != *no-model* ]] || { echo "FAIL window"; fail=1; }
o=$("$d/guard-denies.sh" --days 1 --now 2026-12-30); [ "$o" = "no guard denies in the last 1 days" ] || { echo "FAIL empty window: $o"; fail=1; }
# deny_count: format, whitelist, never fails
. "$d/deny-count.sh"
: >"$GUARD_DENY_FILE"
GUARD_DENY_DATE=2026-12-15 deny_count my-hook rule-1; GUARD_DENY_DATE=2026-12-15 deny_count 'rm -rf x' 'A B'
[ "$(cat "$GUARD_DENY_FILE")" = $'2026-12-15\tmy-hook\trule-1\n2026-12-15\tinvalid\tinvalid' ] || { echo "FAIL deny_count: $(cat "$GUARD_DENY_FILE")"; fail=1; }
GUARD_DENY_FILE=/proc/nope/x.tsv deny_count a b; [ $? -eq 0 ] || { echo "FAIL deny_count must return 0"; fail=1; }
# counter file in a missing state dir is created; bad GUARD_DENY_DATE falls back to today
GUARD_DENY_FILE=$tmp/new/sub/c.tsv GUARD_DENY_DATE=2026-12-15 deny_count a b; [ "$(cat "$tmp/new/sub/c.tsv")" = $'2026-12-15\ta\tb' ] || { echo "FAIL mkdir -p"; fail=1; }
GUARD_DENY_FILE=$tmp/new/c2.tsv GUARD_DENY_DATE='x;y' deny_count a b; [[ $(cut -f1 "$tmp/new/c2.tsv") =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "FAIL bad date"; fail=1; }
# entry on --now counted, 4-field line ignored, ties sorted by hook then rule
printf '2026-12-15\tb-hook\tr\n2026-12-15\ta-hook\tz\n2026-12-15\ta-hook\ta\n2026-12-15\tx\ty\tz\n' >"$GUARD_DENY_FILE"
o=$("$d/guard-denies.sh" --days 1 --now 2026-12-15 | tail -n +2)
[ "$o" = $'1\ta-hook\ta\n1\ta-hook\tz\n1\tb-hook\tr' ] || { echo "FAIL ties/now/4-field: $o"; fail=1; }
# default window is 30 days
printf '2026-11-16\th\tin\n2026-11-14\th\tout\n' >"$GUARD_DENY_FILE"
o=$(GUARD_DENY_FILE=$GUARD_DENY_FILE "$d/guard-denies.sh" --now 2026-12-15); [[ $o == *in* && $o != *out* ]] || { echo "FAIL default window: $o"; fail=1; }
# missing option values and HOME unset
for a in --days --now; do timeout 5 "$d/guard-denies.sh" $a >/dev/null 2>&1; [ $? -eq 2 ] || { echo "FAIL $a without value must exit 2"; fail=1; }; done
o=$(env -u HOME -u CLAUDE_DIR -u GUARD_DENY_FILE "$d/guard-denies.sh" 2>&1); rc=$?; { [ $rc -eq 1 ] && [[ $o == *"HOME and CLAUDE_DIR are unset"* ]]; } || { echo "FAIL no HOME: rc=$rc $o"; fail=1; }
env -u HOME -u CLAUDE_DIR -u GUARD_DENY_FILE bash -c ". '$d/deny-count.sh'; deny_count a b"; [ $? -eq 0 ] || { echo "FAIL deny_count no HOME"; fail=1; }
[ $fail -eq 0 ] && echo "guard-denies-test: OK"; exit $fail
