#!/usr/bin/env bash
# Pins the vendored skill claude/skills/diagnosing-bugs (D-48: never edited; D-61: anchors of diagnosing-bugs-plus).
# Upstream: github.com/mattpocock/skills, path skills/engineering/diagnosing-bugs, commit f3fc5632f (2026-10-07).
set -uo pipefail
root=$(dirname "$(readlink -f "$0")")/../..
SKILL_SHA=849198df88cdb65fd0d97236604c1fca7ff2f22d2f705f9724a800d0266b118d
HITL_SHA=35103539fc36873eea36074769ad454f9379d6fc8b2dc0e26ce987fd3bfe5503
fail=0
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT

# check <dir>: exactly the two pinned files, with the pinned hashes. Prints the problems; returns 1 on any.
check() {
  local d=$1 rc=0 files
  files=$(cd "$d" && find . -type f | LC_ALL=C sort)
  [ "$files" = $'./SKILL.md\n./scripts/hitl-loop.template.sh' ] || { echo "file list differs: $files"; rc=1; }
  [ "$(sha256sum "$d/SKILL.md" 2>/dev/null | cut -d' ' -f1)" = "$SKILL_SHA" ] || { echo "SKILL.md hash differs"; rc=1; }
  [ "$(sha256sum "$d/scripts/hitl-loop.template.sh" 2>/dev/null | cut -d' ' -f1)" = "$HITL_SHA" ] || { echo "hitl-loop.template.sh hash differs"; rc=1; }
  return $rc
}
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

real=$root/claude/skills/diagnosing-bugs
if out=$(check "$real"); then ok "real folder matches the pin"
else bad "real folder: $out"; echo "diagnosing-bugs differs from the pinned upstream copy (D-48: never edit it). After a deliberate upstream update: re-anchor claude/skills/diagnosing-bugs-plus/SKILL.md on the new phase titles, then update the hashes here."; fi

cp -r "$real" "$t/flip"
printf 'X' | dd of="$t/flip/SKILL.md" bs=1 seek=0 conv=notrunc 2>/dev/null
check "$t/flip" >/dev/null && bad "flipped byte not detected" || ok "flipped byte detected"

cp -r "$real" "$t/extra"; : > "$t/extra/extra.md"
check "$t/extra" >/dev/null && bad "extra file not detected" || ok "extra file detected"

exit $fail
