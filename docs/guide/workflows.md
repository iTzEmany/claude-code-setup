# Workflows

How the pieces work together in practice. Skills, agents, scripts and hooks are documented one by one in their own pages; this page follows a day of work. Example sessions show what you type and what happens; in the real chat the assistant answers in Italian (see [getting-started](getting-started.md) to change that).

The skills `/pilot`, `/kickoff`, `/refactor`, `/ideas`, `/retro` and `/detective` are **user-typed only** (`disable-model-invocation: true`). The model never starts them; when one is needed it prints the exact command for you to paste.

## The map

| You want to... | Type | Writes | Next |
|---|---|---|---|
| start a new project, or document an existing one | `/kickoff <idea>` | `docs/*`, `CLAUDE.md`, `.claude/pilot.md` | `/pilot` |
| add a feature to a documented project | `/kickoff feature <text or I-xx>` | a new phase in `docs/action-plan.md` | `/pilot phase N` |
| improve existing code (ui, structure, deps, data...) | `/refactor <types> <scope>` | `docs/refactor/<name>/analysis.md`, phases | `/pilot phase N` |
| run planned work to merged PRs | `/pilot` | PRs, `docs/handoff.md`, token report | review the PRs |
| find out what to build next | `/ideas` | `docs/ideas.md` | `/kickoff feature I-xx` |
| review how the agent behaved and improve the setup | `/retro` | candidates in chat | edit this repo |
| investigate a PC, program or service problem | `/detective <problem>` | notebook in `~/.claude/detective/` | fix on request |
| fix a code bug | just describe it (or say "debug this") | regression test and fix | commit |

## New project: `/kickoff` then `/pilot`

```
you:   /kickoff a CLI that syncs bookmarks between browsers
```

`/kickoff` is an interview in rounds (0 start, 1 goal and users, 2 requirements, 3 constraints and scope, 4 stack with verified versions, 5 look, 6 architecture and risks, 7 process and autonomy, 8 plan and handoff, 9 skills, 10 repo setup). Each round: research in cheap sub-agents, ask you the questions that need a human, write the documents. Rules that shape the session:

- Every answer lands on disk immediately; the state file under `~/.claude/pilot/<project>-<hash>/kickoff/status.md` lets you stop at any point and continue with `/kickoff resume`, even after a compaction or a new chat.
- Versions, licenses and limits come from a search with source and date, never from the model's memory.
- Every choice becomes a row in the project's decisions file, so `/pilot` never has to decide a product question alone.
- UI work gets 2-3 static `.html` mockups in `docs/mockups/` first, and you choose before any code. This needs `design-taste-frontend`.
- Existing documents are extended, never overwritten.

What it leaves in the project (formats in `claude/skills/kickoff/templates.md`): `docs/00-vision.md`, `01-requirements.md` (R-xx), `02-stack.md`, `03-architecture.md`, `04-constraints-and-risks.md`, `decisions.md` (D-xx), `action-plan.md` (phased), `handoff.md`, `CODING_STANDARDS.md`, a project `CLAUDE.md`, and `.claude/pilot.md`, the **profile** that tells `/pilot` the commands to run (fast checks, targeted tests, full suite, build, coverage, CI wait estimate), PR or local mode, parallelism, cleanup recipes and risk areas. Round 10 commits the skeleton, sets up CI with the `github-ci` agent and writes the first code skeleton with `implementer`.

Then:

```
you:   /pilot
```

With no argument `/pilot` takes the next open phase of `docs/action-plan.md`. Other forms: `/pilot phase 2`, `/pilot "fix the login redirect"` (a free-text goal), `/pilot status`, `/pilot pause`, `/pilot resume [file]`.

What happens, in order:

1. **Start**: creates the goal file, reads the profile, checks git state, open PRs, last CI runs, disk and RAM. If the goal needs choices the docs do not answer, it asks **all questions once, up front**, then asks nothing more. A visual goal gets mockups before the interview.
2. **Plan**: a done criterion (what must be true, which commands prove it) and one row per step, each step one small PR.
3. **Step cycle**, for each step: new branch (or worktree) off the base; `test-strategist` says which tests to write and the targeted command; Opus writes a step plan with tasks that own **disjoint files** grouped in waves; `implementer` agents (max 3 at once) write code, tests and docs; Opus commits each task with `commit-task.sh`; then one `reviewer` and, for risky logic, one `breaker` run in parallel; one fix round; targeted tests again; PR; `pr-wait.sh --merge` waits for green CI and merges.
4. **End of phase**: a Haiku agent runs the completion commands, an architecture review reads the whole phase diff (Opus when the phase touches auth, crypto, schema/migrations, backup or export of user data, or adds a module), the `breaker` uses the running app like a hostile user, and cleanup frees disk.
5. **End of goal**: updates `docs/handoff.md`, prints a token report (`costs.sh`: by model, agent and step), closes the goal, sends a notification and a final summary.

The **Stop hook** (`pilot-stop.sh`) is what makes it autonomous: while the goal is `IN_PROGRESS` it sends the model back to work whenever it tries to stop, unless a background job is running or the `## Questions` section has an open question. After 5 consecutive retries without progress, or 30 in total, it pauses the goal instead of looping forever.

Your part, when `/pilot` finishes a phase: read the "Your turn" section of the goal file or the final message (things only you can do: credentials, a device in hand, a go/no-go), then run `/pilot` again.

## New feature: `/kickoff feature`

```
you:   /ideas                          # optional: get candidates, written to docs/ideas.md
you:   /kickoff feature I-03           # or a free-text description
you:   /pilot phase 4
```

Feature mode runs only rounds 0, 2, 3, 4, 5, 6, 8 and 10: it adds requirements, a phase to the action plan and decisions to an existing project, and turns idea `I-03` into `in development`. It asks about what is new, not about what already exists.

## Existing project: `/refactor`

```
you:   /refactor ui,structure src/web
you:   /refactor all
```

Types: `ui`, `structure`, `features`, `data`, `deps`, `docs`, `flows`, `platform`, `build`, `copy` (instructions in `claude/skills/refactor/types.md`). It is the sister of `/kickoff` for code that exists, and it **changes no product code**. Rounds: scan (findings `F-NN` with `file:line`, a measure and a concrete harm), goals and untouchables, direction (mockups for ui), safety net (characterization tests and target metrics), plan, closing (a PR with `docs/refactor/<name>/`). It proposes problems it found by priority and asks about each; behavior changes only if you approve it as a recorded decision. Then `/pilot phase N` executes the refactoring.

## Ideas, retrospective, detective

- **`/ideas [focus]`**: reads the vision, requirements, decisions and the real code, then runs three analyses (what a typical app of the genre has that this one lacks; gaps in existing features via a use-case checklist such as single vs bulk, undo, empty/error states; new ideas), lets you pick, and writes `docs/ideas.md` (`I-01...`, never reused).
- **`/retro`**: reads the session logs on your machine and proposes changes to the *agent environment*: navigation pointers, automated checks, coding standards, a smaller `CLAUDE.md`, cheaper tool use, no-op instructions, missing information. For guard hooks it also shows deny counts of the last 30 days (`guard-denies.sh`), so you can loosen a rule that denies too often. Token spend comes from `usage.sh --days N`.
- **`/detective <problem>`**: for "my PC is slow", "this program misbehaves", "this service is down": anything that is not a clear code bug in an open repo. It writes a notebook (`~/.claude/detective/<date>-<slug>.md`, status `open|solved|abandoned`), turns on a **read-only guard** (the `detective-guard.sh` hook denies state-changing commands and writes outside the notebook folder; denied commands come back as `! <command>` for you to run), explores with Haiku agents, states facts as IS / IS NOT, writes 3-5 falsifiable hypotheses *before* testing, verifies with counter-evidence, and delivers a report: cause, evidence, safety, fix, what is still open. The guard is switched off the moment the report is delivered; a fix happens only after your yes. `/detective` with no argument lists open cases. One case per chat.

## Code bugs: `diagnosing-bugs` vs `diagnosing-bugs-plus`

You do not type these; describe the bug or say "debug this" and the model picks, following the rule in `CLAUDE.md`:

- **Simple** (clear stack trace into your own code, new code): `diagnosing-bugs`, built around one thing: build a fast, deterministic feedback loop that reproduces the bug, then hypothesize, instrument, fix with a regression test, clean up.
- **Hard** (it used to work, a dependency changed, flaky, cause not evident, or an unexplained red in `/pilot`): `diagnosing-bugs-plus`, which follows the same phases and adds a notebook, a timeline from a known good state, a search for known upstream bugs, hypotheses with refuting tests written first (max 2 rounds), counter-evidence, and a report before the fix.
- A simple run switches to "plus" when all hypotheses are refuted or no loop can be built. `/detective` hands a code bug to "plus" with the symptom command and evidence.

## The model routine

| Role | Model | Does |
|---|---|---|
| Main chat | Opus | plans, splits work, verifies findings, commits, opens PRs, decides |
| `implementer`, `reviewer`, `breaker`, `test-strategist`, `github-ci` | Sonnet | all product code, tests, review, breaking, CI fixes |
| `Explore`, general-purpose "research/run" agents | Haiku (about 1/20 of Sonnet's price) | searches, web research, running commands and reporting, waiting, mechanical edits with an exact spec |
| Opus agents | Opus | only: architecture review of risky phases; review of auth, crypto or persisted-data migration code; an implementer fixing a crypto or data-loss bug (prompt must carry `OPUS-OK: <reason>`) |

The orchestrator passes `model` explicitly to agents whose definition has none; the `agent-model-guard` hook denies launches that would silently inherit Opus. The main chat avoids runs of more than about five mechanical tool calls (polling, long logs, repeated greps): it delegates to a Haiku agent that returns a summary, because every main-chat turn rereads the entire conversation.

## Review before a commit

When a diff exceeds 50 lines or touches auth, tokens, escaping, persisted data or network, one `reviewer` (Sonnet; effort high in risky areas; Opus only for auth, crypto, persisted-data migrations) reviews the whole diff. It returns at most 25 lines in the form `[high|medium|low] file:line - problem - scenario - fix`, and "no findings" is a valid answer. The orchestrator verifies each finding by reading only the cited lines, not by re-reviewing. If the project has a coverage command, `risk-map.sh <lcov> <range>` splits the changed lines: **uncovered** lines go to the reviewer to read in depth (no test looks there), **covered** lines go to the `breaker` to mutate (does a test notice?). It also prints `Opus review: yes|no`.

## Tests that cannot flake

Tests are written to rules checked in review: own temp dir per test and every file/DB/process closed before deletion; no real clock, timers or sleeps; await or cancel every async job; no shared global state; no host paths or OS defaults. CI retries only unblock; a test that needed a retry is recorded in the project's `docs/flaky.md` (with a red counter) and fixed at the root, and at two reds `/pilot` makes a "stabilize" step. See [rules](rules.md) for the reasons and numbers.

## Heavy builds: `watch.sh`

```bash
~/.claude/scripts/watch.sh --heavy 8m /tmp/claude-$UID/build.log -- npm run build
```

You always write an **estimate** first. `--heavy` queues the command: one heavy job at a time on the whole machine (across all chats and agents), a second only when 8 GiB of memory is available, served first-in-first-out. If memory is under 2 GB it waits. At 2x the estimate it prints `DEADLINE` with a diagnosis; at 3x it stops the command and exits 124. Agents run it in the background and wait with a bounded `until grep` loop on the log; the guard hook denies unbounded polling loops. For PRs, `pr-wait.sh --merge <n> <estimate>` plays the same role: bounded, one wait per PR, ending in a `RESULT MERGED|GREEN_NO_AUTOMERGE|RED|TIMEOUT|CLOSED|STOPPED` line.

## Isolation: `isolate.sh`

An app with a GUI, user config or user data must never run against your real home. `isolate.sh -- <cmd>` runs it with a throwaway `HOME`, `XDG_*` and `TMPDIR` (toolchain caches stay at their real paths), removed on exit; `--xvfb` adds an off-screen display. Agents use it for tests and for the `breaker`'s phase mode.

## Android test phone: `device.sh`

Only if you have one phone to share between chats. The sequence (all through `device.sh`, with your serial in place of `<PHONE_SERIAL>`):

```
device.sh preflight <PHONE_SERIAL>     # adb sees it, PIN file exists
device.sh take <PHONE_SERIAL> [pkg]    # exclusive claim (owner + TTL); refuses if another live chat holds it
device.sh snapshot <PHONE_SERIAL>      # save settings; refused while an unrestored snapshot exists
device.sh unlock <PHONE_SERIAL>        # PIN read from ~/.config/pilot/pin/<serial>, never printed
  ...work: install the app under test, its data, test files you push...
device.sh restore <PHONE_SERIAL>       # put settings back
device.sh release <PHONE_SERIAL>
```

Limits written into the rules: only the app under test; never read, touch or delete what was already on the phone; media volume 0; remove what you installed. A phone lock whose owner process died is reported on the startup health line, with the `restore` then `release` fix.

## Telegram mirror mode

If you run the optional Telegram bridge (a separate project), whatever the assistant writes in the terminal is mirrored to your phone by a hook, so the same chat works from either place. Consequences for how the assistant behaves: it writes everything as terminal text and never repeats it through a `reply` tool; questions are plain numbered options ("recommended first, 'Other: write yourself'", answers like `1a 2b`; the first answer from either channel wins); interim text appears only when it tells you something; a short update at the start and end of each phase and a final report. Voice messages are transcribed by a local script you must provide. Without the bridge, see [getting-started](getting-started.md) for how to remove this.

## Where state lives

| What | Where | Cleaned by |
|---|---|---|
| Goal, kickoff and refactor state, plans, reports, handoffs | `~/.claude/pilot/<repo>-<hash>/` (outside the repo; same from every worktree; `pilot.sh dir` prints it) | you; `cleanup.sh` never touches `~/.claude` |
| Project profile | `<project>/.claude/pilot.md` (from `claude/skills/pilot/profile-template.md`) | n/a |
| Detective notebooks | `~/.claude/detective/<date>-<slug>.md` | never automatically |
| Code-bug notebooks (`-plus`) | `~/.claude/diagnosis/<date>-<slug>.md` | never automatically |
| Deny counters, eval and rule-metric results | `~/.claude/state/` | you |
| Detective read-only marker | `/tmp/claude-$UID/detective/<session>` | reboot, session end, health check |
| Heavy-command queue and slots | managed by `watch.sh` | `watch.sh` itself |
| Phone locks and snapshots | `device.sh` (`$XDG_RUNTIME_DIR/claude-devices`) | `release` / `restore` |
| Settings backups | `~/.claude/settings.json.bak.<time>` (5 newest), `~/.claude/backups/` | you |

Project documents a full `/kickoff` + `/pilot` cycle leaves in a project: `docs/00-vision.md`, `01-requirements.md`, `02-stack.md`, `03-architecture.md`, `04-constraints-and-risks.md`, `decisions.md`, `action-plan.md`, `handoff.md`, `CODING_STANDARDS.md`, `gotchas.md`, `flaky.md`, `ideas.md`, `mockups/`, `refactor/<name>/analysis.md`, plus `CLAUDE.md` and `.claude/pilot.md`.

For per-skill detail see [skills](skills.md); for the scripts and hooks named above see [scripts](scripts.md) and [hooks](hooks.md).
