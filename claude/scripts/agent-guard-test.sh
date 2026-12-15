#!/usr/bin/env bash
# Self-test for hooks/agent-model-guard.sh and hooks/handback-length.sh.
set -u
d=$(dirname "$(readlink -f "$0")")/../hooks; fail=0
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
# fake ~/.claude: the repo's agents plus one plugin agent without a model (CI has no plugin cache)
export CLAUDE_DIR=$tmp/claude
export GUARD_DENY_FILE=$tmp/state/d.tsv
chk() { # chk <rule|none> <token> ; reads $GUARD_DENY_FILE then empties it
  local n; n=$(wc -l <"$GUARD_DENY_FILE" 2>/dev/null || echo 0)
  if [ "$1" = none ]; then [ "$n" -eq 0 ] || { echo "FAIL: allowed call counted ($1)"; fail=1; }
  else [ "$n" -eq 1 ] && [ "$(awk -F'\t' 'NF==3 && $1 ~ /^[0-9-]+$/ {print $3}' "$GUARD_DENY_FILE")" = "$1" ] || { echo "FAIL: counter for $1: $(cat "$GUARD_DENY_FILE")"; fail=1; }
    ! grep -q "$2" "$GUARD_DENY_FILE" || { echo "FAIL: command text in counter file"; fail=1; }; fi
  : >"$GUARD_DENY_FILE"
}
mkdir -p "$tmp/state"; : >"$GUARD_DENY_FILE"
mkdir -p "$CLAUDE_DIR/plugins/cache/m/pr-review-toolkit/1/agents"
ln -s "$(dirname "$(readlink -f "$0")")/../agents" "$CLAUDE_DIR/agents"
printf -- '---\nname: code-reviewer\n---\n' >"$CLAUDE_DIR/plugins/cache/m/pr-review-toolkit/1/agents/code-reviewer.md"
a() { # a deny|ok <type> <model> <prompt>
  out=$(jq -n --arg t "$2" --arg m "$3" --arg p "${4:-}" '{tool_input:({subagent_type:$t,prompt:$p}+(if $m=="" then {} else {model:$m} end))}' | "$d/agent-model-guard.sh")
  if [ "$1" = deny ]; then [ -n "$out" ] || { echo "FAIL (should deny): $2 '$3' ${4:-}"; fail=1; }
  else [ -z "$out" ] || { echo "FAIL (should allow): $2 '$3' ${4:-}"; fail=1; }; fi
}
a ok implementer "" ""; a ok implementer sonnet; a deny implementer opus "fix it"; a ok implementer opus "OPUS-OK: crypto fix"
a deny implementer opus "OPUS-OK:"; a ok implementer "" "" ; a deny Explore ""; a ok Explore haiku; a deny general-purpose ""
a deny pr-review-toolkit:code-reviewer ""; a ok pr-review-toolkit:code-reviewer sonnet; a ok reviewer ""; a ok no-such-type ""
a deny "" ""
: >"$GUARD_DENY_FILE"
a deny implementer opus "SECRETTOKEN"; chk opus-implementer SECRETTOKEN
a deny Explore "" "SECRETTOKEN"; chk no-model SECRETTOKEN
a deny pr-review-toolkit:code-reviewer "" "SECRETTOKEN"; chk inherits-opus SECRETTOKEN
a ok implementer sonnet "SECRETTOKEN"; chk none x
out=$(jq -n '{tool_input:{subagent_type:"Explore",prompt:"x"}}' | env -u HOME -u CLAUDE_DIR -u GUARD_DENY_FILE "$d/agent-model-guard.sh"); rc=$?; { [ $rc -eq 0 ] && [ -n "$out" ]; } || { echo "FAIL: no HOME must still deny (rc=$rc)"; fail=1; }
[ -z "$(echo 'not json' | "$d/agent-model-guard.sh")" ] || { echo "FAIL: parse error must allow"; fail=1; }
h() { # h deny|ok <lines> [extra json]
  seq "$2" | jq -Rs --arg x "${3:-false}" '{stop_hook_active:($x=="true"),last_assistant_message:.}' | "$d/handback-length.sh"
}
[ -n "$(h x 41)" ] || { echo "FAIL: 41 lines should block"; fail=1; }
[ -z "$(h x 40)" ] || { echo "FAIL: 40 lines should pass"; fail=1; }
[ -z "$(h x 80 true)" ] || { echo "FAIL: stop_hook_active must pass"; fail=1; }
jq -nc --arg m "$(seq 60)" '{type:"assistant",message:{content:[{type:"tool_use",name:"SubagentHandback",input:{message:$m}}]}}' >"$tmp/t.jsonl"
[ -n "$(jq -nc --arg p "$tmp/t.jsonl" '{agent_transcript_path:$p}' | "$d/handback-length.sh")" ] || { echo "FAIL: transcript handback should block"; fail=1; }
real=$(ls -S ~/.claude/projects/*/*/subagents/*.jsonl 2>/dev/null | head -1)
[ -z "$real" ] || jq -nc --arg p "$real" '{agent_transcript_path:$p}' | "$d/handback-length.sh" >/dev/null || { echo "FAIL: real transcript crashed"; fail=1; }
# the mirror hook lives in the telegram-router repo: test it only where it is installed
if [ -e "$d/telegram-mirror.py" ]; then python3 -I "$d/telegram-mirror.py" --self-test || fail=1; fi
[ $fail -eq 0 ] && echo "agent-guard-test: OK"; exit $fail
