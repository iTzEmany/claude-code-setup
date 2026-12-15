#!/usr/bin/env bash
# PreToolUse hook (matcher Agent): cost guard. Deny an Agent launch that would run on the parent's Opus
# (no `model` passed and the agent definition has none / inherit / opus), and `model: opus` for implementer
# unless the prompt has the marker "OPUS-OK: <reason>". Unknown types, any parse error: allow (fail open).
set -uo pipefail
. "$(dirname "$(readlink -f "$0")")/../scripts/deny-count.sh" 2>/dev/null || deny_count() { :; }
in=$(cat) || exit 0
type=$(jq -r '.tool_input.subagent_type // empty' <<<"$in" 2>/dev/null) || exit 0
model=$(jq -r '.tool_input.model // empty' <<<"$in" 2>/dev/null) || exit 0
prompt=$(jq -r '.tool_input.prompt // empty' <<<"$in" 2>/dev/null) || exit 0
C="${CLAUDE_DIR:-${HOME:-}/.claude}"
deny() {
  deny_count agent-model-guard "$2"
  jq -n --arg r "$1" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}
hint="Pass model explicitly: haiku for no-judgement work, sonnet otherwise, opus only for architecture/auth/crypto/persisted-data migrations."
if [ "$type" = implementer ] && [ "$model" = opus ] && ! grep -qE 'OPUS-OK: *[^ ]' <<<"$prompt"; then
  deny "implementer on opus is blocked (cost). Use model sonnet, or add 'OPUS-OK: <reason>' to the prompt for crypto/data-loss fixes." opus-implementer
fi
[ -z "$model" ] || exit 0
case "$type" in
  ""|Explore|general-purpose|Plan|claude) deny "No model passed: this agent would run on the parent's Opus. $hint" no-model ;;
esac
f=""
if [[ "$type" == *:* ]]; then
  for p in "$C"/plugins/cache/*/*/*/agents/"${type#*:}".md; do [ -f "$p" ] && { f=$p; break; }; done
else
  [ -f "$C/agents/$type.md" ] && f="$C/agents/$type.md"
fi
[ -n "$f" ] || exit 0
m=$(awk '/^---[ \t]*$/ { if (++n == 2) exit; next } n == 1 && /^model:/ { sub(/^model:[ \t]*/, ""); gsub(/["\x27 \t\r]/, ""); print; exit }' "$f")
case "$m" in
  ""|inherit|opus) deny "Agent '$type' has model '${m:-none}' in its definition, so it would run on Opus. $hint" inherits-opus ;;
esac
exit 0
