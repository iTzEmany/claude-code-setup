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
if out=$(timeout 60 python3 -I bin/bare-ids.py --self-check 2>&1); then echo "ok   bare-ids self-check ($(( $(date +%s) - s ))s)"
else echo "FAIL bare-ids self-check"; echo "$out" | tail -5 | sed 's/^/     /'; fail=1; fi
s=$(date +%s)
if out=$(timeout 60 python3 -I bin/measures.py --self-check 2>&1); then echo "ok   measures self-check ($(( $(date +%s) - s ))s)"
else echo "FAIL measures self-check"; echo "$out" | tail -5 | sed 's/^/     /'; fail=1; fi
s=$(date +%s)
if out=$(LINT_HOME="$PWD/claude" timeout 300 bash claude/scripts/routine-lint.sh 2>&1); then echo "ok   routine-lint ($(( $(date +%s) - s ))s)"
else echo "FAIL routine-lint"; echo "$out" | tail -5 | sed 's/^/     /'; fail=1; fi
if bare=$(sed -E 's/\$\{HOME:[-+][^}]*\}//g' claude/hooks/*.sh claude/scripts/lib.sh claude/scripts/context.sh | grep -nE '(^|[^\\])\$HOME|\$\{HOME\}' | grep -vE '^[0-9]+:[[:space:]]*#'); then echo "FAIL bare \$HOME in hooks/lib/context (use \${HOME:-}):"; echo "$bare" | sed 's/^/     /'; fail=1; else echo "ok   no bare \$HOME in hooks, lib.sh, context.sh"; fi
exit $fail
