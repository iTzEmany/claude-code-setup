#!/usr/bin/env bash
# Prova di costs.sh su una trascrizione finta (HOME isolata): duplicati per message.id, subagente, passi, finestra.
set -uo pipefail
here=$(dirname "$(readlink -f "$0")")
T=$(mktemp -d) && trap 'rm -rf "$T"' EXIT
export HOME=$T TZ=UTC
p=$T/.claude/projects/x; mkdir -p "$p/S1/subagents"
l() { printf '{"timestamp":"%s","message":{"id":"%s","model":"%s","usage":{"input_tokens":%s,"output_tokens":%s,"cache_creation_input_tokens":%s,"cache_read_input_tokens":%s}}}\n' "$@"; }
{ l 2026-10-23T10:05:00.1Z m1 claude-opus-5-5 1 5 0 0; l 2026-10-23T10:05:01.1Z m1 claude-opus-5-5 1 100 1000 2000
  l 2026-10-23T11:30:00.1Z m2 claude-opus-5-5 2 200 0 0; } >"$p/S1.jsonl"
l 2026-10-23T10:10:00.1Z a1 claude-sonnet-5-5 3 300 0 5000 >"$p/S1/subagents/agent-1.jsonl"
echo '{"agentType":"Explore","description":"search"}' >"$p/S1/subagents/agent-1.meta.json"
cat >"$T/o.md" <<'E'
sessions: S1
start: 2026-10-23 10:00
## Log
- 10-23 10:00 start
- 10-23 10:20 step 1 done: PR #1
- 10-23 11:40 step 2 done: PR #2
E
out=$("$here/costs.sh" "$T/o.md") || { echo "FAILED: $out"; exit 1; }
chk() { grep -qF -- "$1" <<<"$out" || { echo "MISSING: $1"; echo "$out"; exit 1; }; }
chk "| opus-5-5 | 3 | 300 | 1k | 2k | 3k |"   # m1 counted once (final row), m2 summed
chk "| Explore | sonnet-5-5 | search | 3 | 300 | 0 | 5k | 5k |"
chk "| 1 | 10-23 10:00 - 10-23 10:20 | 4 | 400 | 1k | 7k | 8k |"
chk "| 2 | 10-23 10:20 - 10-23 11:40 | 2 | 200 | 0 | 0 | 202 |"
out=$("$here/costs.sh" "$T/o.md" --from "2026-10-23 11:00") && chk "| **total** | 2 | 200 | 0 | 0 | 202 |"
echo ok
