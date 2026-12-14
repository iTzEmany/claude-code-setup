#!/usr/bin/env bash
# Tokens spent by a goal, by model, by agent and by step (tokens only, no money: prices are not certain).
# Reads transcripts ~/.claude/projects/*/<sid>.jsonl and the subagent ones (<sid>/subagents/agent-*.jsonl, with their
# .meta.json: agentType, description, model). Sessions are those on the "sessions:" line of the FILE (written by pilot.sh).
#
# Usage:
#   costs.sh [FILE] [--from "YYYY-MM-DD HH:MM"] [--to "YYYY-MM-DD HH:MM"] [--sessions "<sid> ..."]
#     FILE defaults to the one bound to the current session. --from/--to (local time) restrict everything to a window.
#     Steps come from the "step N done" lines of the log: window = from the previous line to the step line.
#     Legacy goal files ("sessioni:", "inizio:", "## Registro", "passo N fatto") are read too.
# A reply shows up on several lines with the same message.id: the last one (the complete one) counts.
die() {
  echo "costs: $*" >&2
  exit 1
}

here=$(dirname "$(readlink -f "$0")")
f='' da='' a='' sess=''
while [ $# -gt 0 ]; do
  case $1 in
  --from) da=${2:-}; shift ;;
  --to) a=${2:-}; shift ;;
  --sessions) sess=${2:-}; shift ;;
  -*) sed -n '2,11p' "$0" >&2; exit 2 ;;
  *) f=$1 ;;
  esac
  shift
done
[ ${#a} -eq 10 ] && a="$a 23:59" # --to with a bare date includes that whole day
[ -n "$f" ] || f=$("$here/pilot.sh" file 2>/dev/null) || f=''
[ -f "$f" ] || [ -n "$sess" ] || die "no goal: pass FILE or --sessions"
[ -z "$f" ] || [ -f "$f" ] || die "cannot find $f"
[ -z "$f" ] || sess="$sess $(sed -n -E 's/^(sessions|sessioni): *//p' "$f" | head -1)"

# one jq pass per file: only the rows with usage, already slimmed down
rows=$(
  for sid in $sess; do
    for t in "$HOME"/.claude/projects/*/"$sid".jsonl; do
      [ -f "$t" ] || continue
      jq -c 'select(.message.usage and .message.id)|{w:"main chat",d:"",m:.message.model,t:.timestamp,id:.message.id,u:.message.usage}' "$t" 2>/dev/null
      for j in "${t%.jsonl}"/subagents/agent-*.jsonl; do
        [ -f "$j" ] || continue
        meta=$(jq -c '{w:(.agentType // "subagent"),d:(.description // "")}' "${j%.jsonl}.meta.json" 2>/dev/null || echo '{}')
        jq -c --argjson meta "$meta" 'select(.message.usage and .message.id)|{w:($meta.w // "subagent"),d:($meta.d // ""),m:.message.model,t:.timestamp,id:.message.id,u:.message.usage}' "$j" 2>/dev/null
      done
    done
  done
)
[ -n "$rows" ] || die "no transcript found for: $sess"

# steps: lines "- MM-DD HH:MM ... step N done ..." of the log, year from "started:"
steps='[]'
if [ -n "$f" ]; then
  y=$(sed -n 's/^\(started\|start\|inizio\): \([0-9]*\)-.*/\2/p' "$f" | head -1)
  m=$(sed -n 's/^\(started\|start\|inizio\): [0-9]*-\([0-9]*\)-.*/\2/p' "$f" | head -1)
  steps=$(sed -n -E '/^## (Log|Registro)/,$p' "$f" | grep -E '^- [0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2} ' | jq -R -s --arg y "${y:-$(date +%Y)}" --arg m "${m:-01}" '
    [split("\n")[]|select(length>0)|{t:((if .[2:4] < $m then $y|tonumber+1|tostring else $y end)+"-"+.[2:13]),x:.[14:]}] | [range(0;length) as $i
      | select(.[$i].x|test("(step|passo) [0-9]+ (done|fatto)"))
      | {n:(.[$i].x|capture("(step|passo) (?<n>[0-9]+) (done|fatto)").n|tonumber), da:(if $i>0 then .[$i-1].t else "0" end), a:.[$i].t}]')
fi

jq -s -r --argjson steps "$steps" --arg da "$da" --arg a "${a:-9}" '
  def h: if . >= 1e6 then "\(. / 1e5 | round / 10)M" elif . >= 1e3 then "\(. / 1e3 | round)k" else "\(.)" end;
  def tot: .i + .o + .c + .r;
  def sum: {i:(map(.i)|add // 0), o:(map(.o)|add // 0), c:(map(.c)|add // 0), r:(map(.r)|add // 0)};
  def nums: "\(.i|h) | \(.o|h) | \(.c|h) | \(.r|h) | \(tot|h)";
  def tab($head): "| \($head | join(" | ")) | input | output | cache write | cache read | total |\n|" + ($head | map("--|") | join("")) + "--:|--:|--:|--:|--:|\n";
  # one row per message.id (the last), local time to the minute, window only
  [group_by(.id)[] | last
   | {who:.w, d, m:(.m|sub("^claude-";"")), i:(.u.input_tokens // 0), o:(.u.output_tokens // 0),
      c:(.u.cache_creation_input_tokens // 0), r:(.u.cache_read_input_tokens // 0),
      t:(.t|sub("\\.[0-9]+Z$";"Z")|fromdate|localtime|strftime("%F %H:%M"))}
   | select(.t >= $da and .t <= $a)] as $r
  | if ($r|length) == 0 then "No tokens in the window." else
    "### Tokens by model\n\n" + tab(["model"])
    + ($r | group_by(.m) | map({m:.[0].m} + sum) | sort_by(-tot) | map("| \(.m) | \(nums) |") | join("\n"))
    + "\n| **total** | \($r|sum|nums) |"
    + "\n\n### Tokens by agent\n\n" + tab(["agent","model","task"])
    + ($r | group_by([.who,.d,.m]) | map({who:.[0].who,d:.[0].d,m:.[0].m} + sum) | sort_by(-tot)
        | map("| \(.who) | \(.m) | \(.d) | \(nums) |") | join("\n"))
    + (if ($steps|length) == 0 then "" else "\n\n### Tokens by step\n\n" + tab(["step","window"])
       + ($steps | map(. as $s | "| \($s.n) | \($s.da[5:]) - \($s.a[5:]) | \([$r[]|select(.t > $s.da and .t <= $s.a)]|sum|nums) |") | join("\n")) end)
    end' <<<"$rows" || die "calculation error"
