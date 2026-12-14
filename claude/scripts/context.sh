#!/usr/bin/env bash
# Global context hook (~/.claude/settings.json): near the auto-compact window the chat restarts from a written handoff, not from zero.
#   context.sh post    PostToolUse: when the main chat's context passes (window - 50k) asks for the handoff, and again every
#                      +50k (the marker stores the last level warned). The window is the one of the model in use:
#                      modelSettings[<model>].autoCompactWindow, else autoCompactWindow, else 400000.
#   context.sh start   SessionStart startup|compact|clear: always says «reply in Italian» and the Telegram status; after
#                      compact|clear it also puts back the handoff and the IN_PROGRESS goal.
# Handoffs live in <project state dir>/handoff/<session>.md (lib.sh). An error never blocks anything.
# Env: CLAUDE_CODE_AUTO_COMPACT_WINDOW (e.g. «300k») overrides the window; CONTEXT_WARN the first threshold; CONTEXT_STEP the re-warn step.
set -uo pipefail

STEP=${CONTEXT_STEP:-50000}
MAX_INJECTED=${CONTEXT_MAX_CHAR:-9000} # below the inline output limit of hooks
here=$(dirname "$(readlink -f "$0")")
. "$here/lib.sh" 2>/dev/null || exit 0

input=$(cat)
sid=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null) || exit 0
[ -n "$sid" ] || exit 0
cwd=$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null)
tp=$(jq -r '.transcript_path // empty' <<<"$input")
proj=$(session_project "$sid" "$tp" "${cwd:-$PWD}")
dir=$(pilot_dir "$proj")
hdir=$dir/handoff
mark=$hdir/.warned-$sid

say() { # additional context for Claude, in the event's format
  jq -nc --arg e "$1" --arg c "$2" '{hookSpecificOutput: {hookEventName: $e, additionalContext: $c}}'
}
goal_of() { # the IN_PROGRESS goal file bound to a session
  local l=$dir/.sessions/$1 g
  [ -f "$l" ] && g=$(cat "$l") && [ -f "$g" ] && case $(status_of "$g") in IN_PROGRESS*) echo "$g" ;; esac
}
kickoff_of() { # the IN_PROGRESS state file of /kickoff or /refactor; with <sid>, only if bound to that session
  local f
  for f in "$dir"/kickoff/status.md "$dir"/refactor/status.md; do
    [ -f "$f" ] && [[ $(status_of "$f") == IN_PROGRESS* ]] || continue
    [ -z "${1:-}" ] || grep -qx "session: $1" "$f" || continue
    echo "$f"
    return 0
  done
  return 1
}
skill_of() { [[ $1 == */refactor/* ]] && echo refactor || echo kickoff; } # which skill resumes that state file
telegram_line() { # like channel_attivo() in hooks/telegram-specchio.py: an ancestor's command line has --channels
  l=$("$HOME/.local/bin/telegram-router" status --line 2>/dev/null) && [ -n "$l" ] && { echo "$l"; return; } # telegram-router
  local p=$PPID
  while [ "${p:-0}" -gt 1 ]; do
    tr '\0' ' ' <"/proc/$p/cmdline" 2>/dev/null | grep -q -- '--channels' && { echo "📡 Telegram: attivo"; return; }
    p=$(sed 's/.*) //' "/proc/$p/stat" 2>/dev/null | cut -d' ' -f2)
  done
  echo "📡 Telegram: non collegato (session started without ctg)"
}

case ${1:-} in
post)
  [ -z "$(jq -r '.agent_id // empty' <<<"$input")" ] || exit 0 # main chat only, not subagents
  [ -f "$tp" ] || exit 0
  last=$(tail -c 400000 "$tp" | grep '"type":"assistant"' | grep -v '"isSidechain":true' | tail -1)
  # context = input + cache of the last answer of the main chain
  tok=$(jq -r '.message.usage | (.input_tokens // 0) + (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0)' <<<"$last" 2>/dev/null)
  model=$(jq -r '.message.model // empty' <<<"$last" 2>/dev/null)
  win=${CLAUDE_CODE_AUTO_COMPACT_WINDOW:-}
  case $win in *[kK]) win=$((${win%[kK]} * 1000)) ;; *[mM]) win=$((${win%[mM]} * 1000000)) ;; esac
  [[ $win =~ ^[0-9]+$ ]] || win=$(jq -r --arg m "$model" '.modelSettings[$m].autoCompactWindow // .autoCompactWindow // empty' "$HOME/.claude/settings.json" 2>/dev/null)
  [[ $win =~ ^[0-9]+$ ]] || win=400000
  first=${CONTEXT_WARN:-$((win - 50000))}
  [[ ${tok:-} =~ ^[0-9]+$ ]] && [ "$tok" -ge "$first" ] || exit 0
  level=$(((tok - first) / STEP))
  prev=$(cat "$mark" 2>/dev/null)
  [[ $prev =~ ^[0-9]+$ ]] && [ "$level" -le "$prev" ] && exit 0
  mkdir -p "$hdir" && echo "$level" >"$mark"
  k=$((tok / 1000))
  kwin=$((win / 1000))
  if g=$(goal_of "$sid"); then
    say PostToolUse "Context at ${k}k tokens: at ${kwin}k the chat compacts by itself and restarts from the goal file.
Now, before continuing: update the «Resume» section of $g (where you are, open branch/worktree/PR, next concrete action, what you know that is not written elsewhere, what NOT to redo) and the plan. Then continue the work without stopping."
  elif kf=$(kickoff_of "$sid"); then
    say PostToolUse "Context at ${k}k tokens: at ${kwin}k the chat compacts by itself and /$(skill_of "$kf") restarts from its state file.
Now, before continuing: write the documents of the closed rounds to disk, then update $kf (rounds table, «Unwritten answers», «Deferred questions», «Resume» with the next concrete action). Then continue /$(skill_of "$kf")."
  else
    say PostToolUse "Context at ${k}k tokens: at ${kwin}k the chat compacts by itself. Now, before continuing, write the handoff to $hdir/$sid.md:
chat goal · done (with files, branches, PRs, commits) · in progress · concrete next steps · decisions and why · useful commands · traps and what NOT to redo · open user questions.
Then tell the user in one sentence: «Handoff written: type /clear to restart from it.» and continue what you were doing."
  fi
  ;;
start)
  src=$(jq -r '.source // empty' <<<"$input")
  rm -f "$mark"
  h='' g='' kf=''
  case $src in
  startup) ;;
  compact)
    [ -f "$hdir/$sid.md" ] && h=$hdir/$sid.md
    g=$(goal_of "$sid")
    [ -n "$g" ] || kf=$(kickoff_of "$sid")
    ;;
  clear)
    # new session: the project's newest handoff, written less than 2 hours ago and not yet used
    h=$(find "$hdir" -maxdepth 1 -name '*.md' ! -name '*.used.md' -mmin -120 -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -1 | cut -d' ' -f2-)
    ;;
  *) exit 0 ;;
  esac
  msg="Reply to the user in Italian.
$(telegram_line)"
  if [ -n "$g" ]; then
    skill="the /pilot skill (scripts in $here)"
    ps=$(git -C "$proj" rev-parse --show-toplevel 2>/dev/null)/.claude/skills/pilot/SKILL.md
    [ -f "$ps" ] && skill="the project skill $ps (scripts in the repo's scripts/)"
    msg="$msg
Resume after compaction: the autonomous goal $g is IN_PROGRESS. Reread the file («Resume» section and plan) and $skill, then continue from the first step not done without asking anything."
  elif [ -n "$kf" ]; then
    sk=$(skill_of "$kf")
    msg="$msg
Resume after compaction: the project's /$sk is IN_PROGRESS. Reread the /$sk skill (~/.claude/skills/$sk/SKILL.md) and restart from the first round not done; read only the documents that round needs. State file ($kf):
$(sed '/^## Log/,$d' "$kf" | head -c "$MAX_INJECTED")"
  elif [ "$src" = clear ]; then
    o=$(grep -l '^status: IN_PROGRESS' "$dir"/*.md 2>/dev/null | sort | tail -1)
    [ -n "$o" ] && msg="$msg
There is an IN_PROGRESS goal in the project not bound to this chat: $o. If the user wants to continue it: /pilot resume."
    kf=$(kickoff_of) && msg="$msg
There is an IN_PROGRESS /$(skill_of "$kf") in the project ($kf). If the user wants to continue it: /$(skill_of "$kf") resume."
  fi
  if [ -n "$h" ]; then
    body=$(head -c "$MAX_INJECTED" "$h")
    msg="$msg

Handoff of the previous chat ($h):
$body"
    [ "$src" = clear ] && mv "$h" "${h%.md}.used.md"
  fi
  say SessionStart "$msg"
  ;;
esac
exit 0
