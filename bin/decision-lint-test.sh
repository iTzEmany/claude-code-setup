#!/bin/bash
# Tests decision-lint.sh on temp git repos (no network).
set -uo pipefail
S=$(dirname "$(readlink -f "$0")")/decision-lint.sh
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail=0
export HOME=$t/home GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null; mkdir -p "$HOME"
chk() { [ "$1" = "$2" ] || { echo "FAIL: $3 (got '$1')"; fail=1; }; }
# case <name> <expected-exit> <expected-output-substring> <body-text|-> <setup-cmds>: runs setup on a branch off main, then lints
run() {
  local n=$1 want=$2 sub=$3 body=$4 setup=$5 r="$t/$1"
  mkdir -p "$r" && cd "$r" && git init -q -b main
  git config user.name t; git config user.email t@t
  mkdir -p claude/scripts claude/skills docs/components
  printf '| D-1 | old |\n' >docs/decisions.md; : >claude/scripts/x.sh; : >claude/CLAUDE.md
  git config commit.gpgsign false; git add -A && git commit -qm base && git checkout -qb feat
  eval "$setup"; git add -A && git commit -qm change --allow-empty --no-gpg-sign
  printf '%s\n' "$body" >"$r.body"
  out=$(bash "$S" main HEAD "$r.body" 2>&1); rc=$?
  chk "$rc" "$want" "$n exit"
  case $out in *"$sub"*) ;; *) echo "FAIL: $n output lacks '$sub': $out"; fail=1;; esac
}
row() { printf '| D-2 | new |\n' >>docs/decisions.md; }
run docs-only 0 "" - 'echo x >docs/a.md'
run no-row 1 "no row added or changed in docs/decisions.md" - 'echo 1 >claude/scripts/x.sh; echo 1 >>docs/components/scripts.md'
run ok 0 "" - 'echo 1 >claude/scripts/x.sh; row; echo 1 >>docs/components/scripts.md'
run no-doc 1 "docs/components/scripts.md not touched (claude/scripts/x.sh changed)" - 'echo 1 >claude/scripts/x.sh; row'
run q-row 0 "" - 'echo 1 >claude/scripts/x.sh; printf "| D-? | n |\n" >>docs/decisions.md; echo 1 >>docs/components/scripts.md'
run changed-row 0 "" - 'echo 1 >claude/scripts/x.sh; sed -i "s/old/older/" docs/decisions.md; echo 1 >>docs/components/scripts.md'
run claude-md 0 "" - 'echo 1 >claude/CLAUDE.md; row'
run skip 0 "decision-lint: skipped: typo fix" $'intro\nNo-Decision: typo fix' 'echo 1 >claude/scripts/x.sh'
run skip-empty 1 "Add a D-? row" $'No-Decision:   ' 'echo 1 >claude/scripts/x.sh'
run two-areas 1 "docs/components/skills.md not touched" - 'echo 1 >claude/scripts/x.sh; echo 1 >claude/skills/s.md; row; echo 1 >>docs/components/scripts.md'
run del-row 1 "no row added" - 'echo 1 >claude/CLAUDE.md; : >docs/decisions.md'
run del-file 1 "docs/components/scripts.md not touched" - 'git rm -q claude/scripts/x.sh; row'
run rename 1 "docs/components/scripts.md not touched" - 'git mv claude/scripts/x.sh claude/scripts/y.sh; row'
run spaces 1 "docs/components/scripts.md not touched (claude/scripts/a b é.sh" - 'echo 1 >"claude/scripts/a b é.sh"; row'
exit $fail
