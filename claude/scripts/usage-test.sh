#!/usr/bin/env bash
# Self-test of usage.sh on a fake projects dir: dedup of split responses, prices, agent types, review tagging.
set -u
d=$(cd "$(dirname "$0")" && pwd)
P=$(mktemp -d); trap '"$d/cleanup.sh" via "$P" >/dev/null 2>&1' EXIT
mkdir -p "$P/proj/s1/subagents"
msg() { printf '{"message":{"id":"%s","model":"%s","usage":{"input_tokens":%s,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":0}}}\n' "$@"; }
# main chat: one opus response of 1M input tokens, written twice (split blocks) -> $4
{ msg m1 claude-opus-5-5 1000000; msg m1 claude-opus-5-5 1000000; } >"$P/proj/s1.jsonl"
# a sonnet review agent: 1M input -> $2; a haiku explore: 1M -> $0.1
msg a1 claude-sonnet-5-5 1000000 >"$P/proj/s1/subagents/agent-a.jsonl"
echo '{"agentType":"reviewer","description":"review step 3"}' >"$P/proj/s1/subagents/agent-a.meta.json"
msg h1 claude-haiku-5-5 1000000 >"$P/proj/s1/subagents/agent-b.jsonl"
echo '{"agentType":"Explore","description":"find callers"}' >"$P/proj/s1/subagents/agent-b.meta.json"
out=$(USAGE_PROJECTS=$P "$d/usage.sh" --days 1)
fail=0
chk() { grep -qE "$1" <<<"$out" || { echo "FAIL: $2"; fail=1; }; }
chk 'total \$6$' "total = 4 + 2 + 0.1 (dedup of split responses)"
chk 'opus 65\.6%' "opus share"
chk 'reviews 32\.8%' "review share from agent type"
chk '^haiku +Explore +1 +0\.1' "haiku row"
chk 'context per call avg 1000k' "main context"
USAGE_PROJECTS=$P "$d/usage.sh" --days x 2>/dev/null && { echo "FAIL: bad --days accepted"; fail=1; }
[ $fail -eq 0 ] && echo "usage-test: OK"
exit $fail
