# Ideas
IDs: I-NN idea · D-NN decision · K-NN risk (glossary: ~/.claude/skills/kickoff/glossary.md)
Written by /ideas. Status: proposed · chosen · discarded · in development · done. IDs never reused; chosen ideas continue with `/kickoff feature I-xx`.
First run 2026-12-15 (whole setup): feature map from the code, three analyses (missing baseline with web research, use-case checklist on existing features, new ideas tied to the vision).

| ID | Kind (baseline/gap/new) | Title | Why | Value | Effort | Status | Date |
|---|---|---|---|---|---|---|---|
| I-01 | baseline | Behavioural evals for skills and agents | Routing mistakes (K-10, wrong skill for regressions) are only caught by eye; scripts have tests, skills do not | high | M | done | 2026-12-15 |
| I-02 | baseline | SessionEnd and PreCompact hooks | Save state and handoff before compaction or at session end; today only a PostToolUse nudge near the window | medium | S | done | 2026-12-15 |
| I-03 | baseline | Per-machine settings without hard-coded home paths | settings.json holds absolute `~/...` paths; a second machine needs hand edits | low | M | done | 2026-12-15 |
| I-04 | gap | Safe `install.sh settings pull/push` | `pull` overwrites the repo copy with no diff; `push` keeps one `.bak` the next push overwrites | medium | S | done | 2026-12-15 |
| I-05 | gap | Warn when `jq` is missing | context.sh and pilot-stop.sh exit 0 silently without jq: no Telegram status, no handoff restore, no pilot keep-going | low | S | done | 2026-12-15 |
| I-06 | gap | `device.sh snapshot` never overwrites a pending snapshot | A second snapshot before `restore` replaces the phone's original settings with the test ones | medium | S | done | 2026-12-15 |
| I-07 | gap | pr-wait tells gh auth / no network apart from missing repo | An expired `gh` login prints "cannot find the GitHub repo", a wrong lead | medium | S | done | 2026-12-15 |
| I-08 | gap | watch.sh keeps the previous log | `: >"$log"` wipes the earlier failure's log on rerun | medium | S | done | 2026-12-15 |
| I-09 | gap | Close any pilot goal; status shows open goals only | `close` works only on this session's goal; a dead session's goal needs resume+close; `status` lists every goal ever | low | M | done | 2026-12-15 |
| I-10 | new | Drift check in CI and at SessionStart | Vision: install shows drift; live settings.json or unlinked new hooks/skills differ silently (handoff "Good to know") | high | S | done | 2026-12-15 |
| I-11 | new | Decision-coverage lint | Vision: every change has its reason; CI fails when `claude/` changes without a D- row and component doc | high | M | done | 2026-12-15 |
| I-12 | new | Rule-effectiveness ledger | Rules born from measurements (D-04, D-14, D-18, D-20, D-79) are re-measured by hand; generalise phase 9 | high | M | done | 2026-12-15 |
| I-13 | new | Anonymous guard-deny counters read by /retro | Spot false denies of guard hooks (D-10, D-17, D-42, D-57); counters only, no command text (K-03) | medium | S | done | 2026-12-15 |
| I-14 | new | Personal-path lint before export-public | Extends D-65 export checks: list absolute home paths and personal data before a public copy | medium | S | done | 2026-12-15 |
| I-15 | new | Stale marker report at SessionStart | Detective, phone and heavy-queue markers left by dead chats (K-07, K-09; D-16, D-21) | low | S | done | 2026-12-15 |
| I-16 | baseline | Status line with context %, cost, branch | — | low | S | discarded: belongs to the telegram-router status line script | 2026-12-15 |
| I-17 | baseline | Custom output style for brevity | — | low | S | discarded: replaces Claude Code's coding instructions for every session, small uncertain gain | 2026-12-15 |
| I-18 | gap | `--help` and uniform exit codes in every script | — | low | M | discarded: scripts are used by agents from documented recipes; ~20 scripts to touch | 2026-12-15 |
| I-19 | gap | List, prune, restore install.sh backups | — | low | M | discarded: 3 MB, manual restore is rare | 2026-12-15 |
| I-20 | new | Upstream-drift report for vendored skills | — | low | M | discarded: vendored-check-test already turns red on change | 2026-12-15 |

## Cards (chosen)

### I-01 Behavioural evals for skills and agents
Staged prompts run through `claude plugin eval` (or `claude -p` with temp settings), outside CI: a regression routes to `diagnosing-bugs-plus`, a PC problem gets a `/detective` suggestion, a simple stack trace goes to `diagnosing-bugs`. Done when one command runs the set and reports pass/fail per case. Respects D-48 (vendored skill untouched).

### I-02 SessionEnd and PreCompact hooks
PreCompact writes or refreshes the handoff that `context.sh start` restores; SessionEnd closes per-session markers. Done when compaction without a prior nudge still restores the handoff.

### I-03 Per-machine settings
Absolute home paths in `settings.json` become `$HOME`-relative or are filled by `install.sh settings push`. Done when settings.json in the repo holds no `/home/<user>` path. Check against D-27 (symlinks into ~/.claude).

### I-04 Safe settings pull/push
`pull` and `push` print the diff first; `push` keeps a dated `.bak`. Done when two pushes in a row keep both previous files.

### I-05 Warn when jq is missing
SessionStart prints one warning line when `jq` is absent. Done when a test with jq off the PATH shows the line.

### I-06 Snapshot guard in device.sh
`snapshot` refuses when an unrestored snapshot exists; `release` (or `restore`) clears it. Done when a second snapshot before restore fails and the original stays.

### I-07 pr-wait error causes
Distinguish not-authenticated (`gh auth status`), no network, repo not found; each with its own message. Done when a fake `gh` per case gives the right message.

### I-08 watch.sh keeps the previous log
Rotate `<log>` to `<log>.1` before truncating. Done when a rerun leaves the first run's output in `.1`.

### I-09 Pilot goals housekeeping
`pilot.sh close <file> <status> <reason>` for any goal; `status` lists only IN_PROGRESS and PAUSED unless `--all`. Done when a dead session's goal closes in one command.

### I-10 Drift check
CI runs `install.sh --check` against a temp HOME; SessionStart reports one line when live settings.json differs from the repo or a managed path is not linked. Done when an unlinked new hook shows up at the next session start.

### I-11 Decision-coverage lint
A CI check: a PR touching `claude/` must add or supersede a `docs/decisions.md` row and touch the matching `docs/components/*.md`. Done when a PR without them fails with a clear message. Must follow D-33 numbering.

### I-12 Rule-effectiveness ledger
Each measured rule lists its metric and command; one script re-runs them after N days and proposes a D- row with the new number. Done when phase-9-style measurement runs for at least two rules from one command.

### I-13 Guard-deny counters
Guard hooks append hook name, rule and date (never command text) to a local counter file; `/retro` shows top denies. Done when retro reports deny counts per rule.

### I-14 Personal-path lint
Before `bin/export-public.sh`, list absolute home paths, ids and personal data left in the export. Done when a planted path makes the export fail.

### I-15 Stale marker report
SessionStart lists detective, device and heavy-queue markers whose owner session is gone. Done when a planted stale marker shows one line.
