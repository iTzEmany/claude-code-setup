#!/usr/bin/env bash
# Wait for a PR's outcome with a time limit: never an endless loop, never two waits on the same PR.
# Preferably the PR has auto-merge on (`gh pr merge <n> --auto --squash`); otherwise pass --merge.
#
# Usage:  pr-wait.sh [--merge] <PR number> [estimate in minutes: 15m or 15, default 10m]
#         at 2x the estimate prints a diagnosis and goes on; at 3x exits with the full diagnosis.
#         --merge: two consecutive polls all green and auto-merge off -> `gh pr merge <n> --squash`, then keep waiting for MERGED.
#         A new push (headRefOid changes) prints "new push: restarting" and resets the timer.
# Exit codes (the last line is always `RESULT <name>`):
#   0 MERGED (a warning line lists checks not green) or GREEN_NO_AUTOMERGE (all green, auto-merge off, no --merge)
#   1 RED: a check failed (prints the log tail)   2 TIMEOUT: time ran out or no check started (diagnosis)
#   3 CLOSED without merge   4 STOPPED: no CI runs at all (with --merge), conflict with base, draft, green but not merged, merge command failed
#   5 STOPPED: gh not responding
# RESULT is one of MERGED|RED|TIMEOUT|STOPPED|CLOSED|GREEN_NO_AUTOMERGE.
# For Claude Code: run it with run_in_background and work on something else; the notification arrives on exit. Prints a line only when something changes.
# The repo is the one in the current folder (gh repo view); PR_REPO=<owner/repo> overrides it.
set -uo pipefail
domerge=0
args=()
for a in "$@"; do
  if [ "$a" = --merge ]; then domerge=1; else args+=("$a"); fi
done
set -- "${args[@]+"${args[@]}"}"
# Cause of a gh failure from its stderr text ($1). Network patterns: texts seen from gh 2.45.0 offline (dial tcp, error connecting to, check your internet connection) plus Go's no such host / network is unreachable.
# Network before auth: offline, `gh auth status` reports an invalid token. Not "could not resolve": the real repo-not-found is "GraphQL: Could not resolve to a Repository".
gh_cause() {
  if ! command -v gh >/dev/null 2>&1; then echo "gh is not installed"
  elif grep -qiE 'dial tcp|error connecting to|check your internet connection|no such host|network is unreachable' <<<"$1"; then echo "cannot reach GitHub (network)"
  elif ! gh auth status >/dev/null 2>&1; then echo "gh is not logged in: run gh auth login"
  fi
}
rerr=''
if [ -z "${PR_REPO:-}" ]; then
  rerrf=$(mktemp); repo=$(gh repo view --json nameWithOwner -q .nameWithOwner 2>"$rerrf"); rerr=$(cat "$rerrf"); rm -f "$rerrf"
else repo=$PR_REPO; fi
pr=${1:-}
est=${2:-10}
est=${est%m} # "15m" as in watch.sh; a bare number means minutes
[[ $pr =~ ^[0-9]+$ && $est =~ ^[1-9][0-9]*$ ]] || {
  sed -n '2,16p' "$0" >&2
  echo "RESULT STOPPED"
  exit 2
}
[ -n "$repo" ] || {
  echo "pr-wait: $(gh_cause "$rerr" | grep . || echo "cannot find the GitHub repo (gh repo view); set PR_REPO=<owner/repo>")" >&2
  echo "RESULT STOPPED"
  exit 5
}
poll=${PR_WAIT_POLL:-20} # seconds between checks

# title for readable lines; a failed fetch is not a gh failure (no count), the lines just say "PR #n"
title=$(gh pr view "$pr" -R "$repo" --json title -q .title 2>/dev/null | tr -d '\000\r' | grep -m1 '[^[:space:]]' | tr -d '[:cntrl:]"\\')
title=$(LC_ALL=C.UTF-8 && t=$title && printf '%s' "${t:0:80}") # 80 characters, not bytes
label="PR #$pr${title:+ \"$title\"}"

# one wait per PR: a new one stops the old one (overlapping loops caused the "loops" of past sessions)
run=${XDG_RUNTIME_DIR:-/tmp}/claude-pr-wait/${repo//\//_}
mkdir -p "$run"
lock=$run/$pr.pid
if [ -f "$lock" ]; then
  old=$(cat "$lock" 2>/dev/null)
  if [ -n "$old" ] && [ "$old" != $$ ] && kill -0 "$old" 2>/dev/null; then
    kill "$old" 2>/dev/null
    echo "$(date +%T) $label: stopped the previous wait (pid $old)"
  fi
fi
echo $$ >"$lock"
errf=$(mktemp)
trap '[ "$(cat "$lock" 2>/dev/null)" = "$$" ] && rm -f "$lock"; rm -f "$errf"' EXIT

say() { echo "$(date +%T) $label: $*"; }
mins() { echo $((($(date +%s) - start) / 60)); }
finish() { echo "RESULT $2"; exit "$1"; } # finish <code> <RESULT>

# the base branch's required checks (need admin rights; without, none: only the outcome of the checks that started is looked at)
base=$(gh pr view "$pr" -R "$repo" --json baseRefName -q .baseRefName 2>/dev/null)
required=$(gh api "repos/$repo/branches/${base:-main}/protection/required_status_checks" --jq '.contexts[]' 2>/dev/null | tr '\n' ' ')

j='{}'
checks='[]'
head=''
diagnosis() {
  echo "--- diagnosis of $label after $(mins) min (estimate $est min)"
  jq -r '"state \(.state) · mergeable \(.mergeable) · \(.mergeStateStatus) · auto-merge \(if .autoMergeRequest then "on" else "OFF" end)\(if .isDraft then " · DRAFT" else "" end)"' <<<"$j"
  [ "$(jq length <<<"$checks")" -eq 0 ] && echo "  no CI runs on this PR (no workflow triggered for it: path filters, a missing workflow, or a conflict?)"
  jq -r '.[] | "  check \(.name): \(.status)/\(.conclusion // "-"), started \(.startedAt // "never")"' <<<"$checks"
  for r in $required; do
    jq -e --arg r "$r" 'any(.[]; .name == $r)' <<<"$checks" >/dev/null ||
      echo "  ⚠ the required check \"$r\" has not started: a workflow with path filters or a conflict? Fix: git commit --allow-empty -m 'ci: rerun' and push"
  done
  if jq -e 'any(.[]; .status != "COMPLETED")' <<<"$checks" >/dev/null; then
    echo "  unfinished checks: GitHub-hosted jobs usually start in under a minute; self-hosted ones wait for the laptop to be on"
    gh api "repos/$repo/actions/runners" --jq '.runners[] | "  runner \(.name): \(.status)\(if .busy then " (busy)" else "" end)"' 2>/dev/null
  fi
  [ -n "$head" ] && gh run list -R "$repo" --branch "$head" --limit 4 --json databaseId,workflowName,status,conclusion,createdAt \
    --jq '.[] | "  run \(.databaseId) \(.workflowName): \(.status)/\(.conclusion // "-") created \(.createdAt)"' 2>/dev/null
  echo "--- end of diagnosis"
}

start=$(date +%s)
warned=0
fails=0
last=''
green_since=0
green_n=0 # consecutive all-green polls: one poll can be a rollup caught between runs
nocheck_secs=${PR_WAIT_NOCHECK:-300}
oid=''
merge_sent=0
say "waiting (estimate $est min: diagnosis at $((2 * est)), stop at $((3 * est)); checking every ${poll}s; required: ${required:-none known}$([ "$domerge" -eq 1 ] && echo '; --merge')"
while :; do
  if ! j=$(gh pr view "$pr" -R "$repo" --json state,mergeable,mergeStateStatus,autoMergeRequest,statusCheckRollup,headRefName,headRefOid,isDraft 2>"$errf"); then
    fails=$((fails + 1))
    say "gh not responding ($fails/5): $(head -c 200 "$errf")" # stderr only shown on failure, never mixed into the JSON
    [ "$fails" -ge 5 ] && { c=$(gh_cause "$(cat "$errf")"); [ -n "$c" ] && say "STOPPED: $c"; finish 5 STOPPED; }
    sleep "$poll"
    continue
  fi
  fails=0
  head=$(jq -r .headRefName <<<"$j")
  new_oid=$(jq -r '.headRefOid // ""' <<<"$j")
  if [ -n "$oid" ] && [ "$new_oid" != "$oid" ]; then
    say "new push: restarting"
    start=$(date +%s) warned=0 green_since=0 green_n=0 last='' merge_sent=0
  fi
  oid=$new_oid

  # the latest outcome of each check (a rerun leaves the old one in the rollup too); commit statuses have .context/.state
  checks=$(jq -c '[.statusCheckRollup[]? | {name: (.name // .context),
      status: (.status // (if .state == "PENDING" then "PENDING" else "COMPLETED" end)),
      conclusion: (.conclusion // (if (.state // "PENDING") != "PENDING" then .state else null end)),
      startedAt, url: (.detailsUrl // .targetUrl)}] | group_by(.name) | map(sort_by(.startedAt // "") | last)' <<<"$j")
  summary=$(jq -r 'map("\(.name)=\(if .status == "COMPLETED" then .conclusion else .status end)") | join(" ")' <<<"$checks")

  case $(jq -r .state <<<"$j") in
  MERGED)
    say "MERGED after $(mins) min"
    nongreen=$(jq -r '[.[] | select((.status != "COMPLETED") or ((.conclusion // "") | IN("SUCCESS", "SKIPPED", "NEUTRAL") | not)) | "\(.name)=\(if .status == "COMPLETED" then .conclusion else .status end)"] | join(" ")' <<<"$checks")
    [ -n "$nongreen" ] && say "⚠ merged with non-required checks not green: $nongreen"
    finish 0 MERGED
    ;;
  CLOSED)
    say "CLOSED without merge"
    finish 3 CLOSED
    ;;
  esac

  if [ "$summary" != "$last" ]; then
    say "${summary:-no checks yet}"
    last=$summary
  fi

  bad=$(jq -r '.[] | select(.status == "COMPLETED" and ((.conclusion // "") | IN("SUCCESS", "SKIPPED", "NEUTRAL") | not)) | "\(.name)\t\(.url // "")"' <<<"$checks")
  if [ -n "$bad" ]; then
    say "RED after $(mins) min: $(cut -f1 <<<"$bad" | tr '\n' ' ')"
    while IFS=$'\t' read -r name url; do
      id=$(sed -nE 's#.*/actions/runs/([0-9]+).*#\1#p' <<<"$url")
      [ -n "$id" ] || continue
      log=$(gh run view "$id" -R "$repo" --log-failed 2>&1 | cut -c1-220)
      # test runners print the failing assertion (Expected/Received) well before the log tail
      echo "--- check \"$name\" (run $id): failure lines with context"
      grep -E -B15 -A3 '\(fail\)|[Ee]rror:|Expected|Received|FAIL|AssertionError|panicked' <<<"$log" | head -n 80
      echo "--- last 40 lines of the failed steps"
      tail -n 40 <<<"$log"
      echo "--- remedies: fix and push (auto-merge stays on); a transient failure (network, runner, GitHub) is rerun ONCE: gh run rerun $id --failed -R $repo"
    done <<<"$bad"
    finish 1 RED
  fi
  if [ "$(jq -r .mergeable <<<"$j")" = CONFLICTING ]; then
    say "STOPPED: conflict with base. Fix: git fetch && git merge origin/${base:-main}, resolve, push"
    finish 4 STOPPED
  fi
  if [ "$(jq -r .isDraft <<<"$j")" = true ]; then
    say "STOPPED: it is a draft. Fix: gh pr ready $pr -R $repo"
    finish 4 STOPPED
  fi
  if jq -e 'length > 0 and all(.[]; .status == "COMPLETED")' <<<"$checks" >/dev/null; then
    green_n=$((green_n + 1))
  else
    green_n=0
  fi
  if [ "$green_n" -ge 2 ]; then
    if jq -e '.autoMergeRequest == null' <<<"$j" >/dev/null; then
      if [ "$domerge" -eq 0 ]; then
        say "all green, auto-merge off (no --merge): nothing to wait for. Merge: gh pr merge $pr --squash -R $repo"
        finish 0 GREEN_NO_AUTOMERGE
      fi
      if [ "$merge_sent" -eq 0 ]; then
        merge_sent=1
        say "all green, auto-merge off: merging (--squash)"
        out=$(gh pr merge "$pr" --squash -R "$repo" 2>&1) || {
          say "STOPPED: merge command failed: $(head -c 300 <<<"$out")"
          finish 4 STOPPED
        }
      fi
    fi
    [ "$green_since" -eq 0 ] && green_since=$(date +%s)
    if [ $(($(date +%s) - green_since)) -ge 180 ]; then
      say "STOPPED: green for 3 min but not merged ($(jq -r .mergeStateStatus <<<"$j"))"
      diagnosis
      finish 4 STOPPED
    fi
  fi

  el=$(($(date +%s) - start))
  if [ "$summary" = "" ] && [ "$el" -ge "$nocheck_secs" ]; then
    say "NO CHECK started after $((nocheck_secs / 60)) min"
    diagnosis
    [ "$domerge" -eq 1 ] && finish 4 STOPPED # never merge a PR nothing has verified
    finish 2 TIMEOUT
  fi
  if [ "$warned" -eq 0 ] && [ "$el" -ge $((2 * est * 60)) ]; then
    warned=1
    say "DEADLINE 2x ($(mins) min, estimate $est): diagnosis, going on until 3x"
    diagnosis
  fi
  if [ "$el" -ge $((3 * est * 60)) ]; then
    say "TIMED OUT at 3x ($(mins) min)"
    diagnosis
    finish 2 TIMEOUT
  fi
  sleep "$poll"
done
