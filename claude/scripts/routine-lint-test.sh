#!/usr/bin/env bash
# Tests for routine-lint.sh: one good and one bad input per rule, on a scratch tree.
set -uo pipefail
here=$(dirname "$(readlink -f "$0")")
T=$(mktemp -d) && trap 'rm -rf "$T"' EXIT
export LINT_HOME=$T
mkdir -p "$T"/{scripts,agents,skills/pilot}
printf '# usage: pilot.sh new | worktree <n>\n# --heavy\n' >"$T/scripts/pilot.sh"; cp "$T/scripts/pilot.sh" "$T/scripts/watch.sh"
printf 'x\n' >"$T/agents/implementer.md"
fail=0
check() { # name expected-rc expected-grep (content on stdin)
  cat >"$T/skills/pilot/SKILL.md"
  out=$("$here/routine-lint.sh" 2>&1); rc=$?
  if [ "$rc" = "$2" ] && { [ -z "$3" ] || grep -q -- "$3" <<<"$out"; }; then :; else echo "FAILED: $1 (rc=$rc) $out"; fail=1; fi
}
check good 0 '' <<'X'
Run `~/.claude/scripts/pilot.sh new`, `PL worktree x`, `watch.sh --heavy 5m` then the `implementer` agent; a Plan agent. Old name obiettivo (legacy).
Scripts: `${CLAUDE_SKILL_DIR}/SKILL.md`.
X
mkdir -p "$T/skills/x" && : >"$T/skills/x/y.md"
check r1s 1 'missing path' <<<'See `~/.claude/skills/x/nope.md`.'
check r1sok 0 '' <<<'See `~/.claude/skills/x/y.md`.'
mkdir -p "$T/skills/diagnosing-bugs-plus"
printf 'See `~/.claude/scripts/nope.sh`.\n' >"$T/skills/diagnosing-bugs-plus/SKILL.md"
out=$("$here/routine-lint.sh" 2>&1); grep -q 'diagnosing-bugs-plus/SKILL.md' <<<"$out" || { echo "FAILED: plus skill not linted"; fail=1; }
rm -r "$T/skills/diagnosing-bugs-plus"
check r1 1 'missing path' <<<'See `~/.claude/scripts/nope.sh`.'
check r2a 1 "no 'frobnicate'" <<<'Run `~/.claude/scripts/pilot.sh frobnicate`.'
check r2b 1 "no '--merge'" <<<'Run `watch.sh --merge`.'
check r2c 1 "no 'bogus'" <<<'Run `PL bogus`.'
check r3 1 "agent 'ghost'" <<<'Use the `ghost` agent.'
check r3b 1 "agent 'reviewer'" <<<'Spawn the `reviewer` agent.'
check r4 1 'legacy name' <<<'Run sorveglia.sh now.'
check r4ok 0 '' <<<'Run sorveglia.sh (legacy).'
printf 'x\n' >"$T/agents/newbie.md"
check r3new 0 '' <<<'Spawn `newbie`.'
check r3new2 1 "agent 'reviewer'" <<<'Spawn `newbie` then the `reviewer` agent.'
exit $fail
