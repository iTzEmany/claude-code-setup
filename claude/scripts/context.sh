#!/usr/bin/env bash
# Global context hook (~/.claude/settings.json): near the auto-compact window the chat restarts from a written handoff, not from zero.
#   context.sh post    PostToolUse: when the main chat's context passes (window - 50k) asks for the handoff, and again every
#                      +50k (the marker stores the last level warned). The window is the one of the model in use:
#                      modelSettings[<model>].autoCompactWindow, else autoCompactWindow, else 400000.
#   context.sh precompact  PreCompact: prints compaction instructions (K-18: always exit 0, never a block decision) and writes a mechanical
#                      handoff/<sid>.md to <sid>.mechanical.md, never over the model's <sid>.md (R-45, D-84).
#   context.sh end     SessionEnd: removes this session's detective marker and the heavy-queue tickets of its own watch.sh (R-46, D-97).
#   context.sh start   SessionStart startup|compact|clear: always says «reply in Italian», the Telegram status and the health.sh line (if any); after
#                      compact|clear it also puts back the handoff and the IN_PROGRESS goal.
# Handoffs live in <project state dir>/handoff/<session>.md (lib.sh). An error never blocks anything.
# Env: CLAUDE_CODE_AUTO_COMPACT_WINDOW (e.g. «300k») overrides the window; CONTEXT_WARN the first threshold; CONTEXT_STEP the re-warn step.
set -uo pipefail

STEP=${CONTEXT_STEP:-50000}
MAX_INJECTED=${CONTEXT_MAX_CHAR:-9000} # below the inline output limit of hooks
here=$(dirname "$(readlink -f "$0")")
hl='' # health line (health.sh, R-48): first, before anything that needs jq; without jq (R-49) it goes out as plain stdout
if [ "${1:-}" = start ]; then
  hl=$(bash "$here/health.sh" 2>/dev/null)
  command -v jq >/dev/null 2>&1 || { [ -z "$hl" ] || echo "$hl"; exit 0; }
fi
if [ "${1:-}" = precompact ]; then # printed first: whatever fails afterwards, the instructions are out (stdout of exit 0 = instructions, < 10,000 chars)
  cat <<'EOT'
Compaction summary must keep: the path of the open goal file or /kickoff|/refactor state file (and that it must be reread first); the decisions taken this session and why; questions still pending for the user; the next concrete action; open PRs, branches, worktrees and background jobs (ids, logs); what NOT to redo.
EOT
fi
. "$here/lib.sh" 2>/dev/null || exit 0

input=$(cat)
sid=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null) || exit 0
[[ $sid =~ ^[A-Za-z0-9_-]+$ ]] || exit 0 # the id builds file paths: no «..», «/» or newline
cwd=$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null)
tp=$(jq -r '.transcript_path // empty' <<<"$input")
proj=$(session_project "$sid" "$tp" "${cwd:-$PWD}")
dir=$(pilot_dir "$proj") || exit 0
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
  l=$("${HOME:-}/.local/bin/telegram-router" status --line 2>/dev/null) && [ -n "$l" ] && { echo "$l"; return; } # telegram-router
  local p=$PPID
  while [ "${p:-0}" -gt 1 ]; do
    tr '\0' ' ' <"/proc/$p/cmdline" 2>/dev/null | grep -q -- '--channels' && { echo "📡 Telegram: attivo"; return; }
    p=$(sed 's/.*) //' "/proc/$p/stat" 2>/dev/null | cut -d' ' -f2)
  done
  echo "📡 Telegram: non collegato (session started without ctg)"
}

case ${1:-} in
precompact)
  trig=$(jq -r '.trigger // "?"' <<<"$input" 2>/dev/null)
  # never the model's <sid>.md (whatever its age): ours is <sid>.mechanical.md and start puts back both
  um=''
  [ -f "$tp" ] && um=$(tail -c 2000000 "$tp" | timeout 3 jq -Rrn '[inputs | fromjson? | (.message.content) as $c | select(.type == "user" and (.isMeta | not))
    | (if ($c | type) == "string" then $c elif ($c | type) == "array" then ([$c[] | select(type == "object" and .type == "text") | .text] | join("\n")) else "" end)
    | select(. != "" and (test("^\\s*<(task-notification|command-|local-command)") | not))] | last // empty' 2>/dev/null)
  um=${um:0:1500}
  gl=$(goal_of "$sid") || gl=''
  if [ -n "$gl" ]; then ol="Open goal file (reread it): $gl"
  elif kf=$(kickoff_of "$sid"); then ol="Open /$(skill_of "$kf") state file (reread it): $kf"
  else ol="No open goal or kickoff/refactor file."; fi
  gc=${cwd:-$PWD}
  txt="# Mechanical handoff (PreCompact $trig, $(date -u +%Y-%m-%dT%H:%M:%SZ))

$ol

Branch: $(GIT_OPTIONAL_LOCKS=0 timeout 3 git -C "$gc" branch --show-current 2>/dev/null)
git status (first 20 lines):
$(GIT_OPTIONAL_LOCKS=0 timeout 3 git -C "$gc" status --short 2>/dev/null | head -20)

Last typed user message:
$um"
  f=$hdir/$sid.mechanical.md
  (
    umask 077
    mkdir -p -m 700 "$hdir" 2>/dev/null
    printf '%s\n' "${txt:0:4000}" >"$f.tmp" 2>/dev/null && mv -f "$f.tmp" "$f" 2>/dev/null
    rm -f "$f.tmp" 2>/dev/null
  ) 2>/dev/null
  ;;
end)
  case $(jq -r '.reason // empty' <<<"$input" 2>/dev/null) in
  logout | prompt_input_exit | other) ;;
  *) exit 0 ;; # clear/resume: the claude process lives on, its marker and queue waiters stay
  esac
  rm -f "${DETECTIVE_MARK_DIR:-/tmp/claude-$(id -u)/detective}/$sid"
  # tickets carry only the pid of watch.sh: remove those whose watch.sh descends from this claude process; none when claude is not found
  key=$(process_key) && cpid=${key#proc-} && cpid=${cpid%%-*} || exit 0
  for t in "${XDG_RUNTIME_DIR:-/tmp}"/claude-heavy.queue/*; do
    [ -e "$t" ] || continue
    p=${t##*-}
    for _ in $(seq 40); do
      [[ $p =~ ^[0-9]+$ ]] && [ "$p" -gt 1 ] || break
      [ "$p" = "$cpid" ] && { rm -f "$t"; break; }
      p=$(sed 's/.*) //' "${PILOT_PROC:-/proc}/$p/stat" 2>/dev/null | cut -d' ' -f2)
    done
  done
  ;;
post)
  [ -z "$(jq -r '.agent_id // empty' <<<"$input")" ] || exit 0 # main chat only, not subagents
  [ -f "$tp" ] || exit 0
  last=$(tail -c 400000 "$tp" | grep '"type":"assistant"' | grep -v '"isSidechain":true' | tail -1)
  # context = input + cache of the last answer of the main chain
  tok=$(jq -r '.message.usage | (.input_tokens // 0) + (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0)' <<<"$last" 2>/dev/null)
  model=$(jq -r '.message.model // empty' <<<"$last" 2>/dev/null)
  win=${CLAUDE_CODE_AUTO_COMPACT_WINDOW:-}
  case $win in *[kK]) win=$((${win%[kK]} * 1000)) ;; *[mM]) win=$((${win%[mM]} * 1000000)) ;; esac
  [[ $win =~ ^[0-9]+$ ]] || win=$(jq -r --arg m "$model" '.modelSettings[$m].autoCompactWindow // .autoCompactWindow // empty' "${HOME:-}/.claude/settings.json" 2>/dev/null)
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
  h='' g='' kf='' hm=''
  case $src in
  startup) ;;
  compact)
    [ -f "$hdir/$sid.md" ] && h=$hdir/$sid.md
    [ -f "$hdir/$sid.mechanical.md" ] && hm=$hdir/$sid.mechanical.md
    g=$(goal_of "$sid")
    [ -n "$g" ] || kf=$(kickoff_of "$sid")
    ;;
  clear)
    # new session: the project's newest handoff, written less than 2 hours ago and not yet used
    h=$(find "$hdir" -maxdepth 1 -name '*.md' ! -name '*.used.md' ! -name '*.mechanical.md' -mmin -120 -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -1 | cut -d' ' -f2-)
    ;;
  *) exit 0 ;;
  esac
  msg="Reply to the user in Italian.
$(telegram_line)${hl:+
$hl}"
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
  if [ -n "$hm" ]; then
    msg="$msg

Mechanical handoff written at the compaction ($hm):
$(head -c "$MAX_INJECTED" "$hm")"
  fi
  say SessionStart "$msg"
  ;;
esac
exit 0
