# claude-setup

My global Claude Code setup: instructions, agents, skills, scripts and hooks, with the reason behind each rule.

| Where | What |
|---|---|
| `claude/CLAUDE.md` | global instructions (routine, models, tests that cannot flake, Telegram) |
| `claude/agents/` | implementer, reviewer, breaker, test-strategist, github-ci |
| `claude/skills/` | `/pilot`, `/kickoff`, `/refactor`, `/ideas`, `/retro`, diagnosing-bugs, diagnosing-bugs-plus, writing-for-agents |
| `claude/scripts/` | shared scripts used by skills and hooks, each with a `*-test.sh` |
| `claude/hooks/` | process guard, agent-model guard, handback length |
| `claude/settings.json` | copy of `~/.claude/settings.json` (copied, not linked) |
| `docs/` | vision, architecture, **decisions (why)**, component guides, plan |

## Install
```bash
./install.sh          # links claude/* into ~/.claude (originals moved to ~/.claude/backups/)
./install.sh --check  # what is linked, missing, drifted
```
Third-party skills and plugins: see `docs/components/skills.md` for their install commands. The Telegram mirror hook and status line come from the telegram-router repo.

## Changing the setup
Read `CLAUDE.md`: work in a worktree, update the component doc and `docs/decisions.md` in the same commit, run `bin/test-all.sh`.


## Using this copy
A sanitized snapshot of a personal setup. Before installing, replace the placeholders (`grep -rn '<PHONE_SERIAL>\|<your-github-user>' .`)
and the `~/projects/telegram-router` path in `claude/settings.json` (status line, mirror hook), or drop those entries.
Skills marked as vendored in `docs/components/skills.md` keep their upstream MIT license (`THIRD_PARTY_LICENSES`).
