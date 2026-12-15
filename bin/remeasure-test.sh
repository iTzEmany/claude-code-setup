#!/usr/bin/env bash
# Self-test for bin/remeasure.py: temp ledger with fake commands, injected date, decisions.md untouched.
set -u
d=$(dirname "$(readlink -f "$0")"); fail=0
chk() { [ "$1" = "$2" ] || { echo "FAIL: $3 (got '$1', want '$2')"; fail=1; }; }
has() { grep -qF -- "$2" <<<"$1" || { echo "FAIL: $3 (got '$1', want '$2')"; fail=1; }; }
T=$(mktemp -d) && trap 'rm -rf "$T"' EXIT
mkdir "$T/docs"
printf '#!/bin/sh\necho "human line"\necho value=12\n' >"$T/ok.sh"; printf '#!/bin/sh\necho value=7\n' >"$T/low.sh"; printf '#!/bin/sh\necho "no data"\nexit 3\n' >"$T/nodata.sh"; printf '#!/bin/sh\necho oops\n' >"$T/bad.sh"
cat >"$T/docs/rule-metrics.md" <<EOF
# t
| Rule | Metric | Command | Baseline | Target | Interval days |
|---|---|---|---|---|---|
| D-1 | m | \`sh $T/ok.sh\` | 50 | ≤ 13 | 14 |
| D-2 | m | \`sh $T/low.sh\` | 9 | ≤ 10 | 14 |
| D-3 | m | \`sh $T/low.sh\` | not measured | not set | 14 |
| D-4 | m | \`sh $T/bad.sh\` | 1 | 0 | 14 |
| D-5 | m | \`sh $T/nodata.sh\` | 1 | 0 | 14 |
| D-6 | m | \`a | b\` | 1 | 0 | 14 |
EOF
echo "| D-1 | decisions |" >"$T/docs/decisions.md"; cp "$T/docs/decisions.md" "$T/dec.orig"; cp "$T/docs/rule-metrics.md" "$T/led.orig"
L=$T/docs/rule-metrics.md; S=$T/state/rule-metrics.json
mkdir "$T/state"; echo '{"D-1":{"last_run":"2026-11-01","last_value":"40"},"D-2":{"last_run":"2026-12-10","last_value":"3"}}' >"$S"
R() { python3 -I "$d/remeasure.py" --ledger "$L" --state "$S" "$@"; }
chk "$(R --now 2026-12-15 --due-count 2>/dev/null)" 4 "due count"; R --now 2026-12-15 --due-count >/dev/null 2>&1; chk $? 2 "due-count: malformed row exit 2"
out=$(R --now 2026-12-15 2>&1); rc=$?
chk "$rc" 2 "malformed row: exit 2"; has "$out" "warning: D-6: 7 cells" "malformed row warned"
has "$out" "D-5: no data" "no data reported"; [[ $(cat "$S") != *D-5* ]] || { echo "FAIL: no data recorded"; fail=1; }
has "$out" "D-1: 12 (baseline 50, target ≤ 13) met" "due row runs"
has "$out" "D-3: 7 (baseline not measured, target not set) n/a" "never-run row runs"
has "$out" "D-4: measure failed" "no value= reported"
[[ $out != *"D-2:"* ]] || { echo "FAIL: not-due row ran"; fail=1; }
has "$out" "| D-? | 2026-12-15 | Rules: re-measure D-1, D-3 |" "proposed row"
cmp -s "$T/led.orig" "$L" || { echo "FAIL: ledger changed"; fail=1; }
chk "$(jq -r '."D-1".last_run + " " + ."D-1".last_value' "$S")" "2026-12-15 12" "state updated"
chk "$(jq -r '."D-2".last_value' "$S")" 3 "not-due row untouched"
[[ $(cat "$S") != *D-4* ]] || { echo "FAIL: failed row recorded"; fail=1; }
cmp -s "$T/dec.orig" "$T/docs/decisions.md" || { echo "FAIL: decisions.md changed"; fail=1; }
out=$(R --now 2026-12-15 --all 2>&1); has "$out" "D-2: 7 (baseline 9, target ≤ 10) met" "--all runs not-due rows"
[ $fail = 0 ] && echo "remeasure-test: ok"
exit $fail
