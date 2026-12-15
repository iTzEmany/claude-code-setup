# claude-setup

The owner's global Claude Code setup. `claude/` is the source of truth; `install.sh` links it into `~/.claude`, so **the main checkout is live**: every edit here changes how every running Claude session behaves.

## Commands
- link / check: `./install.sh` · `./install.sh --check`
- settings (copied, not linked): `./install.sh settings diff | pull | push`
- all self-tests: `~/.claude/scripts/watch.sh --heavy 5m /tmp/claude-$UID/setup-tests.log -- bin/test-all.sh` (includes routine-lint)
- one script's test: `bash claude/scripts/<name>-test.sh`
- static: `shellcheck -S error install.sh bin/*.sh claude/scripts/*.sh claude/hooks/*.sh` (if installed; CI runs it)

## Documents
`docs/03-architecture.md`, `docs/components/{skills,agents,scripts,hooks}.md`, `docs/CODING_STANDARDS.md`.

## Rules
- **Never edit the main checkout for a non-trivial change**: work in a worktree (`git worktree add ../claude-setup-<topic> -b <type>/<topic>`), merge via PR; the change goes live when main is pulled. A `/pilot` running on this repo would otherwise rewrite the instructions it is executing.
- Every change to a rule, skill, agent, script or hook updates its component doc and adds or supersedes a row in `docs/decisions.md` (why, measured number if any, how to revert), in the same commit. CI enforces it (`bin/decision-lint.sh`): a PR changing `claude/` needs a `docs/decisions.md` row and the matching component doc, or a `No-Decision: <reason>` line in the PR body.
- A script change comes with its `*-test.sh` change; tests fake their environment (temp dirs, `CLAUDE_DIR`, `WATCH_MEMINFO`, fake `gh`) and never touch real devices, the network or the live `~/.claude`.
- `settings.json`: after `/config` or plugin changes in a session, `./install.sh settings pull` and commit; edits made here reach the live file only with `./install.sh settings push`.
- Third-party skills and plugins are not vendored: record source and install command in `docs/components/skills.md`.
- Never commit secrets, PINs, tokens, chat or user ids, transcripts or memory (`~/.claude/projects/`), `channels/`.
- Instructions for agents in English (`writing-for-agents`); talk to the user in Italian.
