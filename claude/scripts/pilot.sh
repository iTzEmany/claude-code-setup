#!/usr/bin/env bash
# The file of an autonomous goal and its link to the Claude Code session, which the Stop hook (pilot-stop.sh)
# uses to keep the agent from stopping while the goal is IN_PROGRESS.
#
# Usage:
#   pilot.sh new "<goal text>"                      create the file, bind it to this session, print its path
#   pilot.sh file                                   print the path of the file bound to this session
#   pilot.sh log "<line>"                           append a dated line to the log (and update «updated»); "-" reads it from stdin
#   pilot.sh close DONE|BLOCKED|PAUSED "<reason>"   change the status; DONE and BLOCKED drop the session link
#   pilot.sh resume [file]                          bind an existing goal to this session (default: the newest IN_PROGRESS
#                                                   or PAUSED one) and set it IN_PROGRESS
#   pilot.sh step <n> <state> [PR]                  update row n of the plan (state: todo|in progress|done|blocked|yours|skipped)
#   pilot.sh section "<name>" "<text>"              replace the body of «## <name>» (e.g. Resume, "Your turn"); "-" reads stdin; "" empties it
#   pilot.sh decision "<line>"                      append "- <line>" to «## Decisions made autonomously»
#   pilot.sh status [file]                          summary + timing line; without file and outside a goal: list all
#   pilot.sh worktree <name> [ref]                  git worktree from <ref> (default HEAD of the current branch), then the profile's «Worktree setup:»
#   pilot.sh dir                                    the project state directory (goals, plans, handoff)
#
# Files live in ~/.claude/pilot/<project>-<hash>/ (lib.sh): outside the repo, same from every worktree.
# The session is CLAUDE_CODE_SESSION_ID (set by Claude Code in the commands it runs).
set -uo pipefail

die() {
  echo "pilot: $*" >&2
  exit 1
}

. "$(dirname "$(readlink -f "$0")")/lib.sh" || die "lib.sh missing"
dir=$(pilot_dir "$(session_project "${CLAUDE_CODE_SESSION_ID:-}" "" "$PWD")")
mkdir -p "$dir/.sessions" || die "cannot create $dir"
sid=${CLAUDE_CODE_SESSION_ID:-}
link=${sid:+$dir/.sessions/$sid}
plink=$(process_key) && plink=$dir/.sessions/$plink # see process_key in lib.sh

now() { date '+%F %H:%M'; }
mine() { # the file bound to this session, if any
  local l
  for l in "$link" "$plink"; do
    [ -n "$l" ] && [ -f "$l" ] && f=$(cat "$l") && [ -f "$f" ] && echo "$f" && return
  done
  return 1
}
bind_session() { # record the session id in the FILE («sessions:» line, no duplicates): costs.sh reads their transcripts
  [ -n "$sid" ] || return 0
  grep -q '^sessions:' "$1" || sed -i 's/^started: /sessions:\n&/' "$1"
  grep -q '^sessions:' "$1" || sed -i '1a sessions:' "$1" # FILE without «started:» (old or hand-written)
  grep -q "^sessions:.*$sid" "$1" || sed -i "s/^sessions:.*/& $sid/" "$1"
}
touch_line() { sed -i "s/^updated: .*/updated: $(now)/" "$1"; }
log_line() {
  printf -- '- %s %s\n' "$(date '+%m-%d %H:%M')" "$2" >>"$1"
  touch_line "$1"
}
to_epoch() { date -d "$1" +%s 2>/dev/null; }

cmd=${1:-status}
shift || true
case $cmd in
new)
  text=${1:-}
  [ -n "$text" ] || die "missing text: pilot.sh new \"<goal>\""
  # only this session's link: the process link survives a /clear, and a new goal replaces it
  if [ -n "$link" ] && [ -f "$link" ] && f=$(cat "$link") && [ -f "$f" ]; then
    case $(status_of "$f") in
    DONE* | BLOCKED*) ;;
    *) die "this session already has an unclosed goal: $f (pilot.sh close … or resume)" ;;
    esac
  fi
  slug=$(printf '%s' "$text" | iconv -f utf-8 -t ascii//TRANSLIT 2>/dev/null | tr 'A-Z' 'a-z' | tr -cs 'a-z0-9' '-' | cut -c1-40 | sed 's/^-*//; s/-*$//')
  f=$dir/$(date +%F-%H%M)-${slug:-goal}.md
  [ -e "$f" ] && f=${f%.md}-$$.md
  cat >"$f" <<EOT
# Goal: $text

status: IN_PROGRESS
project: $(git rev-parse --show-toplevel 2>/dev/null || pwd)
session: ${sid:-(outside Claude Code)}
started: $(now)
updated: $(now)

## Goal (user's words)
$text

## Done criterion
<!-- verifiable: what must be true at the end and the commands that prove it -->

## Plan
<!-- One step = one PR. State: todo · in progress · done · blocked · yours (the user does it) · skipped. Depends on: steps that must be
     merged first (empty = may overlap the others). Tasks and parallel waves of each step: in its plan under plans/. -->
| # | Step | Depends on | Estimate | State | PR | Notes |
|---|---|---|---|---|---|---|

## Decisions made autonomously
<!-- one line per choice: what, why, alternatives, how to revert -->

## Your turn
<!-- only what the user can do: device, commands to paste, why. Format: "- [ ] …" -->

## Questions
<!-- questions waiting for the user's answers (the Stop hook lets the session stop while this has an item). Format: "- [ ] …" -->

## Resume
<!-- the handoff: keep it true at every step. Where I am · open branch/worktree/PR · next concrete action · what I know that is not written elsewhere · what NOT to redo -->

## Log
- $(date '+%m-%d %H:%M') start
EOT
  for l in "$link" "$plink"; do [ -n "$l" ] && echo "$f" >"$l" && rm -f "$l.n"; done
  bind_session "$f"
  [ -n "$link" ] || echo "warning: CLAUDE_CODE_SESSION_ID missing, the Stop hook will not see this goal" >&2
  echo "$f"
  ;;
file)
  mine || die "no goal bound to this session"
  ;;
dir)
  echo "$dir"
  ;;
log)
  line=${1:-}
  [ "$line" = - ] && line=$(cat)
  if ! f=$(mine); then
    echo "pilot: no goal bound to this session, log line dropped" >&2
    exit 0
  fi
  [ -n "$line" ] || die "missing line"
  log_line "$f" "$line"
  ;;
close)
  f=$(mine) || die "no goal bound to this session"
  s=${1:-}
  case $s in DONE | BLOCKED | PAUSED) ;; *) die "status: DONE, BLOCKED or PAUSED" ;; esac
  reason=${2:-}
  [ -n "$reason" ] || die "missing reason"
  esc=$(printf '%s' "$reason" | tr '\n' ' ' | sed -e 's/[\/&]/\\&/g') # the reason goes in a sed replacement
  sed -i "s/^status: .*/status: $s — $esc/" "$f"
  log_line "$f" "status $s: $reason"
  case $s in DONE | BLOCKED) rm -f "$link" "$link.n" ${plink:+"$plink" "$plink.n"} ;; esac
  echo "$f: $s"
  ;;
resume)
  f=${1:-}
  if [ -z "$f" ]; then
    # only IN_PROGRESS or PAUSED goals, never an arbitrary .md (pr-50.md…)
    f=$(mine) || f=$(grep -lE '^status: (IN_PROGRESS|PAUSED)' "$dir"/*.md 2>/dev/null | sort | tail -1)
  fi
  [ -n "$f" ] && [ -f "$f" ] || die "no goal to resume in $dir"
  [ -n "$link" ] || die "CLAUDE_CODE_SESSION_ID missing: resume from a Claude Code session"
  sed -i "s/^status: .*/status: IN_PROGRESS/; s/^session: .*/session: $sid/" "$f"
  log_line "$f" "resumed from session $sid"
  for l in "$link" "$plink"; do [ -n "$l" ] && echo "$f" >"$l" && rm -f "$l.n"; done
  bind_session "$f"
  echo "$f"
  ;;
step)
  f=$(mine) || die "no goal bound to this session"
  n=${1:-}
  [[ $n =~ ^[0-9]+(\.[0-9]+)*[a-z]?$ ]] || die "usage: pilot.sh step <n> <state> [PR]"
  st=${2:-}
  [ -n "$st" ] || die "usage: pilot.sh step <n> <state> [PR]"
  pr=${3:-}
  # rewrite the State and, if given, PR columns of the row «| n | …» inside the Plan section
  re=${n//./\\.}
  awk -v re="$re" -v st="$st" -v pr="$pr" '
    /^## /{inplan = ($0 ~ /^## Plan/)}
    inplan && $0 ~ "^\\| *" re " *\\|" {
      k = split($0, c, "|"); c[6] = " " st " "; if (pr != "") c[7] = " " pr " "
      out = ""; for (i = 2; i < k; i++) out = out "|" c[i]; print out "|"; hit = 1; next }
    {print}
    END{exit hit ? 0 : 3}' "$f" >"$f.tmp"
  rc=$?
  if [ $rc -ne 0 ]; then
    rm -f "$f.tmp"
    die "no row $n in the plan of $f"
  fi
  mv "$f.tmp" "$f"
  touch_line "$f"
  echo "step $n: $st${pr:+ ($pr)}"
  ;;
section | decision)
  f=$(mine) || die "no goal bound to this session"
  if [ "$cmd" = decision ]; then
    name="Decisions made autonomously" text="- ${1:-}" append=1
    [ -n "${1:-}" ] || die "usage: pilot.sh decision \"<line>\""
  else
    name=${1:-} text=${2:-} append=0
    [ -n "$name" ] || die "usage: pilot.sh section \"<name>\" \"<text>\""
    [ "$text" = - ] && text=$(cat)
  fi
  grep -q "^## $name\$" "$f" || die "no section «## $name» in $f"
  printf '%s\n' "$text" >"$f.txt"
  awk -v name="$name" -v tf="$f.txt" -v app="$append" '
    function emit(  l) { while ((getline l < tf) > 0) print l; close(tf); print "" }
    function leave() { if (ins) { if (app) emit(); ins = 0 } }
    /^## /{ leave(); if ($0 == "## " name) { ins = 1; hit = 1; print; if (!app) emit(); next } }
    ins && !app { next }
    ins && /^$/ { next }
    {print}
    END { leave(); exit hit ? 0 : 3 }' "$f" >"$f.tmp"
  rc=$?
  rm -f "$f.txt"
  [ $rc -eq 0 ] || { rm -f "$f.tmp"; die "cannot edit section $name"; }
  mv "$f.tmp" "$f"
  touch_line "$f"
  echo "$name: updated"
  ;;
status)
  f=${1:-}
  [ -n "$f" ] || f=$(mine) || f=''
  if [ -z "$f" ]; then
    shopt -s nullglob
    files=("$dir"/*.md)
    [ ${#files[@]} -gt 0 ] || {
      echo "no goals in $dir"
      exit 0
    }
    # lines, not words: the path may contain spaces
    while IFS= read -r g; do
      printf '%-40s %-17s %s\n' "$(status_of "$g" | cut -c1-40)" "$(sed -n 's/^updated: //p' "$g")" "$(basename "$g")"
    done < <(printf '%s\n' "${files[@]}" | sort -r)
    exit 0
  fi
  [ -f "$f" ] || die "cannot find $f"
  sed -n '1p; /^status:/p; /^updated:/p' "$f"
  echo
  sed -n '/^## Plan/,/^## /{/^|/p}' "$f"
  echo
  echo "Your turn:"
  sed -n '/^## Your turn/,/^## /{/^- /p}' "$f"
  echo
  echo "Last log lines:"
  sed -n '/^## Log/,$p' "$f" | grep '^- ' | tail -n 6
  echo
  # timing line: start, elapsed, minutes per step, steps left, ETA, tokens so far
  start=$(sed -n 's/^started: //p' "$f" | head -1)
  t0=$(to_epoch "$start") || t0=''
  if [ -n "$t0" ]; then
    rows=$(sed -n '/^## Plan/,/^## /{/^| *[0-9]/p}' "$f")
    total=$(grep -c . <<<"$rows")
    done_n=$(grep -ciE '\| *done *\|' <<<"$rows")
    left=$((total - done_n))
    el=$((($(date +%s) - t0) / 60))
    line="Start $start · elapsed $((el / 60))h$((el % 60))m"
    if [ "$done_n" -gt 0 ]; then
      avg=$((el / done_n))
      eta=$(date -d "+$((avg * left)) min" '+%F %H:%M')
      line="$line · avg ${avg} min/step · $left steps left · ETA $eta"
    else
      line="$line · $left steps left · no step done yet, no ETA"
    fi
    tk=''
    if [ -x "$(dirname "$(readlink -f "$0")")/costs.sh" ]; then
      tk=$("$(dirname "$(readlink -f "$0")")/costs.sh" "$f" 2>/dev/null | grep -m1 -E '\*\*(total|totale)\*\*' | awk -F'|' '{gsub(/ /, "", $(NF-1)); print $(NF-1)}')
    fi
    echo "$line · tokens ${tk:-n/a}"
  fi
  ;;
worktree)
  name=${1:-}
  ref=${2:-HEAD}
  [ -n "$name" ] || die "usage: pilot.sh worktree <name> [ref]"
  root=$(repo_root "$PWD")
  git -C "$root" rev-parse --git-dir >/dev/null 2>&1 || die "not in a git repository"
  wt=$root/../$(basename "$root")-$name
  [ -e "$wt" ] && die "$wt already exists"
  # from HEAD of the current branch, not origin/<base>: it carries the work in progress
  git worktree add --no-track -b "$name" "$wt" "$ref" >&2 || die "git worktree add failed"
  prof=$(profile_file "$root")
  setup=$([ -n "$prof" ] && sed -n 's/^ *[-*]* *\**Worktree setup:\** *//p' "$prof" | head -1)
  setup=$(sed -E 's/ (\(| #).*$//; s/^`//; s/`$//' <<<"$setup") # drop " (comment" / " # comment", then surrounding backticks
  [[ $setup == "<"* ]] && setup=''

  if [ -n "$setup" ]; then
    echo "setup: $setup" >&2
    (cd "$wt" && bash -c "$setup") || echo "pilot: worktree setup failed" >&2
  fi
  echo "$wt"
  ;;
*) sed -n '2,21p' "$0" >&2 && exit 2 ;;
esac
