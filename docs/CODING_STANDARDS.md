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
- Bare `$HOME`/`$CLAUDE_DIR` under `set -u` dies before a fail-open hook can answer: write `${HOME:-}`; every guard test has a "no HOME, no CLAUDE_DIR" case that still sees the deny.
- Pattern lists (regex, allowlists) are validated at load, including a pattern that matches the empty string.
- Tokenize commands with `shlex` or `jq`, never "first word of the string".
- A fail-open path says why it failed (message or counted result); `2>/dev/null || true` around a whole check hides crashes.

- Adding a file kind or token to a shared directory or format: grep every glob/regex over it and add a test that the old readers ignore it.
- A test exports every root override its scripts read (CLAUDE_DIR, SYSTEMD_USER_DIR, XDG_*, GUARD_DENY_FILE, PILOT_PROC); an unfaked root reaches the host.
- A python/subprocess check inside a bash check passes its exit status to the runner (fail-open says why): no `|| return 0` that hides a crash.

## Environment assumptions
- Linux, bash ≥ 5, GNU coreutils, `jq`, `git`, `gh`, `flock`, `python3`; Claude Code reads `~/.claude`.
