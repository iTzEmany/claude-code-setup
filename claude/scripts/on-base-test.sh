#!/usr/bin/env bash
# Self-test for on-base.sh: temp repo with a temp bare origin.
set -u
d=$(dirname "$(readlink -f "$0")"); fail=0
chk() { [ "$1" = "$2" ] || { echo "FAIL: $3 (got '$1', want '$2')"; fail=1; }; }
t=$(mktemp -d) && trap 'rm -rf "$t"' EXIT
export ON_BASE_ROOT=$t/wt
export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
git init -q --bare "$t/origin.git"
git init -q -b main "$t/repo" && cd "$t/repo" || exit 1
git remote add origin "$t/origin.git"
echo base >f; git add f; git commit -qm base; git push -q origin main
git branch other; git checkout -q other; echo otherbase >f; git commit -qam other; git push -q origin other; git checkout -q main
git fetch -q origin
echo dirty >f; echo new >untracked
lsob() { ls -d "$ON_BASE_ROOT"/on-base.* 2>/dev/null; }
before=$(lsob)
ob() { "$d/on-base.sh" "$@"; }

chk "$(ob -- cat f | grep -c '^base$')" 1 "command sees the base content"
chk "$(cat f)" dirty "working tree keeps its dirty content"
ob -- bash -c 'exit 7' >/dev/null; chk $? 7 "exit code of the command"
chk "$(ob -- true >/dev/null; echo $?)" 0 "exit 0 on success"
chk "$(git worktree list | wc -l)" 1 "worktree list unchanged (also after a failure)"
chk "$(git status --porcelain | tr '\n' ' ')" " M f ?? untracked " "working tree status unchanged"
chk "$(ob --ref origin/other -- cat f | grep -c '^otherbase$')" 1 "--ref honored"
chk "$(lsob)" "$before" "no on-base temp dir left behind"
ob >/dev/null 2>&1; chk $? 2 "no command exits 2"
(cd "$t" && "$d/on-base.sh" -- true >/dev/null 2>&1); chk $? 2 "outside a repo exits 2"
[ $fail -eq 0 ] && echo "on-base-test: OK"; exit $fail
