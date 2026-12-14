#!/usr/bin/env bash
# Run a command on a clean checkout of the base branch ("was it already red?"), without touching the working tree.
# Replaces `git stash`. Creates a detached worktree under /tmp/claude-$UID/, runs the command there, prints the result
# and exit code, and always removes the worktree.
#
# Usage: on-base.sh [--ref origin/<base>] -- <command> [args...]
#        default ref: origin/<default branch> (from origin/HEAD, else origin/main, else origin/master)
# Exit code: that of the command (2 on usage error, 3 if the worktree cannot be created).
# Note: a fresh checkout has no untracked build artifacts (node_modules, .venv, ...): link or install them in the command if needed.
set -uo pipefail
ref=''
if [ "${1:-}" = "--ref" ]; then
  ref=${2:-}
  shift 2 2>/dev/null || true
fi
[ "${1:-}" = "--" ] && shift
[ $# -gt 0 ] || { sed -n '2,9p' "$0" >&2; exit 2; }
git rev-parse --show-toplevel >/dev/null 2>&1 || { echo "on-base: not a git repository" >&2; exit 2; }
if [ -z "$ref" ]; then
  ref=$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null)
  [ -n "$ref" ] || for b in origin/main origin/master; do git rev-parse -q --verify "$b" >/dev/null && ref=$b && break; done
fi
[ -n "$ref" ] || { echo "on-base: cannot determine the base ref; use --ref" >&2; exit 2; }

root=${ON_BASE_ROOT:-/tmp/claude-$UID}
mkdir -p "$root"
wt=$(mktemp -d "$root/on-base.XXXXXX") || exit 3
trap 'git worktree remove --force "$wt" >/dev/null 2>&1; rm -rf "$wt"; git worktree prune >/dev/null 2>&1' EXIT
git worktree add --detach "$wt" "$ref" >/dev/null 2>&1 || { echo "on-base: cannot create a worktree at $ref" >&2; exit 3; }
echo "on-base: running on $ref ($(git -C "$wt" rev-parse --short HEAD)): $*"
(cd "$wt" && "$@")
rc=$?
echo "on-base: exit code $rc on $ref ($([ "$rc" -eq 0 ] && echo green || echo red))"
exit "$rc"
