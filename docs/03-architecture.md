# Architecture
IDs: D-NN decision, R-NN requirement, K-NN risk (glossary: ~/.claude/skills/kickoff/glossary.md)

How the pieces of the global Claude Code setup fit. The repo is the source; `~/.claude` is the installed view.

## Layers
```mermaid
flowchart TD
  U[User types /pilot /kickoff /refactor /ideas /retro /detective] --> M[Main chat: Opus supervises]
  M -->|Agent tool, model passed| H[Haiku: Explore, general-purpose - search, run commands, wait]
  M --> S[Sonnet agents: implementer, reviewer, breaker, test-strategist, github-ci]
  M -.->|only auth, crypto, migrations, risky phase review| O[Opus agents]
  M --> SC[scripts: pilot.sh watch.sh commit-task.sh pr-wait.sh cleanup.sh device.sh ...]
  S --> SC
  H --> SC
  HK[Hooks] -.-> M
  HK -.-> S
  SC --> ST[(State: ~/.claude/pilot/, project .claude/pilot.md, docs/)]
```
- **Skills** (`claude/skills/`): user-typed, hold the procedure. Detail: `docs/components/skills.md`.
- **Agents** (`claude/agents/`): fixed briefs and tool allowlists. Detail: `docs/components/agents.md`.
- **Scripts** (`claude/scripts/`): deterministic work (state, queueing, commits, CI waits, cleanup, devices) with `*-test.sh` self-tests; `routine-lint.sh` checks the routine's files. Detail: `docs/components/scripts.md`.
- **Hooks** (`claude/hooks/`, wired in `claude/settings.json`): `guard-processes.sh` (PreToolUse Bash: denies pkill, killall, long sleeps, killing foreign pids), `detective-guard.sh` (PreToolUse Bash/Edit/Write: read-only while detective mode is on), `agent-model-guard.sh` (PreToolUse Agent: denies launches that would inherit Opus), `handback-length.sh` (SubagentStop: reports > 40 lines sent back once), `pilot-stop.sh` (Stop: keeps /pilot working while IN_PROGRESS), `context.sh` (SessionStart/PostToolUse: Telegram status, handoff warning at 350k then every +50k). Detail: `docs/components/hooks.md`.

## Detective (generic investigator)
Skill `claude/skills/detective/` (user-invoked only: `disable-model-invocation: true`) for problems with the PC, a program, a repo or a service; requirements R-01…R-25, R-28 (read-only guard hook) in `docs/01-requirements.md`.
- **Files**: `SKILL.md` (flow: intake → sweep → timeline → symptom command → hypotheses → verification → report → optional fix), `sweep.md` (read-only first-sweep commands per case type, loaded on demand), `notebook.md` (notebook template). No helper script for notebooks: `ls`/`grep '^status: open'` in the skill.
- **Read-only guard**: `claude/scripts/detective-mode.sh on|off|status` writes or removes a marker `/tmp/claude-$UID/detective/<session_id>` (gone at reboot); hook `claude/hooks/detective-guard.sh` (PreToolUse, matchers `Bash` and `Edit|Write|NotebookEdit`, wired in `claude/settings.json`) denies, while the marker of the calling session exists, state-changing Bash segments and Edit/Write outside `~/.claude/detective/` (list and wrappers: `docs/components/hooks.md`). MCP tools and ssh/adb remote commands are not guarded; the skill rules cover them. `detective-mode.sh` is not a denied word (`off` always passes); `off` runs as soon as the report is delivered, or when the user abandons or suspends the case; the hook refreshes the marker on each judged call and ignores one idle for more than 2 h (crash or compaction mid-case), and its deny reason names `detective-mode.sh off`. Commands the user types with `!` are not the hook's business.
- **Data**: notebooks `~/.claude/detective/<YYYY-MM-DD>-<slug>.md` (outside the repo, never committed, never cleaned: `cleanup.sh` has no `~/.claude` path). Status header `open|solved|abandoned`.
- **Agents**: haiku `Explore`/general-purpose for the sweep, log reading and known-bug web search (≤ 40-line summaries, redacted excerpts only, max 3 at a time). Their tool calls hit the same hook: they carry the parent `session_id` (D-50: guard marker keyed by session), so one marker covers them (and one case per chat, K-09 (marker shared by whole chat)).
- **Boundary**: a clear code bug in the open repo → `diagnosing-bugs-plus` (§ below; the vendored `diagnosing-bugs` stays unmodified; a `claude/CLAUDE.md` line tells the model to suggest `/detective` to the user for non-code problems); detective proposes the handoff with symptom command, evidence and notebook path.
- **Invariants**: no state change during the investigation except the notebook; no secret in notebook, agent prompt or web query; at most 2 hypothesis rounds.
- **Touches**: `docs/components/{skills,hooks,scripts}.md`, `routine-lint.sh` file list (add `skills/detective`), `claude/settings.json` (then `./install.sh settings push`).

## diagnosing-bugs-plus (code-bug diagnosis with detective's strengths)
Skill `claude/skills/diagnosing-bugs-plus/` (model- and user-invocable), requirements R-30–R-40; delivers R-27 (detective strengths in diagnosing-bugs) without editing the vendored `diagnosing-bugs` (D-48: vendored copy stays intact).
- **Files**: `SKILL.md` only. It reads `~/.claude/skills/diagnosing-bugs/SKILL.md` (vendored, absolute path like detective's) and follows its phases in order; per vendored phase it names, by the phase's title, what it adds. It reuses detective's `sweep.md` (section `repo`) and `notebook.md` by absolute path. Reused by path, except the Italian report block and the confidence rule, kept inline on purpose (short, user-facing, readable without loading detective). `install.sh` links the new folder through its existing `skills/*/` loop.
- **Flow**: [plus] intake: good state? loop and hypotheses already found by a vendored run? notebook (new, or the detective one) → [plus] timeline when a good state exists → [vendored Phase 1–2] feedback loop, reproduce → [plus] known-bug search when a dependency is implicated → [vendored Phase 3 + plus] hypotheses with refuting tests written first → [vendored Phase 4] instrument → [plus] counterevidence, Italian report block → [vendored Phase 5–6] regression test, fix, cleanup. All hypotheses refuted → known-bug search (if not run yet), then a second round.
- **Not loaded via the Skill tool**: loading the vendored skill as a skill would let the model follow it alone and drop the added steps; reading its file keeps one procedure in charge.
- **Entry points**: `claude/CLAUDE.md` line with the split (R-36: simple versus plus split): simple case (clear stack trace into own code, new code) → vendored `diagnosing-bugs`; regression, dependency, flaky, non-evident cause → plus; a vendored run switches to plus when all hypotheses are refuted or no loop can be built; plus's description repeats the split; `pilot/SKILL.md` unexplained red → plus (orchestrator only; the implementer reports an unexplained red back); detective SKILL.md line 12 (boundary) and Phase 6 handoff → plus, passing symptom command, evidence, notebook path; plus skips the timeline and known-bug steps already filled in that notebook and starts the vendored Phase 1 from the symptom command. Detective has already run `DM off` before the handoff, so the read-only guard does not block the fix.
- **Data**: notebooks `~/.claude/diagnosis/<YYYY-MM-DD>-<slug>.md` (outside repos, never committed, never cleaned), template detective's `notebook.md`; one per plus case (simple cases stay with the vendored skill, no file).
- **Agents**: one haiku `general-purpose` for the known-bug search, detective's prompt template (no personal data, versions from lockfile or toolchain output); the timeline runs in the main chat only when short (`git log --oneline`, `git diff --stat`), otherwise a haiku `Explore` returns ≤ 40 lines.
- **Guards**: `claude/scripts/vendored-check-test.sh` (run by `bin/test-all.sh`) compares sha256 of the vendored files with values recorded in the test, next to the upstream commit they came from; red means "re-anchor plus to the new upstream text, then update the hashes". `claude/scripts/plus-anchors-test.sh` checks that every vendored phase title and detective section plus cites (notebook headings, `## repo`, rule 2, Phase 2 (b), Phases 4 and 6) still exists, and is in plus (D-64: phase 4 review fixes). `routine-lint.sh` file list gains `skills/diagnosing-bugs-plus`.
- **Invariants**: the vendored folder never changes except by a deliberate upstream update (D-48); plus reuses detective files by path (only the report block and confidence rule are inline); D-63 (fixes from R-40 validation) behaviours: known-bug result awaited before counterevidence and report, versions recorded even with no good state, refuting tests on temp copies only before Phase 5, Verdict and status only after the fix is verified; refuting tests are written before they run; no secret in a notebook, agent prompt or web query.
- **Touches**: `claude/CLAUDE.md`, `claude/skills/pilot/SKILL.md`, `claude/skills/detective/SKILL.md`, `claude/scripts/routine-lint.sh` (+ its test), new `vendored-check-test.sh`, `docs/components/{skills,scripts}.md`, `docs/decisions.md` (D-46 (detective user-invoked only) superseded).

## Model routing
- Opus main chat: plan, waves, verify findings, commits, PRs, decisions. Does not write product code.
- Sonnet agents: all product code, tests, reviews, breaking, CI fixes.
- Haiku (about 1/20 of Sonnet): anything without judgment on code: searches, web research, running commands and reporting, waiting, mechanical edits with an exact spec.
- Opus agents allowed: architecture review of phases touching authentication, crypto, schema/migrations, backup/export of user data or a new module (`risk-map.sh` prints `Opus review: yes/no`); review or fix of authentication, crypto, persisted-data migrations (implementer opus needs `OPUS-OK:`).
- Enforced by the `agent-model-guard` hook; compaction window 400k (`autoCompactWindow`).

## State locations
| What | Where |
|---|---|
| Goal / kickoff / refactor state file | `~/.claude/pilot/<project>-<hash>/` (outside the repo, same from every worktree); `pilot.sh dir` prints it; holds `plans/`, `reports/`, `.keep` |
| Project profile (commands, estimates, mode, risk areas, cleanup) | `<project>/.claude/pilot.md` (legacy `.claude/obiettivo.md`), from `skills/pilot/profile-template.md` |
| Project documents | `docs/` per `skills/kickoff/templates.md` (vision, requirements, decisions, action-plan, handoff, CODING_STANDARDS, gotchas, flaky, ideas, mockups) |
| Heavy-command locks and queue | managed by `watch.sh` (see below) |
| Device ownership | `device.sh` (owner and TTL); PIN file under `~/.config/pilot/pin/` is read by the script only |

## Heavy-command queue
Every build or test runs `watch.sh --heavy <estimate> <log> -- <cmd>`: one heavy command at a time on the whole PC, a second slot only if `MemAvailable >= 8 GiB`; slots are served FIFO by ticket; waiters print each holder with elapsed time and estimate. At 2x the estimate `DEADLINE` prints a diagnosis, at 3x the command is stopped (exit 124). Agents wait with `run_in_background` plus an `until grep` loop on the log; they never kill other holders.

## Telegram boundary
This repo owns only the text rules in `CLAUDE.md` (questions format, updates, milestones in skills). The telegram-router repo owns the mirror hook (`telegram-mirror.py`), the status line and the tgrouter plugin; `settings.json` references them by path. Changing the branch of telegram-router changes the live mirror.

## Repo to ~/.claude mapping
- This repo is the source of truth; `claude/*` is linked into `~/.claude` (CLAUDE.md, agents, skills, scripts, hooks).
- `claude/settings.json` is copied, not linked, because Claude Code rewrites it; diff it back into the repo by hand.
- Not in the repo: third-party skills, plugins, memory, `~/.claude/pilot/` state, backups.
- `install.sh` (the linker) links every managed path and refuses when a live file differs from the repo; `install.sh --check` reports links and settings drift; `install.sh settings pull|push` print the diff, push keeps dated backups `settings.json.bak.<time>` (newest 5); `install-test.sh` covers both in a fake `~/.claude`.

## Setup hardening (R-41–R-63)
Eleven small pieces, each next to the code it extends. New files (on main): `claude/scripts/health.sh`, `claude/scripts/evals.py`, `claude/evals/*.json`, `claude/systemd/claude-evals.{service,timer}`, `claude/scripts/deny-count.sh`, `claude/scripts/guard-denies.sh`, `bin/decision-lint.sh`, `bin/personal-lint.sh`, `bin/remeasure.py`, `bin/measures.py`, `docs/rule-metrics.md`. Runtime state of these pieces lives in `~/.claude/state/` (`guard-denies.tsv`, `rule-metrics.json`, `evals/last.json`), outside the repo.
- **Startup line** (R-48, R-49, R-53, R-63, R-44, R-57): `context.sh start` calls `health.sh`, which prints at most one line and nothing when healthy. Checks: `jq` on PATH; every managed path linked (same list as `install.sh --check`); live `settings.json` equals the repo copy; every hook command in the live settings resolves to an executable file (K-19); stale markers (below); rules due in `docs/rule-metrics.md`; last weekly eval result failed, errored, skipped cases for budget, or older than 10 days (the last two only while the timer is enabled). The repo path comes from `readlink ~/.claude/CLAUDE.md`. Without jq it still runs (plain shell), but python3 is required for the hook, rule and eval checks; a crashed python check adds `health check <name> failed`. Budget 200 ms (K-16).
- **Compaction and session end** (R-45–R-47): two new `context.sh` subcommands. `precompact` (PreCompact hook) writes `<pilot_dir>/handoff/<sid>.mechanical.md` (never the model-written `<sid>.md`) from the hook input and the transcript (JSONL; user text is `message.content` of `type: user` lines), prints the compaction instructions, always exits 0 (K-18). `start` on `compact` injects both `<sid>.md` and `<sid>.mechanical.md` of the session; on `clear` it picks only the newest model-written `*.md` (not `.used`, not `.mechanical`) younger than 2 h. `end` (SessionEnd hook, `timeout` ≤ 5 s) removes this session's detective marker and heavy tickets; never a phone lock.
- **Marker ownership** (R-63, K-20): `detective-mode.sh on` records the owner Claude process key (pid and start time, `/proc/<pid>/stat` field 22); `health.sh` removes a marker only when that process is gone, is not `claude`, or its start time differs (`proc_alive` in lib.sh). Heavy tickets carry the `watch.sh` pid and are removed when that pid is dead or its cmdline is not `watch.sh` (no clock test). Markers without a valid owner line keep their TTL. Phone locks are only reported.
- **Behaviour evals** (R-41–R-44): `claude/scripts/evals.py` runs each case in `claude/evals/<case>.json` (prompt, expected Skill or Agent + model, forbidden calls, reply regex) up to 3 times (stopping once decided, passes at 2/3) with `claude -p --output-format stream-json --verbose --max-turns 1 --no-session-persistence --max-budget-usd 0.30` per run from a temp dir, parses `tool_use` items (`name`, `input`), writes `$CLAUDE_DIR/state/evals/last.json` (default `~/.claude/...`), exit 1 on any failure; a case the total budget cannot finish is `skipped`, which health reports. The timer units in `claude/systemd/` are linked by `install.sh` into `~/.config/systemd/user/`.
- **Settings** (R-50): permission rules `~/…`, hook commands `$HOME/.claude/…`, statusLine `$HOME/…` with a missing-script guard. `install-test.sh` asserts no `/home/` and that each hook command resolves under a fake HOME.
- **Pilot goals** (R-51, R-52): `pilot.sh close <file> <status> <reason> [--force]` reuses the session links in `.sessions/` to find the owner and its pid; `status` filters on the `status:` line.
- **Deny counters** (R-59, R-60): `claude/scripts/deny-count.sh` (sourced by the guards) defines `deny_count <hook> <rule-id>`, appending `date<TAB>hook<TAB>rule` to `${CLAUDE_DIR:-~/.claude}/state/guard-denies.tsv` (nothing written when neither CLAUDE_DIR nor HOME is set); the three guards call it next to each deny. `/retro` reads it with `claude/scripts/guard-denies.sh [--days N]`, which uses the same default path.
- **Repo lints** (R-54, R-55, R-61, R-62): `bin/decision-lint.sh <base> <head> <pr-body-file>` and `bin/personal-lint.sh <dir>` (allowlist `bin/personal-allow.txt`, one `pattern<TAB>reason` per line); `export-public.sh` runs the personal lint as its final gate (a hit blocks the export) and `export-public.sh --check` is the CI mode (build, lint, delete); CI runs both, a trial export into a temp dir, and `install.sh` + `--check` on a temp HOME.
- **Rule ledger** (R-56–R-58): `docs/rule-metrics.md` table; `bin/remeasure.py [--now <date>]` runs due rows (14 days), prints new value vs baseline and target and a `D-?` row text, records Last run / Last value in `$CLAUDE_DIR/state/rule-metrics.json`, never in the repo. Measures: `bin/bare-ids.py` (D-79), cost share via `claude/scripts/usage.sh` (D-14), agent-report length share (D-17), retry passes from `docs/flaky.md` (D-20); counts only, no message text.
