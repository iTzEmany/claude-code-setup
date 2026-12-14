#!/usr/bin/env bash
# SubagentStop hook: block the stop once when the final report exceeds 40 lines (asks for <= 25).
# Final report = last_assistant_message, else the last SubagentHandback `message` / last text in agent_transcript_path.
# stop_hook_active true or any error: allow (fail open).
set -uo pipefail
in=$(cat) || exit 0
[ "$(jq -r '.stop_hook_active // false' <<<"$in" 2>/dev/null)" = true ] && exit 0
msg=$(jq -r '.last_assistant_message // empty' <<<"$in" 2>/dev/null)
tp=$(jq -r '.agent_transcript_path // empty' <<<"$in" 2>/dev/null)
if [ -n "$tp" ] && [ -f "$tp" ]; then
  t=$(jq -rs '[.[] | select(.type=="assistant") | .message.content[]? |
      if .type=="tool_use" and .name=="SubagentHandback" then .input.message
      elif .type=="text" then .text else empty end] | last // empty' "$tp" 2>/dev/null)
  [ -n "$t" ] && msg=$t
fi
[ -n "$msg" ] || exit 0
n=$(printf '%s\n' "$msg" | wc -l)
[ "$n" -gt 40 ] || exit 0
jq -n --arg r "Your final report has $n lines. Resend it in at most 25 lines; put details in a file under your report path or the scratchpad and cite the path." '{decision:"block",reason:$r}'
