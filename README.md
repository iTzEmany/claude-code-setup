# claude-setup

A personal global setup for [Claude Code](https://claude.com/claude-code): instructions, agents, skills, scripts and hooks that live in `~/.claude`, published with the reasoning behind each rule.

The idea in one paragraph: the expensive part of working with an AI coding agent is not the model, it is the main chat that rereads its whole history on every turn. This setup keeps the main session (Opus) for planning and judgment, hands code to Sonnet agents, hands everything mechanical to Haiku, and turns recurring chores (waiting for CI, queueing builds, committing with guard rails, cleaning disk and RAM, sharing a test phone) into small tested scripts instead of prose the model has to remember. Every rule is there because something specific went wrong or cost too much, and the guide says which. It is **one person's setup, not a product**: it assumes Linux and bash, it talks to its owner in Italian, and it is meant to be read, trimmed and adapted, not installed blindly.

## What you get

- **Global instructions** (`claude/CLAUDE.md`): model routing, cost discipline, flake-proof tests, review rules, disk and RAM hygiene, phone and Telegram rules.
- **Five agents**: `implementer`, `reviewer`, `breaker` (tries to break each step), `test-strategist`, `github-ci`.
- **Skills**: `/pilot` (autonomous goal up to merged PRs), `/kickoff` (interview that writes project docs), `/refactor` (plan a refactor), `/ideas`, `/retro`, `/detective` (read-only PC and program investigator), `diagnosing-bugs`, `diagnosing-bugs-plus`, `writing-for-agents`, `reading-documents`.
- **Scripts** (each with a `*-test.sh`): state of goals, heavy-command queue with deadlines, guarded commits, bounded PR waits, guarded cleanup, throwaway-HOME runs, shared Android phone, risk map, token costs, health line, behaviour evals.
- **Hooks**: deny endless waits and foreign `kill`s, keep `/pilot` working until it is done, read-only mode for `/detective`, refuse sub-agents that would silently run on Opus, cap report length, context handoff before compaction.
- **Telegram-friendly question format** (optional; the mirror itself lives in a separate repo, see the guide).

## Requirements

Linux, bash 5, git, `jq`, `python3`, and the Claude Code CLI. `gh` (logged in) for the PR scripts. Everything else (systemd user units, `adb`, Chrome, `flock`, `uv`, `node`) is needed only by the feature that uses it; [getting-started](docs/guide/getting-started.md) lists each one and where it is used.

## Quick start

```bash
git clone <this repo> ~/projects/claude-setup
cd ~/projects/claude-setup
grep -rn '<PHONE_SERIAL>\|<your-github-user>' .   # placeholders to replace or delete
./install.sh --check      # read-only: what would be linked, what is missing
./install.sh              # links claude/* into ~/.claude (originals moved to ~/.claude/backups/)
```

`install.sh` refuses to touch a live file that differs from the repo, so an existing `~/.claude` setup is never silently overwritten. Read [getting-started](docs/guide/getting-started.md) before the first real install: it covers `settings.json`, the Telegram dependency and the weekly evals timer.

## Guide

| Page | Read it to |
|---|---|
| [getting-started](docs/guide/getting-started.md) | check prerequisites, install, replace placeholders, verify, revert |
| [workflows](docs/guide/workflows.md) | see the pieces working together, with example sessions |
| [rules](docs/guide/rules.md) | understand every rule of `claude/CLAUDE.md` and why it exists |
| [skills](docs/guide/skills.md) | what each skill does, arguments, outputs |
| [agents](docs/guide/agents.md) | the five agents, their tools, models and limits |
| [scripts](docs/guide/scripts.md) | every script: purpose, usage, environment, tests |
| [hooks](docs/guide/hooks.md) | every hook: what it denies or injects and how to tune it |
| [maintaining](docs/guide/maintaining.md) | change the setup safely, run the tests, keep it healthy |

Denser maintainer notes: [architecture](docs/03-architecture.md), [component docs](docs/components/), [coding standards](docs/CODING_STANDARDS.md), [rule metrics](docs/rule-metrics.md).

## Map of the repo

| Path | What |
|---|---|
| `claude/CLAUDE.md` | global instructions, linked to `~/.claude/CLAUDE.md` |
| `claude/agents/` | agent definitions (model, tools, brief) |
| `claude/skills/` | skills; `kickoff/templates.md` holds the document formats |
| `claude/scripts/` | shared scripts plus one self-test per script |
| `claude/hooks/` | guard hooks (and `lib/`, a small shared awk file) |
| `claude/settings.json` | copy of `~/.claude/settings.json`: hooks wiring, permissions, plugins (copied, not linked) |
| `claude/evals/`, `claude/systemd/` | behaviour eval cases and the weekly user timer |
| `install.sh`, `install-test.sh` | the linker and its test |
| `bin/` | repo tooling: `test-all.sh`, lints, rule-metrics scripts |
| `docs/` | this guide, architecture, component docs, coding standards, rule metrics |
| `CLAUDE.md` | rules for working on this repo itself |

## Changing the setup

Read the repo's own `CLAUDE.md`: work in a worktree, not in the checkout that is linked live; a changed rule updates its component doc in the same commit; scripts come with their self-test; run `bin/test-all.sh`. Details in [maintaining](docs/guide/maintaining.md).

## License

MIT, see `LICENSE`. The skills `diagnosing-bugs`, `writing-for-agents` and `retro` are vendored from [mattpocock/skills](https://github.com/mattpocock/skills) (MIT, notice in `THIRD_PARTY_LICENSES`). Other third-party skills and plugins are listed, not copied.


## Using this copy
A sanitized snapshot of a personal setup. Before installing, replace the placeholders (`grep -rn '<PHONE_SERIAL>\|<your-github-user>' .`)
and the `~/projects/telegram-router` path in `claude/settings.json` (status line, mirror hook), or drop those entries.
Skills marked as vendored in `docs/components/skills.md` keep their upstream MIT license (`THIRD_PARTY_LICENSES`).
