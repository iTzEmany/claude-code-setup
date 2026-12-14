#!/usr/bin/env bash
# Checks that every section title diagnosing-bugs-plus cites in another file still exists there (K-13; routine-lint only checks paths).
set -uo pipefail
root=$(dirname "$(readlink -f "$0")")/../..
# "target file (relative to the skills dir)|anchor text in plus's SKILL.md|grep -F text in the target"
ANCHORS=(
  'diagnosing-bugs/SKILL.md|Phase 1: Build a feedback loop|## Phase 1: Build a feedback loop'
  'diagnosing-bugs/SKILL.md|Phase 3: Hypothesise|## Phase 3: Hypothesise'
  'diagnosing-bugs/SKILL.md|Phase 5: Fix + regression test|## Phase 5: Fix + regression test'
  'diagnosing-bugs/SKILL.md|Phase 6: Cleanup|## Phase 6: Cleanup'
  'detective/sweep.md|## repo|## repo'
  'detective/notebook.md|Timeline|## Timeline'
  'detective/notebook.md|Known bugs|## Known bugs'
  'detective/notebook.md|Hypotheses — round 2|## Hypotheses — round 2'
  'detective/notebook.md|Counterevidence|## Counterevidence'
  'detective/notebook.md|Verdict|## Verdict'
  'detective/SKILL.md|detective rule 2|2. **Redaction.**'
  'detective/SKILL.md|Phase 2 (b)|(b) **Known bugs**'
  'detective/SKILL.md|detective Phase 4|## Phase 4'
  'detective/SKILL.md|Phase 6|## Phase 6'
)
fail=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

# check <skills dir>: prints one line per missing anchor; returns 1 on any.
check() {
  local d=$1 rc=0 a file anchor text
  for a in "${ANCHORS[@]}"; do
    IFS='|' read -r file anchor text <<<"$a"
    grep -qF -- "$anchor" "$d/diagnosing-bugs-plus/SKILL.md" || { echo "anchor '$anchor' not in diagnosing-bugs-plus/SKILL.md: update diagnosing-bugs-plus/SKILL.md or this list together"; rc=1; }
    grep -qF -- "$text" "$d/$file" 2>/dev/null || { echo "anchor '$text' not in $file: update diagnosing-bugs-plus/SKILL.md or this list together"; rc=1; }
  done
  return $rc
}

t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
if out=$(check "$root/claude/skills"); then ok "all ${#ANCHORS[@]} anchors present"; else bad "$out"; fi

cp -r "$root/claude/skills" "$t/s"
sed -i 's/^## Known bugs/## Known issues/' "$t/s/detective/notebook.md"
check "$t/s" >/dev/null && bad "renamed notebook heading not detected" || ok "renamed notebook heading detected"

cp -r "$root/claude/skills" "$t/p"
sed -i 's/Phase 3: Hypothesise/Phase 3: Hypothesize/' "$t/p/diagnosing-bugs-plus/SKILL.md"
check "$t/p" >/dev/null && bad "typo in plus not detected" || ok "typo in plus detected"

exit $fail
