#!/bin/bash
# Runs every self-test (claude/scripts/*-test.sh, bin/*-test.sh, install-test.sh) and routine-lint on claude/. Exit 1 if any fails.
# Run from anywhere; a local run goes through ~/.claude/scripts/watch.sh --heavy 5m <log> -- bin/test-all.sh
set -uo pipefail
cd "$(dirname "$(readlink -f "$0")")/.." || exit 2
fail=0
for t in install-test.sh bin/*-test.sh claude/scripts/*-test.sh; do
  [ -e "$t" ] || continue # bin/*-test.sh is absent from the public export
  s=$(date +%s)
  if out=$(timeout 300 bash "$t" 2>&1); then echo "ok   $t ($(( $(date +%s) - s ))s)"
  else echo "FAIL $t"; echo "$out" | tail -5 | sed 's/^/     /'; fail=1; fi
done
s=$(date +%s)
if out=$(LINT_HOME="$PWD/claude" timeout 300 bash claude/scripts/routine-lint.sh 2>&1); then echo "ok   routine-lint ($(( $(date +%s) - s ))s)"
else echo "FAIL routine-lint"; echo "$out" | tail -5 | sed 's/^/     /'; fail=1; fi
exit $fail
