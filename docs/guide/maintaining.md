# Maintaining and adapting the setup

The repository's `claude/` directory is the source of truth. `install.sh` symlinks it into `~/.claude`, so a change to a skill, agent, script or hook is live in every running session the moment the file changes. That is convenient and dangerous; the rules below keep it safe. For what each component does see [skills.md](skills.md), [agents.md](agents.md), [scripts.md](scripts.md) and [hooks.md](hooks.md).

## Install and sync

```
./install.sh                     link every managed path into ~/.claude (real files are moved to ~/.claude/backups/ first)
./install.sh --check [--quiet]   report linked, missing or drifted paths; exit 1 on any problem
./install.sh settings diff|pull|push
```

- Managed paths: `CLAUDE.md`, `agents/`, `scripts/`, each file of `hooks/`, each skill directory, and the systemd units. `CLAUDE_DIR` overrides `~/.claude` (used by the tests); `SYSTEMD_USER_DIR` the unit directory.
- `install.sh` refuses to replace a live real file whose content differs from the repo: it prints the diff so you copy the change into the repo first. Nothing is changed before all refusals are checked.
- `settings.json` is copied, not linked, because Claude Code rewrites it in place (`/config`, plugin changes) and would replace a link with a plain file. `diff` shows repo versus live; `pull` copies live into the repo (commit it); `push` copies repo into live after saving a dated backup `settings.json.bak.<timestamp>` (the five newest are kept). After any `/config` or plugin change in a session, run `settings pull`; edits made in the repo reach the live file only with `settings push`.
- Adding a new file to `hooks/` or a new skill directory needs one more `./install.sh` run to create its link.
- Third-party skills and plugins are not vendored. Record their source and install command in `docs/components/skills.md`.

## Working on a live checkout

Because the checkout that `~/.claude` points to is live, do not edit it for a non-trivial change:

1. `git worktree add ../<repo>-<topic> -b <type>/<topic>`, work and test there, open a pull request.
2. The change goes live when the main checkout pulls the merged branch.
3. Running the autonomous `pilot` workflow on this very repository from the live checkout would rewrite the instructions it is executing; use a worktree for that too.

Trivial fixes (a typo) may be edited in place.

## Rules every change follows

- Every change to a rule, skill, agent, script or hook updates its component doc in `docs/components/` and adds or supersedes a row in `docs/decisions.md`: why, a measured number if any, how to revert. CI enforces this (below).
- A script change comes with its `*-test.sh` change. Tests fake their environment (temp dirs, `CLAUDE_DIR`, `WATCH_MEMINFO`, a fake `gh`, `PILOT_PROC` for `/proc`) and never touch real devices, the network or the live `~/.claude`.
- Instructions for agents (skills, agents, `CLAUDE.md`) are short, in English, with one source of truth per rule (the `writing-for-agents` skill). The setup speaks to its user in their language (Italian in this copy; the language lines live in the global `CLAUDE.md` and in `context.sh start`).
- Never commit secrets, PINs, tokens, chat ids, transcripts or memory (`~/.claude/projects/`), or `channels/`.
- Coding standards are in `docs/CODING_STANDARDS.md` and are applied by the `reviewer` agent to every diff. Highlights: bash with `set -euo pipefail` (or a stated reason), every expansion quoted; no `rm -rf` on computed paths (use `cleanup.sh via`); never kill by pattern; every script ships a self-test with a faked environment; capture command output before `grep -q` under `pipefail` (SIGPIPE); write `${HOME:-}` rather than bare `$HOME` in fail-open code; tokenize commands with `shlex` or `jq`, not "first word of the string"; a fail-open path must say why it failed. A bug class seen twice becomes a line there. Assumed environment: Linux, bash 5 or newer, GNU coreutils, `jq`, `git`, `gh`, `flock`, `python3`.

## Tests

```
bin/test-all.sh                       every self-test, plus the checks below
bash claude/scripts/<name>-test.sh    one script's test
~/.claude/scripts/watch.sh --heavy 5m /tmp/claude-$UID/setup-tests.log -- bin/test-all.sh    the suggested local way
```

`bin/test-all.sh` runs, each under a 300-second timeout: `install-test.sh`, `bin/*-test.sh` (where present), every `claude/scripts/*-test.sh`; then the `--self-check` of `bin/bare-ids.py` and `bin/measures.py`; then `routine-lint.sh` against `claude/`; then a grep that fails if a hook or `lib.sh` or `context.sh` uses a bare `$HOME` (fail-open code must use `${HOME:-}`). It prints `ok` or `FAIL` per item with the last lines of a failure and exits 1 if any failed.

How the tests stay hermetic:
- Each test makes its own temp directory and exports every root override its script reads (`CLAUDE_DIR`, `SYSTEMD_USER_DIR`, `XDG_RUNTIME_DIR`, `GUARD_DENY_FILE`, `PILOT_PROC`, `PILOT_DIR`, `DETECTIVE_MARK_DIR`, ...). An unfaked root would reach the host.
- Hook tests feed JSON to the hook on stdin and assert on stdout (deny or empty), and on the counter file (rule id present, command text absent). Every guard test has a "no `HOME`, no `CLAUDE_DIR`" case that must still deny.
- `watch-test.sh` fakes memory with `WATCH_MEMINFO`; `pr-wait-test.sh` uses a fake `gh` on `PATH`; `device-test.sh` uses a fake `adb` via `ADB`; `health-test.sh` and `evals-test.sh` use temp state dirs and a fake `claude`.
- No network. Where a test needs a clock or ordering it injects it (for example `GUARD_DENY_DATE`, `INSTALL_NOW`).

## Continuous integration

`.github/workflows/ci.yml` runs on pushes to `main` and on pull requests (`opened`, `synchronize`, `reopened`, `edited`), one job `tests` on `ubuntu-latest` with a 20-minute timeout:

| Step | What it checks |
|---|---|
| Tools | installs `jq` and `shellcheck` |
| Decision lint (PRs only) | `bin/decision-lint.sh origin/<base> HEAD <pr-body-file>` |
| Self-tests | `bin/test-all.sh` |
| Public export check | `bin/export-public.sh --check`: builds the sanitized public copy and fails if a personal pattern survives. That script, and `bin/personal-*`, are not part of the public repository; **remove this step in a fork** (or the job fails on a missing file) |
| Install check | `./install.sh` then `./install.sh --check` with a fresh temporary `HOME` |
| Shellcheck | `shellcheck -S error` on `install.sh`, `install-test.sh`, `bin/*.sh`, `claude/scripts/*.sh`, `claude/hooks/*.sh` (errors only) |

Run shellcheck locally the same way if it is installed.

## The decision log and decision-lint

`bin/decision-lint.sh <base-ref> <head-ref> [<pr-body-file>]` fails a pull request that changes anything under `claude/` unless:

1. `docs/decisions.md` has an added or changed table row starting `| D-<number> |` or `| D-? |`; and
2. for each of `skills`, `agents`, `scripts`, `hooks` changed under `claude/`, `docs/components/<area>.md` is also changed.

Escape hatch: a line `No-Decision: <reason>` in the pull request body skips both checks (use it for typo fixes). `commit-task.sh` turns `D-?` rows into the next free number when it commits (it also refuses a number already defined on the base branch).

**In the public copy `docs/decisions.md` is not included.** A fork should start its own: a Markdown table whose rows begin `| D-<n> |`, one row per rule or non-obvious choice with the reason, any measured number and how to revert. Without that file the lint fails every change to `claude/`, unless you delete that CI step or use `No-Decision:`. The rule-metrics ledger below keys its rows to those ids.

## Rule metrics and re-measurement

`docs/rule-metrics.md` is a ledger of rules that can be measured. Each row is `| id | metric | command | baseline | target | interval days |` (six cells; a `|` inside a command breaks the row and is reported). The command prints a line ending `value=<number>`.

```
python3 -I bin/remeasure.py [--now YYYY-MM-DD] [--all] [--ledger PATH] [--state PATH] [--due-count]
```

It runs each due row (working directory the repo root, 120-second timeout), compares the value with baseline and target (lower is better; "met" when value is at or below target) and prints a proposed decisions row. It never writes the repo: last-run date and last value go to `~/.claude/state/rule-metrics.json` (`CLAUDE_DIR` overrides). A row never run counts as due. `--due-count` is what `health.sh` uses to show "N rule measures due" at session start. A command exiting 3 means "no data": the row stays due.

`bin/measures.py` provides the measures the shipped ledger uses (counts only, never message text; `--self-check` runs its offline tests):

| Subcommand | Measures |
|---|---|
| `bare` | percentage of first mentions of record ids, steps, phases or PRs that have no short title next to them (uses `bin/bare-ids.py scan`, window `--days`, default 30) |
| `main-share` | main-chat share of API-priced spend, parsed from `usage.sh` (window 14 days) |
| `report-length` | percentage of subagent reports longer than 40 lines |
| `flaky` | number of rows in `docs/flaky.md` (the file is not in the public copy; create it, or drop the row) |

Common flags: `--days N`, `--since YYYY-MM-DD`, `--now YYYY-MM-DD`, `--root` (transcript directory, default `~/.claude/projects`). `bin/bare-ids.py` alone scans assistant text in transcripts for the three classes (record ids, step or phase numbers, PR numbers) and prints counts. To add a rule metric: write a command that prints `value=<n>`, add a ledger row with a baseline and target, and cover it in `measures.py --self-check`.

## Behaviour evals

`claude/evals/*.json` are cases that check the setup's routing (does the right skill or agent get called first for a given prompt?): `explore.json` (a broad search goes to `Explore` on `haiku`), `pc-problem.json`, `regression.json` (a regression goes to `diagnosing-bugs-plus`), `stack-trace.json`. Case format and flags are in [scripts.md](scripts.md#evalspy). The prompts are in the user's language (Italian in this copy); rewrite them for yours.

A weekly run is scheduled by two systemd user units linked from `claude/systemd/`: `claude-evals.timer` (`OnCalendar=weekly`, `Persistent=true`, up to one hour random delay) triggers `claude-evals.service`, a oneshot running `python3 -I ~/.claude/scripts/evals.py --claude ~/.local/bin/claude`. `install.sh` runs `systemctl --user daemon-reload` on every install and enables the timer only when its link is first created, so a later `systemctl --user disable claude-evals.timer` survives. Adjust the `--claude` path in the service if your binary lives elsewhere. The result file `~/.claude/state/evals/last.json` is read by `health.sh`, which warns about failures, skipped cases, an error, or a run older than 10 days. After a pull that changes a unit, `systemctl --user daemon-reload` (health.sh tells you). A manual run costs real money (about 1.5 USD).

## Routine checks

- `~/.claude/scripts/routine-lint.sh` (also in `test-all.sh`): the routine documents cite only scripts, subcommands and agents that exist.
- `./install.sh --check`: links and settings drift. `health.sh` runs the same check at every session start.
- `guard-denies.sh`: how often each guard rule fired; review rules that never fire or fire constantly.
- `usage.sh`: where the token spend goes, to judge a routine change before and after.

## Adapting to your own setup

- Replace the placeholders (`<PHONE_SERIAL>`, `<your-github-user>`, `~/projects/...`) before installing: `grep -rn '<PHONE_SERIAL>\|<your-github-user>' .`.
- Change the language instruction (global `CLAUDE.md` and the `start` branch of `context.sh`), the model policy in `CLAUDE.md` and in `agent-model-guard.sh`, and the allowlist in `settings.json`.
- Drop what you do not use: Telegram entries and status line in `settings.json` (see [hooks.md](hooks.md)), `device.sh` and the phone rules if you have no Android test device, the evals timer.
- Start your own `docs/decisions.md` (and `docs/flaky.md` if you keep the `flaky` measure), remove the "Public export check" CI step, and keep the per-change discipline above: component doc, decision row, self-test.
