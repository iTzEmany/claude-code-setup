#!/usr/bin/env bash
# Setup health: prints ONE line `⚠ setup: <problem> · <problem> → <fix> ; <fix>` when something is wrong, nothing when healthy.
# Always exit 0, never blocks (called by context.sh start at every SessionStart). Plain bash + coreutils: works without jq; python3 is required (hook check).
# Add a check = one function `chk_<name>` that calls `add "<problem>" "<fix command>"`, then list it in CHECKS.
# Env: CLAUDE_DIR (default ~/.claude), PATH.
CLAUDE_DIR=${CLAUDE_DIR:-${HOME:-}/.claude}
export CLAUDE_DIR
problems=() fixes=()
add() { problems+=("$1"); case " ${fixes[*]} " in *" $2 "*) ;; *) fixes+=("$2") ;; esac; }

repo=''
if [ -L "$CLAUDE_DIR/CLAUDE.md" ]; then
  r=$(dirname "$(dirname "$(readlink -f "$CLAUDE_DIR/CLAUDE.md")")")
  [ -x "$r/install.sh" ] && repo=$r
fi

# py <python args...>: runs python3 -I, stdout in $PYOUT (no subshell); non-zero on a crash, so the check returns 1 and the runner reports it
py() { PYOUT=$(python3 -I "$@" 2>/dev/null); }

chk_jq() { command -v jq >/dev/null 2>&1 || add "jq missing" "sudo apt install jq"; }

chk_install() { # one source of truth for the managed paths: install.sh --check --quiet
  [ -n "$repo" ] || return 0
  local out n nl R
  R=$(printf %q "$repo")
  out=$("$repo/install.sh" --check --quiet 2>/dev/null) || true
  n=$(grep -c '^missing ' <<<"$out")
  [ "$n" -gt 0 ] && add "$n links missing" "$R/install.sh"
  nl=$(sed -n 's/^notlink //p' <<<"$out" | while read -r p; do printf '%q ' "$CLAUDE_DIR/$p"; done)
  [ -n "$nl" ] && add "$(grep -c '^notlink ' <<<"$out") managed paths are real files" "move ${nl% } aside, then $R/install.sh" # install.sh refuses to overwrite them
  grep -qx settings <<<"$out" && add "settings differ" "$R/install.sh settings diff, then settings pull or push"
  return 0
}

# Prints "<x|f>\t<path>" per hook: x = must be executable (or on PATH), f = script behind an interpreter must exist.
# Skips what it cannot judge (unknown $VAR, relative script, non-string command): no alarm.
HOOKS_PY='import json,os,re,shlex,sys
h=os.environ.get("HOME",""); INT={"bash","sh","python3","python","node"}
def ex(x):
    x=x.replace("${HOME}",h).replace("$HOME",h)
    return h+x[1:] if x=="~" or x.startswith("~/") else x
for l in json.load(open(sys.argv[1])).get("hooks",{}).values():
  for g in l:
    for k in g.get("hooks",[]):
      c=k.get("command")
      if not isinstance(c,str): continue
      try: w=shlex.split(c)
      except ValueError: continue
      while w and re.match(r"[A-Za-z_]\w*=",w[0]): w.pop(0)
      if not w: continue
      p=ex(w[0])
      if "$" in p: continue
      if os.path.basename(p) in INT and len(w)>1 and not w[1].startswith("-"):
        a=ex(w[1])
        if "$" in a or not a.startswith("/"): continue
        print("f\t"+a); continue
      print("x\t"+p)'

chk_hooks() { # every hook command of the live settings.json resolves to an executable
  local f=$CLAUDE_DIR/settings.json lines k w
  [ -f "$f" ] || return 0
  py -c "$HOOKS_PY" "$f" || return 1; lines=$PYOUT
  while IFS=$'\t' read -r k w; do
    [ -n "$w" ] || continue
    case $k$w in x*/*) [ -x "$w" ] ;; f*) [ -f "$w" ] ;; *) command -v "$w" >/dev/null 2>&1 ;; esac ||
      add "hook not found: ${w##*/}" "fix the hook path in ~/.claude/settings.json (see: ${repo:+$(printf %q "$repo")/}install.sh settings diff)"
  done <<<"$lines"
  return 0
}

# Stale markers (R-63, K-20): pid liveness plus process start time (pid reuse) decide; env as the scripts use (PILOT_PROC = /proc root).
. "$(dirname "$(readlink -f "$0")")/lib.sh" 2>/dev/null || true
proc=${PILOT_PROC:-/proc}

chk_markers() {
  local m pid st c t e
  declare -F proc_alive >/dev/null || return 1 # lib.sh did not load: delete nothing; the runner reports it
  for m in "${DETECTIVE_MARK_DIR:-/tmp/claude-$(id -u)/detective}"/*; do # owner key «proc-<pid>-<start>»; none or malformed: left to the guard's idle timeout
    [ -f "$m" ] || continue
    c=$(head -1 "$m"); [[ $c =~ ^owner\ proc-([0-9]+)-([0-9]+)$ ]] || continue
    pid=${BASH_REMATCH[1]} st=${BASH_REMATCH[2]}
    # compare-and-delete: skip if rewritten meanwhile (not atomic: a rewrite between the re-read and rm is lost; acceptable)
    proc_alive "$pid" "$st" || { [ "$(head -1 "$m")" = "$c" ] && rm -f "$m"; }
  done
  for t in "${XDG_RUNTIME_DIR:-/tmp}/claude-devices"/*.holder; do # never touched: the phone may need a restore first
    [ -f "$t" ] || continue
    read -r pid _ <"$t"; [ -d "$proc/${pid:-x}" ] && continue
    e=${t##*/}; e=${e%.holder}
    add "phone $e locked by a dead session" "~/.claude/scripts/device.sh restore $e ; ~/.claude/scripts/device.sh release $e"
  done
}

chk_rules() { # rule-metrics ledger rows whose interval expired (bin/remeasure.py is the one source of "due")
  [ -n "$repo" ] && [ -f "$repo/docs/rule-metrics.md" ] && [ -f "$repo/bin/remeasure.py" ] || return 0
  local n
  py "$repo/bin/remeasure.py" --due-count || return 1; n=$PYOUT
  [ "${n:-0}" -gt 0 ] && add "$n rule measures due" "python3 -I $(printf %q "$repo")/bin/remeasure.py"
  return 0
}

EVALS_PY='import json,os,sys,time
f=sys.argv[1]; d=json.load(open(f)); age=int((time.time()-os.path.getmtime(f))//86400)
if age>10: print("A%d"%age)
if not isinstance(d,dict): sys.exit()
if d.get("error"): print("E"+str(d["error"]))
n=[str(c.get("name")) for c in d.get("cases",[]) if isinstance(c,dict) and not c.get("passed") and not c.get("skipped")]
if n: print("F"+",".join(n))
k=sum(1 for c in d.get("cases",[]) if isinstance(c,dict) and c.get("skipped"))
if k: print("S%d"%k)'

chk_units() { # unit files are symlinks into the repo: a pull that changes them needs a daemon-reload
  local timer=${SYSTEMD_USER_DIR:-${XDG_CONFIG_HOME:-${HOME:-}/.config}/systemd/user}/timers.target.wants/claude-evals.timer sc=${SYSTEMCTL:-systemctl}
  [ -e "$timer" ] && command -v "$sc" >/dev/null 2>&1 || return 0
  case $(timeout 2 "$sc" --user show claude-evals.service claude-evals.timer -p NeedDaemonReload --value 2>/dev/null) in
    *yes*) add "evals unit changed on disk" "systemctl --user daemon-reload" ;;
  esac
  return 0
}

chk_evals() { # last weekly behaviour-eval run (R-44): failed cases, an error result, budget skips, or no run for 10+ days
  local f=$CLAUDE_DIR/state/evals/last.json l timer
  [ -f "$f" ] && command -v python3 >/dev/null 2>&1 || return 0
  timer=${SYSTEMD_USER_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user}/timers.target.wants/claude-evals.timer # enable link = timer wanted; `disable` removes it (no systemctl call at startup)
  py -c "$EVALS_PY" "$f" || return 1
  while read -r l; do
    case $l in
      A*) [ -e "$timer" ] && add "behaviour evals not run for ${l#A} days" "systemctl --user start claude-evals.service" ;;
      S*) [ -e "$timer" ] && add "${l#S} eval cases skipped (budget)" "python3 -I ~/.claude/scripts/evals.py --budget 3.6 (~1.5 USD)" ;;
      E*) add "behaviour evals error (${l#E})" "python3 -I ~/.claude/scripts/evals.py (~1.5 USD)" ;;
      F*) add "behaviour evals failed (${l#F})" "python3 -I ~/.claude/scripts/evals.py (~1.5 USD)" ;;
    esac
  done <<<"$PYOUT"
  return 0
}

CHECKS=(chk_jq chk_install chk_hooks chk_markers chk_rules chk_evals chk_units)
for c in "${CHECKS[@]}"; do "$c" 2>/dev/null || add "health check ${c#chk_} failed" "bash -x $(printf %q "$0")"; done

if [ "${#problems[@]}" -gt 0 ]; then
  p=$(printf '%s · ' "${problems[@]}"); f=$(printf '%s ; ' "${fixes[@]}")
  echo "⚠ setup: ${p% · } → ${f% ; }"
fi
exit 0
