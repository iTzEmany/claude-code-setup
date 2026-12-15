#!/usr/bin/env bash
# Test of commit-task.sh in a temp git repo with a fake origin: outside-list refusal, suppression detection,
# --reason pass, removed/changed assertions without false positives, D-? numbering, duplicate refusal.
set -uo pipefail
here=$(dirname "$(readlink -f "$0")")
T=$(mktemp -d) && trap 'rm -rf "$T"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
ct() { "$here/commit-task.sh" "$@"; }
fail() { echo "FAILED: $1"; exit 1; }
expect_rc() { local want=$1 name=$2; shift 2; local out; out=$("$@" 2>&1); local rc=$?; [ "$rc" -eq "$want" ] || { echo "$out"; fail "$name (rc $rc, wanted $want)"; }; LAST=$out; }

git init -q --bare "$T/origin.git"
git init -q -b main "$T/w" && cd "$T/w" && git remote add origin "$T/origin.git"
mkdir docs && printf '| ID | decision |\n|---|---|\n| D-1 | first |\n| D-2 | second |\n' >docs/decisions.md
echo a >a.txt && echo b >b.txt
git add -A && git commit -qm init && git push -q origin main && git remote set-head origin main >/dev/null 2>&1

# 1. outside the list
echo a2 >>a.txt; echo b2 >>b.txt; git add b.txt
expect_rc 1 "outside-list" ct -m x -- a.txt
grep -q 'b.txt' <<<"$LAST" || fail "outside-list should name b.txt"
git restore --staged a.txt b.txt; git checkout -q -- b.txt a.txt

# 2. suppression detection, then --reason
echo 'x = 1  # noqa' >s.py
expect_rc 1 "suppression" ct -m s -- s.py
grep -q "suppression in s.py" <<<"$LAST" || { echo "$LAST"; fail "suppression not listed"; }
expect_rc 0 "reason pass" ct -m s --reason "legacy import" -- s.py
git log -1 --format=%B | grep -q 'legacy import' || fail "reason missing from commit body"

# 3. clean commit, removed assert, deleted rename
echo ok >c.txt
expect_rc 0 "clean commit" ct -m c -- c.txt
printf 'def test_a():\n    assert f(1) == 2\n' >test_a.py; ct -m t -- test_a.py >/dev/null 2>&1
printf 'def test_a():\n    f(1)\n' >test_a.py
expect_rc 1 "removed assert" ct -m t2 -- test_a.py
git restore --staged test_a.py; git checkout -q -- test_a.py

# 3b. false positives of the scan: changed import, moved assertion, new numbers next to an unrelated change
git restore --staged . 2>/dev/null
printf 'import { expect } from "bun:test";\ntest("one", () => {\n  expect(f(1)).toBe(2);\n  expect(g(1)).toBe(3);\n});\n' >m.test.ts; ct -m m -- m.test.ts >/dev/null 2>&1
printf 'import { expect, it } from "bun:test";\ntest("one", () => {\n  expect(g(1)).toBe(3);\n  expect(f(1)).toBe(2);\n});\n' >m.test.ts
expect_rc 0 "import change + moved assertion" ct -m m2 -- m.test.ts
printf 'import { expect, it } from "bun:test";\ntest("renamed", () => {\n  expect(h(5)).toBe(7);\n  expect(g(1)).toBe(3);\n  expect(f(1)).toBe(2);\n});\n' >m.test.ts
expect_rc 0 "new numbers beside a rename" ct -m m3 -- m.test.ts
sed -i 's/toBe(7)/toBe(8)/' m.test.ts
expect_rc 1 "changed expected value" ct -m m4 -- m.test.ts
grep -qF 'changed numbers in test m.test.ts: expect(h(5)).toBe(7);  ->  expect(h(5)).toBe(8);' <<<"$LAST" || { echo "$LAST"; fail "changed value not shown as a pair"; }
grep -q 'removed assertion' <<<"$LAST" && fail "changed value also reported as removed assertion"
git restore --staged m.test.ts; git checkout -q -- m.test.ts

# 4. D-? numbering: max over file and origin/main
git checkout -q -b feat
printf '| D-9 | on base only |\n' >>docs/decisions.md && git add -A && git commit -qm base9 && git push -q origin feat:main
git reset -q --hard HEAD~1 && git fetch -q origin
printf '| D-? | mine |\n' >>docs/decisions.md
expect_rc 0 "D-? numbering" ct -m d -- docs/decisions.md
grep -q '^| D-10 | mine |' docs/decisions.md || { cat docs/decisions.md; fail "expected D-10"; }
grep -qF 'numbered up to D-10+' <<<"$LAST" || { echo "$LAST"; fail "numbering message"; }
printf 'Agents write `D-?` in prose\n| D-? | second |\n' >>docs/decisions.md
expect_rc 0 "D-? numbering rows only" ct -m d2 -- docs/decisions.md
grep -q '^| D-11 | second |' docs/decisions.md && grep -qF 'Agents write `D-?` in prose' docs/decisions.md || { cat docs/decisions.md; fail "only the row should be numbered"; }
printf '| D-? | 2026-12-15 | Area: first title | c | — | r | user |\n| D-? | 2026-12-15 | Area: second title | c | — | r | user |\n| D-? |\n' >>docs/decisions.md
expect_rc 0 "D-? batch with titles" ct -m d3 -- docs/decisions.md
grep -qxF 'commit-task: D-12 Area: first title' <<<"$LAST" && grep -qxF 'commit-task: D-13 Area: second title' <<<"$LAST" && grep -qxF 'commit-task: D-14' <<<"$LAST" || { echo "$LAST"; fail "per-decision lines"; }
[ ! -e docs/decisions.md.titles ] && [ ! -e docs/decisions.md.tmp ] || fail "temp file left behind"
printf '| D-? | row that cites D-? in its text |\n' >>docs/decisions.md
expect_rc 0 "D-? inside a row" ct -m d4 -- docs/decisions.md
grep -qF '| D-15 | row that cites D-? in its text |' docs/decisions.md || { tail -2 docs/decisions.md; fail "text D-? must stay"; }
git reset -q --hard HEAD~1
git reset -q --hard HEAD~1

# 5. duplicate vs origin/main
git reset -q --hard HEAD~1
printf '| D-9 | clash |\n' >>docs/decisions.md
expect_rc 1 "duplicate id" ct -m dup -- docs/decisions.md
grep -q 'D-9' <<<"$LAST" || fail "duplicate message should name D-9"

# 6. more suppressions, lowered threshold, profile found from a worktree
git reset -q --hard origin/main 2>/dev/null || git reset -q --hard HEAD
for l in 'x = 1  # type: ignore' '@SuppressWarnings("x")' 'y = 2  # pylint: disable=foo'; do
  printf '%s\n' "$l" >sup.py; expect_rc 1 "suppression: $l" ct -m s -- sup.py; git restore --staged sup.py; rm -f sup.py
done
printf '[tool.coverage.report]\nfail_under = 90\n' >pyproject.toml; git add -A; git commit -qm cfg
printf '[tool.coverage.report]\nfail_under = 80\n' >pyproject.toml
expect_rc 1 "lowered threshold" ct -m low -- pyproject.toml
grep -q 'lowered threshold' <<<"$LAST" || fail "lowered threshold not listed"
printf '[tool.coverage.report]\nfail_under = 95\n' >pyproject.toml
expect_rc 0 "raised threshold" ct -m up -- pyproject.toml
mkdir -p .claude && printf '| fast checks | `false` |\n' >.claude/pilot.md # untracked profile in the main checkout
git worktree add -q "$T/wt" -b wtb; cd "$T/wt"; echo z >z.txt
expect_rc 1 "profile from worktree" ct -m z -- z.txt
grep -q 'fast checks failed' <<<"$LAST" || fail "worktree should find main profile"
echo ok
