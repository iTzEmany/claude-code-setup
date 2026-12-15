# shellcheck shell=bash
# Shared functions of the pilot routine (pilot.sh and the hooks). Source with ". lib.sh".

# Project state directory containing <cwd>: ~/.claude/pilot/<name>-<hash>.
# Same from every worktree (starts from the git common dir) and lives outside the repo: no .gitignore to maintain.
# PILOT_DIR overrides it (tests). Exception: <repo>/.claude/pilot if it already exists with .sessions/ (below).
pilot_dir() {
  if [ -n "${PILOT_DIR:-}" ]; then
    echo "$PILOT_DIR"
    return
  fi
  local cwd=${1:-${CLAUDE_PROJECT_DIR:-$PWD}} root common
  if common=$(git -C "$cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null); then
    root=$(dirname "$common")
  else
    root=$cwd
  fi
  # project whose state already lives in the repo (<repo>/.claude/pilot with .sessions/): keep using it
  [ -d "$root/.claude/pilot/.sessions" ] && echo "$root/.claude/pilot" && return
  [ -n "${HOME:-}" ] || return 1 # no HOME: no state dir (callers exit)
  echo "${HOME:-}/.claude/pilot/$(basename "$root")-$(printf '%s' "$root" | md5sum | cut -c1-6)"
}

# Project repo root for <cwd> (the main worktree, same logic as pilot_dir).
repo_root() {
  local cwd=${1:-$PWD} common
  if common=$(git -C "$cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null); then dirname "$common"; else echo "$cwd"; fi
}

# Project profile: .claude/pilot.md, falling back to the legacy .claude/obiettivo.md. Prints nothing if neither exists.
profile_file() {
  local r=${1:-$PWD} f
  for f in "$r/.claude/pilot.md" "$r/.claude/obiettivo.md"; do [ -f "$f" ] && echo "$f" && return; done
  return 0
}

# The directory where session <sid> started: stays the same even if Claude enters other directories (or repos).
# CLAUDE_PROJECT_DIR if set, else the first «cwd» of the transcript (given, or found by sid), else <fallback>.
session_project() {
  local sid=$1 tp=${2:-} p
  [ -n "${CLAUDE_PROJECT_DIR:-}" ] && echo "$CLAUDE_PROJECT_DIR" && return
  [ -f "$tp" ] || tp=$(ls "${HOME:-}"/.claude/projects/*/"$sid".jsonl 2>/dev/null | head -1)
  p=$(head -c 50000 "$tp" 2>/dev/null | grep -o '"cwd":"[^"]*"' | head -1 | sed 's/^"cwd":"//; s/"$//')
  [ -d "$p" ] && echo "$p" || echo "${3:-$PWD}"
}

status_of() { sed -n 's/^status: *//p' "$1" 2>/dev/null | head -1; }

# proc_alive <pid> <start>: a live `claude` process with that start time (field 20 after «(comm) »; pid reuse = other start).
proc_alive() {
  local proc=${PILOT_PROC:-/proc}
  [ "$(cat "$proc/$1/comm" 2>/dev/null)" = claude ] && [ "$(sed 's/.*) //' "$proc/$1/stat" 2>/dev/null | cut -d' ' -f20)" = "$2" ]
}

# The claude process that launched us, as «proc-<pid>-<start>». Binds the goal even after a /clear: from then on
# CLAUDE_CODE_SESSION_ID (Bash) and the hook's session_id differ, the process does not.
process_key() {
  local p=$PPID s proc=${PILOT_PROC:-/proc}
  while [ "${p:-0}" -gt 1 ]; do
    s=$(sed 's/.*) //' "$proc/$p/stat" 2>/dev/null) || return 1 # after «(comm) »: state ppid … start is field 20
    [ "$(cat "$proc/$p/comm" 2>/dev/null)" = claude ] && echo "proc-$p-$(cut -d' ' -f20 <<<"$s")" && return
    p=$(cut -d' ' -f2 <<<"$s")
  done
  return 1
}
