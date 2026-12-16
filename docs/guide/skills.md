# Skills guide

This guide explains every skill in `claude/skills/`: what it is for, how to start it, what it does step by step, what it reads and writes, and what you should adapt before using it. Companion guides: [agents.md](agents.md), [scripts.md](scripts.md), [hooks.md](hooks.md), [workflows.md](workflows.md), [rules.md](rules.md).

## What a skill is

A Claude Code **skill** is a folder with a `SKILL.md` file: YAML frontmatter (name, description, optional settings) followed by instructions in Markdown. Auxiliary files (templates, checklists) sit next to it and are read only when the instructions point at them. `install.sh` links `claude/skills/` into `~/.claude/skills/`, so every Claude Code session sees them.

Two ways to start a skill:

| Kind | Frontmatter | Who can start it | Cost |
|---|---|---|---|
| **Model-invoked** | no `disable-model-invocation` | the model, when the task matches its `description`; you can also type `/<name>` | the description is always in the context window |
| **User-only** | `disable-model-invocation: true` | only you, by typing `/<name> [arguments]` | zero context cost; you must remember it exists |

The user-only skills here are long, state-changing workflows (`pilot`, `kickoff`, `refactor`, `ideas`, `retro`, `detective`). When the model thinks one is needed it cannot start it: it prints the full command for you to paste. Other frontmatter keys used in this repo: `argument-hint` (shown while typing), `allowed-tools` (for example `Bash(~/.claude/scripts/pilot.sh *)`, which lets that skill call its own scripts without a permission prompt). Inside a skill, `$ARGUMENTS` is what you typed after the name and `${CLAUDE_SKILL_DIR}` is the skill's folder.

Two conventions run through all the own skills:

- **Language.** The setup talks to its owner in the user's language (Italian in this copy) and writes everything meant for agents and files in English. Chat text in the skills (report templates, button labels such as "Altro: scrivi tu") is Italian; change it to your language if you adopt the setup (see "Adapting").
- **Questions.** Skills ask multiple-choice questions as numbered plain text (recommended option first, free-text option last, replies like "1a 2b") so the question works in the terminal and over a chat bridge. `AskUserQuestion` is used only when no chat bridge is active.

## Overview

| Skill | Started by | Arguments | Purpose |
|---|---|---|---|
| [`pilot`](#pilot) | you | `[goal \| phase N]`, `status`, `pause`, `resume [file]` | Carry a goal to merged pull requests autonomously after one up-front interview |
| [`kickoff`](#kickoff) | you | `[project idea]`, `feature <description \| I-xx>`, `status`, `resume`, `cancel` | Interview that writes the project documents `/pilot` runs on |
| [`refactor`](#refactor) | you | `[types] [scope]`, `status`, `resume`, `cancel` | Plan a refactoring of existing code (no code changes) |
| [`ideas`](#ideas) | you | `[focus]` | Propose missing features, gaps and new ideas; writes `docs/ideas.md` |
| [`detective`](#detective) | you | `[problem]` (empty = resume a case) | Read-only investigation of a PC, program, repo or service problem |
| [`diagnosing-bugs`](#diagnosing-bugs) | model or you | none | Six-phase loop for hard code bugs (vendored) |
| [`diagnosing-bugs-plus`](#diagnosing-bugs-plus) | model or you | none | Same loop plus timeline, known-bug search, pre-registered hypotheses |
| [`retro`](#retro) | you | none | Retrospective on a session; proposes changes to the agent environment (vendored) |
| [`writing-for-agents`](#writing-for-agents) | model or you | none | Style guide for documents agents read (vendored) |
| [`reading-documents`](#reading-documents) | model or you | none | Convert .docx/.pptx/.xlsx/.xls/.msg and similar to Markdown before reading |

Which one when:

| Situation | Use |
|---|---|
| New project, or an existing project without documentation | `/kickoff` |
| One new feature in a project that already has `/kickoff` documents | `/kickoff feature ...` |
| Documents exist, you want the work done | `/pilot` |
| Existing code is messy, slow, inaccessible, duplicated | `/refactor`, then `/pilot phase N` |
| You do not know what to build next | `/ideas`, then `/kickoff feature I-xx` |
| The PC, a program, a service or a repo's tooling misbehaves | `/detective` |
| A code bug with a clear symptom or stack trace | `diagnosing-bugs` |
| A regression, flaky test, suspected dependency, non-obvious cause | `diagnosing-bugs-plus` |

State and documents live in three places: `~/.claude/pilot/<project>-<hash>/` (run state, outside the repo, shared by every worktree of the project), `~/.claude/detective/` and `~/.claude/diagnosis/` (investigation notebooks), and the project's own `docs/` (the documents the skills write and commit). `<hash>` is the first 6 characters of an md5 of the project root path; a project that already has `.claude/pilot/.sessions/` inside the repo keeps its state there.

---

## pilot

**What it is for.** `/pilot` carries one goal from "here is what I want" to merged pull requests. It interviews you once at the start, then works without asking again: plan in small steps, code by implementer agents, targeted tests, review, an adversarial `breaker` agent, a PR merged when CI is green, cleanup and a token report. The main chat (the strongest model) supervises and does not write product code.

**When to use it.** A goal that fits a repository and has verifiable completion commands. The best input is a project documented by `/kickoff` or `/refactor`: the action plan then tells it what to do and the decisions file tells it what it may not decide alone. A self-explanatory technical goal works without documents. **When not:** exploring an idea (use `/ideas`/`/kickoff`), or a problem that is not a code change (use `/detective`).

**Invocation.** User-only (`disable-model-invocation: true`).

| Command | Effect |
|---|---|
| `/pilot` | goal = next open phase of `docs/action-plan.md` (or the plan named in the profile) |
| `/pilot phase 2` | goal = phase 2 of the action plan |
| `/pilot "add CSV export to the report screen"` | any other text is the goal |
| `/pilot status` | summary of the current goal in about 5 lines, then stops |
| `/pilot pause` | marks the goal PAUSED, writes where it stands, stops |
| `/pilot resume [file]` | rebinds an existing goal file to this session (default: newest in-progress one) and continues from the first step not done |

Mid-goal, "stop", "pause" or a change of course pauses the goal; a plain question is answered and work resumes.

**What happens.**

1. **Start.** Creates the goal file (`pilot.sh new`). Reads the project profile `.claude/pilot.md` (legacy name `.claude/obiettivo.md` still read); if missing, derives it from `CLAUDE.md`, build files, CI workflows, branch protection and `git log`. Reads the docs the profile lists. If the action plan and decisions are missing and the goal needs product choices, it stops (`BLOCKED`) and tells you to run `/kickoff`. Then checks `git status`, remote state, open PRs, last CI runs, disk and RAM. A visual goal gets 2-3 static `.html` mockups first (using the `design-taste-frontend` skill), unless a mockup is already chosen in the decisions file.
2. **Start interview.** All product and design questions the documents do not answer are asked at once, as numbered options. The turn ends and the Stop hook lets the chat wait only while the goal file's `Questions` section is non-empty. Answers are recorded in the decisions file immediately. After this, nothing is asked again.
3. **Goal plan.** In the goal file: the done criterion and the commands that prove it, and a step table (a step = one small PR). Work only you can do (sudo, credentials, a phone in hand, a listening test, a release tag) goes to the `Your turn` section with paste-ready commands and blocks nothing else.
4. **Step cycle**, for each step:
   - branch from `origin/<base>` (or a git worktree);
   - `test-strategist` agent decides which tests to write, which to delete, and the targeted command;
   - a step plan (tasks with disjoint files, grouped into waves) and an architecture review of that plan by the main chat;
   - waves: implementer agents run in parallel (profile default 3, 2 if free RAM is under 4 GB), each touching only its own files, not committing, running builds and tests only through `watch.sh --heavy`;
   - the main chat commits one commit per task with `commit-task.sh`, which flags suppressions, skipped or removed tests, TODO stubs and changed test numbers;
   - after the last wave, in parallel: one `reviewer` (when the diff exceeds 50 lines or touches auth, tokens, escaping, persisted data or network) and, for risky logic only, a `breaker` in step mode (mutates the changed code and throws absurd input at it);
   - one fix round for both reports, then the step check (targeted tests plus fast static check);
   - PR with an honest "How I verified it" body; `pr-wait.sh --merge` waits for green checks and merges. It reports `MERGED`, `RED` (a `github-ci` agent fixes, at most 3 fixes), `TIMEOUT`, `STOPPED` (conflict, draft, refused merge) and so on;
   - step close: stop background jobs, delete the merged branch and worktree, cleanup, `cleanup.sh ram --stop`, log actual versus estimated time.
5. **End of a phase.** A cheap agent runs the phase completion commands and the smoke script; an architecture review of the whole phase diff (strongest model when the phase touches auth, crypto, schema or migrations, backup/restore or user-data export, or adds a module; `risk-map.sh` prints `Opus review: yes/no`); a `breaker` in phase mode uses the running app like a hostile user (never over your real app or data). Reproduced bugs become phase steps with regression tests and a `replay` appended to the smoke script.
6. **End of the goal.** Final docs in a PR (`docs/handoff.md` of at most 80 lines with a start prompt for the next session, `docs/action-plan.md`, `docs/gotchas.md`), final cleanup, a token report (`costs.sh`) in the goal file, `pilot.sh close DONE`, a notification and a final message.

**Models and agents.** The main chat supervises (plans, reviews findings by reading only cited lines, commits, opens PRs). Agents: `implementer` (code and tests), `reviewer`, `breaker`, `test-strategist`, `github-ci`, plus `Explore` and general-purpose on the cheapest model for searches, log reading, command running and mechanical edits. A phase or block touching authentication, crypto or persisted-data migrations gets a stronger-model reviewer. See [agents.md](agents.md) for each agent. Unexplained red tests are diagnosed with `diagnosing-bugs-plus`.

**Scripts and hooks.** `pilot.sh` (goal file: `new`, `file`, `log`, `close`, `resume`, `step`, `section`, `decision`, `status`, `worktree`, `dir`), `watch.sh` (time-boxed, queued heavy commands; prints `DEADLINE` at 2x the estimate and stops at 3x), `pr-wait.sh`, `commit-task.sh`, `cleanup.sh`, `costs.sh`, `on-base.sh` ("was it already red on the base branch?"), `isolate.sh`, `shot.sh`, `device.sh`, `free-port.sh`, `risk-map.sh`. See [scripts.md](scripts.md). Hooks: the Stop hook `pilot-stop.sh` keeps the chat working while the goal is `IN_PROGRESS`; `agent-model-guard.sh` denies agent calls without an explicit model when the agent definition has none; `guard-processes.sh`. See [hooks.md](hooks.md).

**Reads and writes.**

| Where | What |
|---|---|
| `~/.claude/pilot/<project>-<hash>/<date>-<slug>.md` | the goal file: status, Resume, Questions, Your turn, plan table, log, autonomous decisions, token report |
| `~/.claude/pilot/<project>-<hash>/plans/`, `reports/`, `.keep` | step plans, reviewer and breaker reports, paths the cleanup must never delete |
| `.claude/pilot.md` | the per-project profile (see below) |
| `docs/decisions.md`, `docs/action-plan.md`, `docs/handoff.md`, `docs/gotchas.md`, `docs/flaky.md` | read at start, updated as work lands |

**Profile `.claude/pilot.md`** (template: `claude/skills/pilot/profile-template.md`). Sections: docs to read at start; mode (PR with CI, or local commits only), base branch, branch naming, commit language, required CI checks; a verification table (fast checks, targeted tests, static, full suite, build, optional coverage, CI wait) with time estimates; parallelism and worktree setup; cleanup table (after each step, end of phase, disk at 90%, never); risk areas and prohibitions; devices; measured estimates.

**Stop, pause, resume.** `/pilot pause` or a "stop" message closes the goal as PAUSED; `/pilot resume` continues. After a context compaction the chat runs `pilot.sh file`, rereads the goal file and continues from the first step not done. A step that needs a product choice the interview missed is marked `blocked` with the question in `Your turn`; answer, then `/pilot resume`.

**Limits and guards.** Never `pkill`, polling loops, `gh run watch`, or auto-merge. Cleanup only through `cleanup.sh via <paths>`, which refuses tracked files and secrets. At most 3 CI fixes per PR, 3 approaches per red task. Domain and platform facts must come from a source or an experiment with proof, otherwise they become parameters with a declared default. Phone work goes through `device.sh` (PIN read from a file, never printed) and only on a device the profile declares as test.

**Project override.** A repo may contain `.claude/skills/pilot/SKILL.md`; then that file replaces the start-to-end procedure while the global "roles and models", "subagent budget" and "cleanup" sections still apply.

**Adapt.** The Telegram "milestone" notifications fire only when a chat bridge tool is present; without it they are skipped. The push-notification and Italian final messages are plain text lines to translate. The default parallelism (3), the RAM threshold (4 GB) and the disk thresholds (90%/95%) are tuned for a small machine; change them in the skill or the profile.

---

## kickoff

**What it is for.** Writes the documentation a project needs so `/pilot` never has to decide a product question alone: vision, requirements with IDs (`R-01...`), stack with verified versions, architecture, constraints and risks, decisions, a phased action plan, a handoff, `CLAUDE.md`, `docs/CODING_STANDARDS.md`, and the `.claude/pilot.md` profile. Optionally builds mockups, proposes skills and sets up the repo and CI.

**When to use it.** Start of a new project, or on existing code that lacks documentation (it writes only what is missing and never overwrites). `feature` mode adds one feature to a project that is already set up. **When not:** a code change you can already describe in a line (use `/pilot "..."`).

**Invocation.** User-only. Run it in the project folder: the state and hooks follow the folder the session started in. From the home folder it asks for the path, creates it, and tells you to `cd <path> && claude` and paste the command.

| Command | Effect |
|---|---|
| `/kickoff a habit tracker for climbers, local data only` | new kickoff; the text is the project idea |
| `/kickoff feature offline mode` | feature mode for a new feature |
| `/kickoff feature I-03` | feature mode from an idea card in `docs/ideas.md` (the card becomes the brief; its status becomes `in development`) |
| `/kickoff status` | three-line summary, stops |
| `/kickoff resume` | continue the kickoff in progress from the first round not done |
| `/kickoff cancel` | closes it as CANCELLED |
| `/kickoff` with one in progress | asks: resume, or archive it and restart |

**Rounds** (each round: prepare with research in subagents, ask, write documents). It interviews as thoroughly as needed ("completeness before speed").

| Round | Result |
|---|---|
| 0 starting point | folder, map of existing code (cheap `Explore` agent), the idea confirmed in 3 lines, project size |
| 1 goal and users | vision document (users, problem, measurable success criteria, "what it is not") |
| 2 requirements | `R-xx` requirements, priority essential/useful/deferrable, acceptance criterion each; research on what similar products offer |
| 3 constraints and scope | platforms, budget, privacy, deadlines, license, out of scope |
| 4 stack | researched candidates, verified versions with source and date, commands (install, run, tests, build) |
| 5 look (only with a UI) | 2-3 static `.html` mockups in `docs/mockups/<name>/` built with `design-taste-frontend`; you open them and pick |
| 6 architecture and risks | simplest architecture covering the essentials; 5-8 risks with mitigation and alarm signal |
| 7 process and autonomy | PR-with-CI or local mode, dependency policy, risk areas, prohibitions; writes the profile, `CLAUDE.md` (at most 60 lines) and `CODING_STANDARDS.md` |
| 8 plan | phases (each usable), steps (one PR each), verifiable criteria with a proving command; every essential requirement lands in a phase; handoff with the start prompt `/pilot` |
| 9 skills and automations | a search agent proposes installable skills, plugins and MCP servers (excluding what you have; at least 1K installs; it reads each candidate's files first); only approved ones are installed at project level |
| 10 repo setup | `git init`, `.gitignore`, `.gitattributes` (decisions file `merge=union`), green measured commands (skeleton by an `implementer` for a new project), CI workflow by `github-ci`, commit via `commit-task.sh`, remote and PR only if you approved |

Small projects may merge rounds 1+2 and 3+4+6, never skip questions. Feature mode runs rounds 0, 2, 3, 4, 5, 6, 8, 10 only (3, 4, 5 may be `skipped` with a reason), extends existing documents with Edit, adds new phases after the existing ones and commits only documents on a branch `docs/feature-<name>`.

**Rules worth knowing.**

- Every choice is written to the decisions file at once as `D-?`; `commit-task.sh` numbers them at commit time. Choices the user explicitly leaves to the model are recorded with "Who = autonomy" and listed in the final message.
- Facts (versions, licenses, prices, limits) come from a search with a source and date, or from an experiment with its command and output. Otherwise they are open questions.
- Off the machine only with a yes: remote repo, push, installs and external services.
- Each round ends by saying you can close the chat and later run `/kickoff resume`.
- Existing documents keep their names (an Italian project keeps `00-visione.md`, `decisioni.md`).

**Reads and writes.** State: `~/.claude/pilot/<project>-<hash>/kickoff/status.md` (round table, "Resume", "Unwritten answers", "Deferred questions"); an archived run keeps a dated copy beside it. Project: `docs/00-vision.md`, `01-requirements.md`, `02-stack.md`, `03-architecture.md`, `04-constraints-and-risks.md`, `decisions.md`, `action-plan.md`, `handoff.md`, `CODING_STANDARDS.md`, `gotchas.md`, `flaky.md`, `docs/mockups/`, `CLAUDE.md`, `.claude/pilot.md`, `.github/workflows/ci.yml`. Formats are in `claude/skills/kickoff/templates.md`; `glossary.md` defines the internal terms (phase, wave, profile, handoff, notebook...).

**Models and agents.** `Explore` (cheapest model) reads existing code; general-purpose agents research (cheapest), build mockups (middle model) and draft a large project's architecture (strongest model); `implementer` creates the skeleton; `github-ci` writes CI.

**Scripts.** `kickoff.sh` (`start`, `new`, `close [DONE|CANCELLED]`, `status`, `refactor <cmd>`), `shot.sh`, `commit-task.sh`, `pr-wait.sh`, `watch.sh`. A hook re-injects the state file after a context compaction while the kickoff is in progress.

**Stop and resume.** Stop any time; answers received are saved under "Unwritten answers" and the next question under "Resume". Continue with `/kickoff resume`.

**Adapt.** Round 9 and `find-skills` need `npx` and network. The round 10 branch-protection command needs GitHub Pro for private repos; the skill says what to do without it. The Italian button labels ("Confermo tutte", "Da rivedere") and the final message language are the user's-language settings.

---

## refactor

**What it is for.** Plans a refactoring of existing code and leaves the doing to `/pilot`. It is the sister of `/kickoff` for code that already exists: scan first, propose findings by priority with proof, interview you round by round, then write analysis, decisions and phases into the action plan. **Product code does not change during `/refactor`.**

**Types.** Choose one or more, or `all`:

| Type | Looks at |
|---|---|
| `ui` | design without "AI slop", accessibility (WCAG 2.2), performance; produces `.html` mockups |
| `structure` | architecture, dead code, code smells, duplication, obsolete or empty tests |
| `features` | duplicate, contradictory or unused features; verdict per feature: keep, merge, remove, rethink |
| `data` | schema, migrations, data-loss paths |
| `deps` | vulnerable, outdated, redundant libraries |
| `docs` | decisions, architecture and agent docs that drifted from the code |
| `flows` | steps and missing states in frequent tasks |
| `platform` | background work, battery, permissions, lifecycle |
| `build` | build and CI time, flaky tests, artifact size, release |
| `copy` | texts, terminology, translations |

Per-type scan, direction and safety-net instructions live in `claude/skills/refactor/types.md`. With several types the plan order is: features, data, deps, structure, platform, build, flows, ui, copy, docs.

**Invocation.** User-only.

| Command | Effect |
|---|---|
| `/refactor ui,structure src/web` | types and scope given |
| `/refactor all` | every type over the whole repo (asks scope) |
| `/refactor` | asks what is missing; with a refactor in progress asks resume or archive |
| `/refactor status` / `resume` / `cancel` | status, continue from the first round not done, close as CANCELLED |

**Rounds.**

| Round | What happens |
|---|---|
| 0 starting point | folder check, state file, types and scope, a stack/size/test map by an `Explore` agent, base documents created from templates if missing |
| 1 scan | parallel general-purpose agents (middle model), one per area and type, each returning findings with `file:line` or screen, a measure if any, and concrete harm; written to `docs/refactor/<name>/analysis.md` as `F-NN` findings by priority; top 10 shown, you add what bothers you |
| 2 goals and untouchables | which findings to tackle, target (quality, speed, accessibility, look, ease of change), how bold, what must not be touched (public APIs, data formats, URLs...), constraints |
| 3 direction | the per-type direction; for `ui`, 2-3 mockups in `docs/mockups/<name>/` you approve |
| 4 safety net | which tests exist (`test-strategist`), characterization tests to write first (pin today's behavior, known defects included), target metrics with thresholds and the command that measures each |
| 5 plan | new phases appended to the action plan: first the safety net and baseline, then findings by priority, one small PR per step; the last phase compares final measures with the baseline; handoff with `/pilot phase N` |
| 6 closing | checks, commit on `docs/refactor-<name>`, PR merged via `pr-wait.sh --merge` (existing remote), final message |

**Rules.** Behavior does not change except what you explicitly approve as a recorded behavior change (types `features`, `data`, `deps`, `flows` exist to propose those; each is approved one by one). Every question comes from a concrete finding. UI choices go through `design-taste-frontend`; mockups are self-contained local `.html` files, screenshots by `shot.sh`. The other fixed rules (state file as handoff, research in subagents, decisions recorded, off the machine only with a yes) are those of `/kickoff`.

**Skills it relies on.** `design-taste-frontend`, `accessibility`, `web-perf`, `refactoring-patterns` (third-party, see the last section), the plugin skill `ponytail:ponytail-audit`, and plugin agents `pr-review-toolkit:silent-failure-hunter`, `type-design-analyzer`, `code-simplifier`. A missing skill is reported with its install command; the skill never installs it itself. The design skill uses headless Chrome, downloads images and costs many tokens, so it is used only in `ui` rounds 1 and 3 and only after a yes for network access.

**State and outputs.** `~/.claude/pilot/<project>-<hash>/refactor/status.md` (separate from a running kickoff); project: `docs/refactor/<name>/analysis.md`, `docs/mockups/<name>/`, decisions file, action plan, handoff; for `features`, a long-lived inventory `docs/features.md` with `FE-NN` rows.

**Adapt.** Web-minded skills (accessibility, performance) are applied as principles on Android, desktop and CLI. Install commands for missing skills are in the table in `SKILL.md` and in the last section below.

---

## ideas

**What it is for.** When you are out of ideas for a project. It reads the vision, requirements, decisions and the real code, then proposes three kinds of ideas and records the ones you choose.

**Invocation.** User-only. `/ideas` (whole app) or `/ideas checkout flow` (focus narrows every step).

**Steps.**

1. Read vision (including "what it is not"), requirements (including out of scope), decisions, action plan, handoff and any existing `docs/ideas.md`. Discarded ideas are never proposed again. With no vision document it derives a 5-line summary from the README and code and says so.
2. Feature map of the actual code by an `Explore` agent (code is the truth, not the docs).
3. Up to three agents in parallel: **a. missing baseline** (web research on 3-5 comparable apps, features users of that genre expect), **b. incomplete features** (every feature run through a 10-point checklist: single versus bulk, reach from every entry point, lifecycle, undo or confirmation on destructive actions, empty/loading/error/offline states, search/sort/filter on growing lists, consistency, success feedback, accessibility, limits), **c. new ideas** tied to a vision line and respecting "what it is not". Each returns at most 12 rows.
4. Rank and ask: three numbered lists, ids **B1...** (missing basics), **G1...** (gaps), **N1...** (new ideas), at most 8 each, with value, effort (S/M/L) and any conflict with a recorded decision or out-of-scope item. You reply like "B2 N1" for what to keep and discard.
5. Write `docs/ideas.md` (template in `kickoff/templates.md`): ids `I-01...` never reused; chosen ideas get status `chosen` and a card, discarded ones `discarded` with a reason, the rest `proposed`. It commits only if you ask.
6. Closing message: the commands to paste, one per chosen idea: `/kickoff feature I-03`. A tiny gap (one place, no new screen or decision) goes straight to `/pilot "<one line>"`.

**Agents.** `Explore` (cheapest model), general-purpose (one cheap for research, two middle-model for judgment). **Writes:** only `docs/ideas.md`.

**Adapt.** The list labels (Manca di base, Feature incomplete, Idee nuove) are in the user's language.

---

## detective

**What it is for.** A generic investigator for problems that are not a code bug in an open repo: the PC is slow, a program misbehaves, a service is down, a repo's tooling is broken. It works from any folder and reads no project documents. It is **read-only until the report**; it changes things only if you ask afterwards.

**When to use it vs the bug skills.** Use `/detective` when the cause is unknown and may be in the machine, a program's install, configuration or a service. If the symptom is a code bug in the repo you are in, it tells you so and asks whether to switch: `diagnosing-bugs` for a simple case, `diagnosing-bugs-plus` otherwise. When the investigation ends with "the cause is a code bug in a repo", it offers to hand the case to `diagnosing-bugs-plus` with the symptom command, the evidence and the notebook path. A bug in third-party software gets a workaround only, no upstream report.

**Invocation.** User-only. `/detective my laptop freezes for 10 seconds every few minutes`, or `/detective` with no argument to list open cases and resume one.

**Phases.**

| Phase | What happens |
|---|---|
| 0 no arguments | lists cases whose notebook has `status: open` under `~/.claude/detective/`; you pick one; it rereads only that notebook and continues from the first empty section |
| 1 intake | asks only what the description lacks (symptom, since when, last time it worked, what changed); classifies the case as `pc`, `program`, `repo`, `service` (several allowed); creates the notebook `~/.claude/detective/<YYYY-MM-DD>-<slug>.md`; turns the guard on and says the investigation is read-only |
| 2 explore | up to 3 cheap-model agents in parallel: (a) sweep plus timeline, (b) web search for known bugs matching the exact versions found, with only generic terms, never names or paths, (c) logs of the specific program around the time of the symptom; each returns at most 40 lines of evidence |
| 3 facts | IS / IS NOT table (what, where, when, extent), timeline of changes between the last good moment and the first bad one, and the **symptom command**: a read-only command that shows the symptom |
| 4 hypotheses | 3-5 ranked, each with a prediction, a refuting read-only test and the expected outcome, all written in the notebook before any test runs; the ranked list is shown to you but the work does not wait |
| 5 verify | run the tests, best discriminating first; verdict confirmed / refuted / inconclusive; try to refute the winner; if all are refuted, one second round; at most 2 rounds |
| 6 report | guard off; a report of at most about 15 lines in the user's language with cause, evidence (command to trimmed output), confidence (high only with a confirming test and a failed refutation), proposed fix, and what stays open |
| 7 fix | only on request: non-sudo changes after your yes, one at a time; sudo changes you run yourself as `! <command>`; then rerun the symptom command |

The sweep commands per case type (utilization/saturation/errors for a PC, versions and logs for a program, `git` history and lockfile diffs for a repo, status/ports/HTTP for a service, process and port inspection, config validation) and the timeline sources (apt/dpkg/snap/flatpak history, journal boots, files changed since a date) are listed in `claude/skills/detective/sweep.md`. The notebook template is `notebook.md`.

**Safety: detective-mode and detective-guard.** The skill's `allowed-tools` lets it run only `~/.claude/scripts/detective-mode.sh`.

- `detective-mode.sh on` creates a per-session marker file (`/tmp/claude-<uid>/detective/<session id>`); `off` removes it; `status` shows age. The marker is refreshed on every call the guard judges, so the timeout (default 120 minutes, `DETECTIVE_MAX_AGE_MIN`) is an idle timeout; a stale marker is ignored, and a cleanup script removes markers whose owner process is dead.
- While the marker exists, the PreToolUse hook `detective-guard.sh` denies state-changing commands: file writes and edits outside `~/.claude/detective/`; Bash commands such as `rm`, `mv`, `cp`, `tee`, `dd`, `chmod`, `kill`, `sudo`, `eval`, `touch`, `mkdir`, mutating verbs of `git`, `systemctl`, `apt`, `dpkg`, `snap`, `flatpak`, `pip`, `npm`, `docker`, `tar`, `curl`/`wget` and similar; and output redirections to anything but `/dev/null` or the notebook folder. `git fetch` stays allowed. A deny means: propose the command to you as `! <command>` with what it does, and continue with other tests.
- The guard is shared by the chat and its subagents (same session id), so run **one case at a time per chat**: a second case or a `detective-mode.sh off` from a parallel run disarms it for all.
- Honest limits (stated in the hook): it stops accidental changes by a cooperative model, not an adversary. `$(...)` and backticks are not scanned, `python -c` or `awk system()` writing files is not detected, MCP tools and remote shell commands are not guarded. On any error or missing marker it allows (it never blocks when unsure).
- The guard is turned off as soon as the report is delivered, or when you abandon or suspend the case.

**Other rules.** Secrets, emails, ids and private hostnames become `<REDACTED>` in notebook, report, agent prompts and web queries; excerpts, never whole config files or logs (logs go to cheap agents; heavy commands through `watch.sh --heavy`). Scope is this machine and services reachable read-only (`curl`, `dig`, `ping`, `ss`); no ssh to other machines; a phone only through `device.sh`; the channel config and PIN folders are never read; Claude session transcripts only when you explicitly allow it for the case. Every claim needs a command and trimmed output, or a dated source: one log line is never the only evidence.

**State.** Notebooks `~/.claude/detective/<date>-<slug>.md` with frontmatter `status: open | solved | abandoned`, kept, never committed. Pause by leaving it `open` or setting `abandoned`; resume with `/detective`.

**Adapt.** The sweep commands assume a Debian/Ubuntu-style Linux (apt, dpkg, snap, flatpak, journalctl, sysstat). Edit `sweep.md` for other systems. The report block labels (Causa, Prove, Sicurezza, Correzione proposta, Aperto) are in the user's language.

---

## diagnosing-bugs

**What it is for.** A discipline for hard bugs and performance regressions. Third-party, vendored unmodified (see the last section). **The loop is the skill:** if you have a tight pass/fail signal that goes red on this exact bug, you will find the cause.

**Invocation.** Model-invoked (no `disable-model-invocation`): triggered by "diagnose", "debug this", or reports of something broken, throwing, failing or slow. You can also type `/diagnosing-bugs`. No arguments.

**Phases.**

1. **Build a feedback loop.** Ten ways in rough order: failing test, curl script against a dev server, CLI run diffed against a snapshot, headless-browser script, replay of a captured trace, throwaway harness, property or fuzz loop, bisection harness, differential loop (old versus new), and as a last resort a human-in-the-loop script (`scripts/hitl-loop.template.sh`: `step` shows an instruction and waits for Enter, `capture` reads an observation into a variable, results are printed as `KEY=VALUE` for the agent). Tighten it (faster, sharper assertion, deterministic). For non-deterministic bugs, raise the reproduction rate. Done only when one command, already run once, is red-capable on the user's exact symptom, deterministic, fast and agent-runnable. If no loop can be built it must stop and ask for access, a redacted artifact, or permission for temporary instrumentation; it does not hypothesise without a loop.
2. **Reproduce and minimise** until every remaining element is load-bearing.
3. **Hypothesise**: 3-5 ranked, each falsifiable ("if X is the cause, changing Y makes it vanish"); the ranked list is shown to you before testing.
4. **Instrument**: one variable at a time, debugger first, targeted logs tagged with a unique prefix such as `[DEBUG-a4f2]`; performance bugs are measured, not logged.
5. **Fix and regression test**, only at a correct seam (a test that exercises the real bug pattern). No such seam is itself a finding.
6. **Cleanup**: original loop no longer red, regression test passes, tagged debug code removed, throwaways deleted, the correct hypothesis stated in the commit or PR message.

It redacts secrets in everything it shows. It reads `GLOSSARY.md` and ADRs if the project has them. **Writes:** only what the fix needs; no notebook (that is the plus variant).

**Use it for:** a clear stack trace into your own code, brand-new code, a bug you can reproduce quickly. **Switch to `diagnosing-bugs-plus`** when hypotheses are all refuted or no loop can be built.

---

## diagnosing-bugs-plus

**What it is for.** The same six phases, wrapped with extra discipline for cases where staring at code is not enough. It is an own skill that **reads the vendored `diagnosing-bugs` by path and follows it** (never loaded with the Skill tool, which would run it without the additions).

**Use it for:** regressions ("it used to work"), a suspected or recently updated dependency, flaky bugs, non-obvious causes, an unexplained red in `/pilot`, a case handed over by `/detective`, or a `diagnosing-bugs` run that ran dry. **Not for:** simple cases with an obvious stack trace.

**Invocation.** Model-invoked by its description; also by typing `/diagnosing-bugs-plus`; also reached from `/pilot` (unexplained red) and `/detective` (code-bug handoff). No arguments. Inside `/pilot`, questions and the report stay in the notebook and goal file, not to the user. Implementer agents do not run it: they report an unexplained red in one line to the orchestrator.

**What it adds**, anchored on the vendored phase titles:

| Where | Addition |
|---|---|
| Intake (before phase 1) | is there a known good state (commit, version, date)? reuse any loop or hypotheses a previous run found; continue a detective notebook if one was handed over (its symptom command must still be wrapped in a red-capable check); otherwise create `~/.claude/diagnosis/<date>-<slug>.md` from the detective notebook template |
| Timeline (with a good state, before phase 3) | the `repo` commands of detective's `sweep.md` between last good and first bad state, plus lockfile diff and toolchain versions; long output goes to a cheap agent; remotes are redacted; no good state: say so but still record exact versions |
| Known-bug search | when the timeline or a stack trace points at a dependency, or all hypotheses of a round are refuted: one cheap general-purpose agent searches the web for the exact versions (from the lockfile, never from memory); its result must be in the notebook before the counterevidence and the report |
| Phase 3 hypotheses | each gets a prediction, a refuting test chosen to discriminate, and the expected outcome, written in the notebook before any test; a favourite still needs at least two real alternatives; refuting tests may change temporary copies, temp environments or worktrees, never your working tree before the fix phase; at most 2 rounds |
| Before phase 5 | counterevidence (what else predicts the same observation) and a short report with cause, evidence, confidence and proposed fix (the same block as detective's report, at most about 10 lines) |
| After the fix is verified | notebook Verdict and status (`solved` or `open`) written |

Secrets are redacted as in detective. **State:** `~/.claude/diagnosis/<date>-<slug>.md`. **Writes:** the fix and its regression test; notebook only outside the repo.

### diagnosing-bugs, -plus and detective: which one

| | `diagnosing-bugs` | `diagnosing-bugs-plus` | `/detective` |
|---|---|---|---|
| Subject | code bug in the repo | hard code bug in the repo | PC, program, service, tooling |
| Started by | model or you | model, you, `/pilot`, `/detective` | you only |
| Changes the repo | yes (fix) | yes (fix) | no, until you ask |
| Notebook | none | `~/.claude/diagnosis/` | `~/.claude/detective/` |
| Read-only guard | no | no | yes (`detective-guard`) |
| Typical trigger | stack trace into own code | "it used to work", flaky, suspect dependency | "my machine is slow", "this program stopped working" |

---

## retro

**What it is for.** A retrospective that suggests improvements to the coding agent's **environment** (not the product code) so future runs go better. Third-party skill vendored with three local lines changed (see the last section).

**Invocation.** User-only: `/retro`. It reviews the current session by default; name another session in the prompt. For a retrospective across many sessions or any question about token spend it starts with `~/.claude/scripts/usage.sh --days <N>` (spend by model and agent type at API prices) and compares with a recorded baseline.

**Steps.** (1) Load `writing-for-agents`. (2) Read the primary sources of the session (logs on this machine); for guard hooks run `~/.claude/scripts/guard-denies.sh --days 30` (deny counts per hook and rule) and comment on rules with many denies, which may be false denies to loosen. (3) Look for candidates in seven categories: navigation pointers, automated checks (a repo with no guardrail at all is itself a finding; mechanical violations get a deterministic check, `CODING_STANDARDS.md` is for judgment calls), coding standards for the reviewer agent, an oversized global `AGENTS.md`/`CLAUDE.md`, tool economy, no-ops in steering files, information access. (4) Present the candidates in order of severity.

It makes no changes itself; you decide which to apply. **Adapt:** `usage.sh` reads Claude Code session logs and computes costs at API prices; the baseline it compares against is something you must start recording yourself.

---

## writing-for-agents

**What it is for.** A reference for writing any document an agent consumes: a skill, `CLAUDE.md`/`AGENTS.md`, a doc reached by a pointer. Third-party, vendored unmodified.

**Invocation.** Model-invoked: when creating or editing skills or steering files (and `/retro` loads it). Main ideas: a **context pointer** (a description or a line naming a doc) decides when material is reached, so its wording matters most; the two loads (context load on the model, cognitive load on you); an information hierarchy (in-file steps, in-file reference, disclosed reference in another file); completion criteria that are checkable and exhaustive; leading words (a compact concept the model already knows); positive instructions instead of prohibitions; pruning (single source of truth, no no-ops, no stale layers). The companion `SKILL-MECHANICS.md` covers frontmatter, the choice between model-invoked and user-only, splitting by invocation and router skills.

It is why the own skills are written the way they are (short pointers in descriptions, `disable-model-invocation` for hand-started workflows). Read it before editing any file under `claude/skills/`. **Writes:** nothing.

---

## reading-documents

**What it is for.** `Read` cannot open `.docx`, `.pptx`, `.xlsx`, `.xls` or `.msg`. This skill tells the model to convert them first with `markitdown` (Microsoft's MIT-licensed converter): `markitdown <file> > <scratchpad>/<name>.md`, then read the Markdown (with `offset`/`limit` when long; a short file can be read straight from stdout).

**Invocation.** Model-invoked, whenever a task needs the content of such a file (`.docx`, `.pptx`, `.xlsx`, `.xls`, `.msg`, `.epub`, `.html`, long text-only `.pdf`). No arguments.

**Details.** PDFs: `Read` handles them natively (layout, figures, scans); use markitdown only for long text-only PDFs, where plain text costs far fewer tokens. Images: `Read`. Audio: a local transcription script, not markitdown. The skill assumes markitdown installed with document extras only, so nothing leaves the machine and there is no image captioning, OCR or audio transcription:

```
uv tool install 'markitdown[docx,pptx,xlsx,xls,pdf,outlook]'
```

If the command is missing the model tells you this install line and does not install anything. The converted `.md` is deleted afterwards through `cleanup.sh via <path>`. Scanned PDFs yield empty text: use `Read`. **install.sh does not install markitdown.**

---

## Third-party skills and plugins

### Vendored (copied into this repo, upstream MIT license kept)

Source repository: <https://github.com/mattpocock/skills>. Their license text is in `THIRD_PARTY_LICENSES` at the repository root (MIT, copyright Matt Pocock).

| Skill | Upstream path | Local state |
|---|---|---|
| `diagnosing-bugs` | `skills/engineering/diagnosing-bugs/` | unmodified; `claude/scripts/vendored-check-test.sh` checks the folder's file list and content |
| `writing-for-agents` | `skills/productivity/writing-for-agents/` | unmodified (`SKILL.md`, `SKILL-MECHANICS.md`; upstream `agents/openai.yaml` not vendored) |
| `retro` | `skills/engineering/retro/` | three lines differ: points to `usage.sh --days N` and a baseline, the step-1 wording, and the `guard-denies.sh --days 30` step; reapply them when updating |

Do not edit unmodified vendored skills: local rules about them go in `claude/CLAUDE.md`. To update, copy the upstream folder over. Alternative install from upstream: `npx skills@latest add mattpocock/skills -a claude-code`.

### Not vendored (install yourself)

Install form: `npx skills add https://github.com/<owner>/<repo> --skill <name> -a claude-code -y --copy`, with `-g` for a global install and without it for a project-level install.

| Skill | Source | Used for | Needed by |
|---|---|---|---|
| `find-skills` | `vercel-labs/skills` | discover and install skills (`npx skills find`) | kickoff round 9 |
| `design-taste-frontend` | `Leonxlnx/taste-skill` | anti-"AI slop" UI design and mockups (headless Chrome, many tokens) | kickoff round 5, refactor `ui`, `/pilot` visual goals |
| `accessibility` | `addyosmani/web-quality-skills` | WCAG 2.2 audit | refactor `ui` |
| `web-perf` | `cloudflare/skills` | Core Web Vitals, Lighthouse | refactor `ui`, `build` |
| `refactoring-patterns` | `wondelai/skills` | named refactorings and smell catalog | refactor `structure` |
| `markitdown` (a program, not a skill) | `microsoft/markitdown` | document conversion | `reading-documents` |

Example: `npx skills add https://github.com/Leonxlnx/taste-skill --skill design-taste-frontend -g -a claude-code -y --copy`.

### Plugins

Enabled in `claude/settings.json` (`enabledPlugins`): `cc-plugin-you-should-know@builtin`, `pr-review-toolkit@claude-plugins-official` (agents `silent-failure-hunter`, `type-design-analyzer`, `code-simplifier` used by `/refactor`), and `ponytail@ponytail` (skill `ponytail:ponytail-audit` used by `/refactor structure`). Present but disabled: `frontend-design`, `rust-analyzer-lsp`, `claude-code-setup`, `commit-commands`, `context7`, `telegram`. Install form: `claude plugin install <plugin>@<marketplace> --scope project`. Read a plugin's hooks before installing it. The `settings.json` file is copied, not linked: `./install.sh settings diff | pull | push`.

---

## Adapting the skills for your own use

- **Language.** Search each `SKILL.md` for "Italian" and for the Italian strings (report templates, option labels, notification texts) and replace them with your language. Everything else is English.
- **Paths.** `diagnosing-bugs-plus` cites `~/.claude/skills/...` by absolute path; keep the install location or edit the references (`plus-anchors-test.sh` and `routine-lint.sh` check them).
- **Scripts.** The routine skills call scripts in `~/.claude/scripts/` through `allowed-tools`; if you rename a script, update the frontmatter, the skill body and the script tests together.
- **Chat bridge.** Milestone and notification lines apply only when the matching tool exists; with none they are skipped. Voice, phone (`device.sh`) and Telegram parts are optional.
- **Cost knobs.** Model choices per agent (cheapest for research and log reading, middle for code and judgment, strongest only for supervision and risky review), parallelism, RAM and disk thresholds, and the 50-line review threshold are all written in the skill text and the profile.
- **Keep your own skills small.** Prefer a model-invoked skill only when the model must reach it on its own; otherwise `disable-model-invocation: true` costs no context (see `writing-for-agents`).
