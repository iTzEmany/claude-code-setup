#!/usr/bin/env bash
# Global Stop hook (~/.claude/settings.json). While this session's autonomous goal is IN_PROGRESS it sends Claude back to work.
# It lets Claude stop when:
#   - the project has its own pilot-stop hook (project version of the skill: it decides, retries are not counted twice);
#   - the session has no goal (pilot.sh new|resume binds it), or it is DONE, BLOCKED, CANCELLED or PAUSED (only IN_PROGRESS is sent back to work);
#   - a «## Questions» section exists and holds an item (a line that is not blank, not a comment, not a checked "- [x]"): the
#     session asked the user something and waits, which is the right way to stop (no retry counted). «Your turn» does not count;
#   - there are background jobs (stopping is the right way to wait for them: the completion notice wakes Claude);
#   - the safety cap hit: 5 retries in a row with no change to the goal file, or 30 in total. Then it sets the goal to
#     PAUSED and tells the user: an endless retry would be the loop this hook must avoid.
# A script error never blocks anything (exit 0 with no output).
set -uo pipefail

MAX_IN_ROW=${PILOT_MAX_IN_ROW:-5}
MAX_TOTAL=${PILOT_MAX_TOTAL:-30}
here=$(dirname "$(readlink -f "$0")")
. "$here/lib.sh" 2>/dev/null || exit 0

input=$(cat)
sid=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null) || exit 0
[ -n "$sid" ] || exit 0
cwd=$(jq -r '.cwd // empty' <<<"$input" 2>/dev/null)
proj=$(session_project "$sid" "$(jq -r '.transcript_path // empty' <<<"$input" 2>/dev/null)" "${cwd:-$PWD}")
{ [ -f "$proj/.claude/hooks/pilot-stop.sh" ] || [ -f "$proj/.claude/hooks/obiettivo-stop.sh" ]; } && exit 0

dir=$(pilot_dir "$proj") || exit 0
link=$dir/.sessions/$sid
# after a /clear the session_id here is the old one: fall back to the process link (process_key in lib.sh)
[ -f "$link" ] || { pk=$(process_key) && link=$dir/.sessions/$pk; } || exit 0
[ -f "$link" ] || exit 0
goal=$(cat "$link")
[ -f "$goal" ] || {
  rm -f "$link" "$link.n"
  exit 0
}

case $(status_of "$goal") in
IN_PROGRESS*) ;;
DONE* | BLOCKED* | CANCELLED*)
  rm -f "$link" "$link.n"
  exit 0
  ;;
*) exit 0 ;; # PAUSED or anything else: not sent back to work
esac

# background jobs running: Claude waits for their notice, do not send it back to work (nor count it)
bg=$(jq -r '(.background_tasks // []) | if type == "array" then length elif type == "object" then (keys | length) else 0 end' <<<"$input" 2>/dev/null)
[ "${bg:-0}" -gt 0 ] 2>/dev/null && exit 0

# the session is waiting for the user: let it stop
yt=$(sed -n '/^## Questions/,/^## /{/^## /d; /^[[:space:]]*$/d; /^<!--/d; /^- \[[xX]\]/d; p}' "$goal" | head -1)
[ -n "$yt" ] && exit 0

mtime=$(stat -c %Y "$goal")
[ -f "$link.n" ] && read -r tot cons last <"$link.n"
tot=${tot:-0}
cons=${cons:-0}
last=${last:-0}
[ "$mtime" != "$last" ] && cons=0
tot=$((tot + 1))
cons=$((cons + 1))
echo "$tot $cons $mtime" >"$link.n"

pl=$here/pilot.sh
if [ "$cons" -gt "$MAX_IN_ROW" ] || [ "$tot" -gt "$MAX_TOTAL" ]; then
  why="Stop hook cap: $cons retries in a row with no progress in the file, $tot in total"
  sed -i "s/^status: .*/status: PAUSED — $why/" "$goal"
  printf -- '- %s %s\n' "$(date '+%m-%d %H:%M')" "automatic PAUSE ($why)" >>"$goal"
  rm -f "$link.n"
  jq -nc --arg m "Goal set to PAUSED ($why). File: $goal. To restart: /pilot resume" '{systemMessage: $m}'
  exit 0
fi

# the first unfinished step of the plan, to say where to restart
next=$(sed -n '/^## Plan/,/^## /{/^| *[0-9]/p}' "$goal" | grep -iE '\| *(in progress|todo) *\|' | head -1 | awk -F'|' '{for (i = 2; i <= 3; i++) gsub(/^ +| +$/, "", $i); print $2 ($3 != "" ? " " $3 : "")}' | cut -c1-200)
reason="Autonomous goal still IN_PROGRESS (retry $tot/$MAX_TOTAL). File: $goal.
Do not stop while steps remain: reread the file (section «Resume»), restart from ${next:+step }${next:-the first step not done} and update the file (plan, Resume, log) at every step.
If you must wait for a long job, launch it with run_in_background and then stop: the notice wakes you.
If you have questions that need the user's answers: write them in «Questions» ($pl section Questions -) and you may stop there: the hook lets you through while it is non-empty. Everything else (including «Your turn» items) goes on with the other steps. If everything else is done: $pl close DONE \"<summary>\".
If you are truly blocked on everything: $pl close BLOCKED \"<reason>\"."
jq -nc --arg r "$reason" '{decision: "block", reason: $r}'
exit 0
