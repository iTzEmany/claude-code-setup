#!/usr/bin/env bash
# The kickoff state file: rounds done, answers not yet written to documents, documents written, resume.
# It is the kickoff's handoff: context.sh puts it back in the chat after a compaction while it is IN_PROGRESS and bound to the session.
#
# Usage:
#   kickoff.sh start                     resume the IN_PROGRESS kickoff (or create one), bind it to this session, print the path
#   kickoff.sh new                       archive the current kickoff and create a new one
#   kickoff.sh close [DONE|CANCELLED]    change the status (default DONE)
#   kickoff.sh status                    path, status and table of rounds
#   kickoff.sh refactor <command>        the same for /refactor, in its own file: does not touch a running kickoff
#
# The file is <project state dir>/kickoff/status.md (refactor/status.md for /refactor) (lib.sh): outside the repo, same from every worktree.
set -uo pipefail

die() {
  echo "kickoff: $*" >&2
  exit 1
}

. "$(dirname "$(readlink -f "$0")")/lib.sh" || die "lib.sh missing"
dir=$(pilot_dir "$(session_project "${CLAUDE_CODE_SESSION_ID:-}" "" "$PWD")") || exit 1
kind=kickoff
[ "${1:-}" = refactor ] && kind=refactor && shift
f=$dir/$kind/status.md
sid=${CLAUDE_CODE_SESSION_ID:-(outside Claude Code)}
now() { date '+%F %H:%M'; }

case ${1:-status} in
start | new)
  mkdir -p "$dir/$kind" || die "cannot create $dir"
  if [ "$1" = start ] && [ -f "$f" ] && [[ $(status_of "$f") == "IN_PROGRESS"* ]]; then
    sed -i "s/^status: .*/status: IN_PROGRESS/; s/^session: .*/session: $sid/; s/^updated: .*/updated: $(now)/" "$f"
    printf -- '- %s resumed from session %s\n' "$(date '+%m-%d %H:%M')" "$sid" >>"$f"
    echo "$f"
    exit 0
  fi
  if [ -f "$f" ]; then # the previous kickoff stays in the archive
    a=${f%.md}-$(date +%F-%H%M%S).md
    [ -e "$a" ] && a=${a%.md}-$$.md
    mv "$f" "$a"
  fi
  if [ "$kind" = refactor ]; then
    title=Refactor
    rounds='| 0 | Starting point | todo | |
| 1 | Scan | todo | |
| 2 | Goals and untouchables | todo | |
| 3 | Direction and mockup | todo | |
| 4 | Safety net | todo | |
| 5 | Plan | todo | |
| 6 | Closing | todo | |'
  else
    title=Kickoff
    rounds='| 0 | Starting point | todo | |
| 1 | Goal and users | todo | |
| 2 | Requirements | todo | |
| 3 | Constraints and scope | todo | |
| 4 | Stack | todo | |
| 5 | Look | todo | |
| 6 | Architecture and risks | todo | |
| 7 | Process and autonomy | todo | |
| 8 | Plan | todo | |
| 9 | Skills and automations | todo | |
| 10 | Repo setup | todo | |'
  fi
  cat >"$f" <<EOT
# $title: $(basename "$(git rev-parse --show-toplevel 2>/dev/null || pwd)")

status: IN_PROGRESS
project: $(git rev-parse --show-toplevel 2>/dev/null || pwd)
session: $sid
started: $(now)
updated: $(now)

## Rounds
<!-- state: todo · in progress · done · skipped (with the reason) -->
| # | Round | State | Written to disk |
|---|---|---|---|
$rounds

## Resume
<!-- next concrete action · what I know that is not in the documents · what NOT to redo -->

## Deferred questions
<!-- doubts that belong to a later round -->

## Unwritten answers
<!-- notes of the current round's answers; emptied when the round's document is on disk -->

## Log
- $(date '+%m-%d %H:%M') start
EOT
  echo "$f"
  ;;
close)
  [ -f "$f" ] || die "no $kind in $dir"
  s=${2:-DONE}
  case $s in DONE | CANCELLED) ;; *) die "status: DONE or CANCELLED" ;; esac
  sed -i "s/^status: .*/status: $s/; s/^updated: .*/updated: $(now)/" "$f"
  printf -- '- %s status %s\n' "$(date '+%m-%d %H:%M')" "$s" >>"$f"
  echo "$f: $s"
  ;;
status)
  [ -f "$f" ] || {
    echo "no $kind in $dir"
    exit 0
  }
  echo "$f"
  sed -n '/^status:/p; /^updated:/p' "$f"
  sed -n '/^## Rounds/,/^## /{/^| *[0-9]/p}' "$f"
  ;;
*) sed -n '5,10p' "$0" >&2 && exit 2 ;;
esac
