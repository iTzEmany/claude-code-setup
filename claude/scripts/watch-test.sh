#!/usr/bin/env bash
# Self-test for watch.sh heavy slots (MemAvailable faked with WATCH_MEMINFO).
set -u
d=$(dirname "$(readlink -f "$0")"); fail=0
t=$(mktemp -d /tmp/claude-$UID/wt.XXXX 2>/dev/null || { mkdir -p /tmp/claude-$UID; mktemp -d /tmp/claude-$UID/wt.XXXX; })
export XDG_RUNTIME_DIR=$t
unset WATCH_HEAVY # the suite itself may run under watch.sh --heavy: a nested watch.sh would skip the lock (watch.sh:49)
ck() { [ "$1" = "$2" ] || { echo "FAIL: $3 (got '$1' want '$2')"; fail=1; }; }
printf 'MemAvailable: 12000000 kB\n' >"$t/big"; printf 'MemAvailable: 4000000 kB\n' >"$t/small"
run() { WATCH_MEMINFO=$1 "$d/watch.sh" --heavy 1m "$t/$2.log" -- "${@:3}" >/dev/null 2>&1 & }
run "$t/big" a sleep 30; sleep 1
run "$t/big" b sleep 1; sleep 8
grep -q 'END exit 0' "$t/b.log"; ck $? 0 "second slot runs concurrently with >= 8 GiB"
grep -q WAITING "$t/b.log"; ck $? 1 "no waiting with big RAM"
run "$t/big" c sleep 20; sleep 1   # both slots now busy
run "$t/big" w sleep 1; sleep 3
grep -q 'WAITING behind: .*sleep 20.*elapsed.*estimate' "$t/w.log"; ck $? 0 "waiter shows holder info"
grep -q "\[$(basename "$(git rev-parse --show-toplevel 2>/dev/null || pwd)")\]" "$t/w.log"; ck $? 0 "waiter shows project"
wait
rm -f "$t"/*.log
run "$t/small" a sleep 8; sleep 1
run "$t/small" b sleep 1; sleep 3
grep -q WAITING "$t/b.log"; ck $? 0 "second waits with < 8 GiB"
grep -q START "$t/b.log"; ck $? 1 "second not started yet"
wait; grep -q 'END exit 0' "$t/b.log"; ck $? 0 "second runs after first ends"
rm -f "$t"/*.log
# a waiter must not be overtaken by a job that arrives just after the slot frees (old flock polling let it barge in)
run "$t/small" a sleep 4; sleep 1
run "$t/small" b sleep 1
until grep -q END "$t/a.log"; do sleep 0.1; done; sleep 0.3  # slot just freed, b is still between polls
run "$t/small" x sleep 1
wait
order=$(for n in b x; do grep -h START "$t/$n.log" | cut -c4-11 | sed "s/$/ $n/"; done | sort | awk '{printf "%s", $2}')
ck "$order" bx "waiters start in arrival order (FIFO)"
rm -f "$t"/*.log
run "$t/big" r echo first; wait; run "$t/big" r echo second; wait
grep -q first "$t/r.log.1" && ! grep -q second "$t/r.log.1" && grep -q second "$t/r.log" && ! grep -q first "$t/r.log"; ck $? 0 "previous log kept in <log>.1"
rm -f "$t"/*.log
run "$t/small" a sleep 12; sleep 1
run "$t/small" w sleep 1; sleep 1
rm -f "$t"/claude-heavy.queue/*; sleep 3
ls "$t"/claude-heavy.queue/*-* >/dev/null 2>&1; ck $? 0 "removed queue ticket is recreated while waiting"
wait
grep -q 'END exit 0' "$t/w.log"; ck $? 0 "waiter whose ticket vanished still runs"
rm -rf "$t"; [ $fail -eq 0 ] && echo "watch-test: OK"; exit $fail
