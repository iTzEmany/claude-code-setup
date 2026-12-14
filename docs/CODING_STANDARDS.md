# Coding standards
Read by the reviewer: every line applies to every diff. A bug class seen twice becomes a line here (or a fast check if a grep finds it).

## Rules
- Bash: `set -euo pipefail` (or a stated reason not to); quote every expansion; no `rm -rf` on computed paths — `cleanup.sh via`; never kill by pattern (`pkill -f`).
- Every script ships a `<name>-test.sh` self-test that runs in a temp dir with faked environment (`CLAUDE_DIR`, `WATCH_MEMINFO`, fake `gh`): no network, no real devices, no host state, order-independent.
- Instructions for agents (skills, agents, CLAUDE.md) in English, short, one source of truth per rule (`writing-for-agents`); the user is spoken to in Italian.
- A rule without a reason is incomplete: add or update its row in `docs/decisions.md` in the same commit.

## Recurring bug classes
- Pipelines under `pipefail` with `grep -q` (SIGPIPE makes the producer fail): capture output first.
- Tests that read the caller's environment (cwd basename, git toplevel, host processes, sibling repos): derive the expectation the same way the script does, or fake it.

## Environment assumptions
- Linux, bash ≥ 5, GNU coreutils, `jq`, `git`, `gh`, `flock`, `python3`; Claude Code reads `~/.claude`.
