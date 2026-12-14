---
name: refactor
description: "Plan a refactoring of an existing project, all of it or a part (the user chooses), through specialized types: ui (design without AI slop, accessibility, performance, .html mockups), structure (architecture, dead code, smells, duplication), features (duplicate, contradictory or useless features: keep, merge, remove, rethink), data (schema, migrations, data-loss paths), deps (vulnerable, outdated, redundant libraries), docs (decisions, architecture and agent docs drifted from the code), flows (steps and missing states in frequent tasks), platform (background, battery, permissions, lifecycle), build (build and CI time, flaky tests, artifact size, release), copy (texts, terminology, translations). Every type scans first, proposes problems by priority, interviews the user round by round, then writes analysis, decisions and phases into the action plan for /pilot. Resumes after a compaction. Typed by the user only."
argument-hint: "[types: ui,structure,features,data,deps,docs,flows,platform,build,copy | all] [scope: folders, screens, modules] | status | resume | cancel"
disable-model-invocation: true
allowed-tools: Bash(~/.claude/scripts/kickoff.sh refactor *)
---

# Refactoring plan

Arguments: `$ARGUMENTS`
Talk to the user in Italian; everything you write for agents and files is English (user-facing text of the product excepted).
`KR` = `~/.claude/scripts/kickoff.sh refactor` · per-type instructions: `~/.claude/skills/refactor/types.md` (read the sections of the chosen types at round 0, and again after a resume) · document templates: `~/.claude/skills/kickoff/templates.md` · routine scripts: `~/.claude/scripts/`

Sister of `/kickoff`: same round-by-round interview and documents, on code that already exists. **Product code does not change here**: you write analysis, mockups, decisions and the plan; `/pilot phase N` runs the refactoring.

## Arguments
- `status` → `KR status` and stop.
- `resume` → `KR start`, reread FILE, continue from the first round not done.
- `cancel` → `KR close CANCELLED` and stop.
- empty or other text, a refactor IN PROGRESS → ask: resume it, or archive it and restart (`KR new`).
- empty or other text, none open → new refactor; the text gives type and scope (round 0).

## Fixed rules
Rules 1–7, 9 and 10 of `/kickoff` apply (`~/.claude/skills/kickoff/SKILL.md`, read only §Fixed rules): FILE is the handoff, on disk at once, research in subagents with short summaries, questions in the global CLAUDE.md format (numbered options in text; AskUserQuestion only without Telegram), every choice in the decisions file, verify never recall, what exists stays (use whichever document names the project already has; Italian projects keep `decisioni.md`, `03-architettura.md`), off the machine only with a yes, interruptible (here with `/refactor resume`). In addition:
1. **Behavior does not change.** A refactoring improves structure, look, accessibility or speed; what the user can do stays the same, except what the user explicitly chooses to change (recorded in the decisions file as a behavior change). Types `features`, `data`, `deps` and `flows` exist to propose such changes: each one is a behavior change the user approves one by one in round 2.
2. **Scan first, then ask.** The user may not know what to ask: you propose the problems found, by priority, with the why in plain words. Every question comes from a concrete finding (file, screen, number), never a generic list.
3. **Findings with proof.** Each has `file:line` or the screen, the measure if any, and the concrete harm (possible bug, slowness, excluded user, cost of change). No personal taste passed off as a problem.
4. **UI and style choices go through `design-taste-frontend`** (load it with the Skill tool). Mockups are self-contained local `.html` files (local CSS and images, no mandatory CDN) in `docs/mockups/<name>/`, opened with `xdg-open`; never Artifacts, never /tmp. Screenshots: `~/.claude/scripts/shot.sh <file.html> <out.png>` (one composite sheet; read the sheet). Give the absolute path of each mockup.
5. **Skills really loaded.** Subagents read the `SKILL.md` of the skills named below and follow them; if one is missing they say so in the report and you tell the user the install command (§Skills), without installing it yourself.

## Skills
| Area | Skill (in `~/.claude/skills/` or plugin) | Install if missing |
|---|---|---|
| Anti AI slop design | `design-taste-frontend` (taste-skill v2) | `npx skills add https://github.com/Leonxlnx/taste-skill --skill design-taste-frontend -g -a claude-code -y --copy` |
| Accessibility (WCAG 2.2) | `accessibility` (addyosmani/web-quality-skills) | `npx skills add https://github.com/addyosmani/web-quality-skills --skill accessibility -g -a claude-code -y --copy` |
| Performance (Core Web Vitals, Lighthouse) | `web-perf` (cloudflare/skills) | `npx skills add https://github.com/cloudflare/skills --skill web-perf -g -a claude-code -y --copy` |
| Catalog refactoring (smells, Fowler) | `refactoring-patterns` (wondelai/skills) | `npx skills add https://github.com/wondelai/skills --skill refactoring-patterns -g -a claude-code -y --copy` |
| Repo audit (bugs, load, what to remove) | `ponytail:ponytail-audit` (plugin) | active |
| Silent errors, types, duplication | agents `pr-review-toolkit:silent-failure-hunter`, `type-design-analyzer`, `code-simplifier` (plugin) | active |

Notes: taste-skill uses headless Chrome, downloads images from open archives (network: ask for a yes, rule 9) and costs many tokens; use it only in ui rounds 1 and 3. Accessibility and performance skills are web-minded: on Android, desktop and CLI apply the principles (contrast, target size, screen reader, keyboard, startup, jank, memory) with the platform's tools.

## Subagents
Pass `model` only to agents without one in their definition (Explore, general-purpose); omit it for implementer, reviewer, breaker, test-strategist, github-ci. Independent scans start together (at most 3 at a time, in waves when more types are chosen), read-only.

| Work | Who | model |
|---|---|---|
| Scope map (round 0) | `Explore` | haiku |
| Scan per type and area | general-purpose with the area's skill | sonnet, unless `types.md` names another |
| Silent errors, types | `pr-review-toolkit:silent-failure-hunter`, `type-design-analyzer` | from their file |
| `.html` mockups | general-purpose with `design-taste-frontend` | sonnet |

## Rounds
Each round: **prepare**, **ask**, **write**. `<name>` is a short slug of the refactor (e.g. `ui-onboarding`, `structure-core`). Formats of the decisions file, action plan and handoff: those of `templates.md`.

### 0. Starting point
1. **Folder**: as point 1 of `/kickoff` round 0 (state follows the session's folder).
2. `KR start` → print FILE. Use it from here on.
3. **Type and scope** from `$ARGUMENTS`; ask for what is missing: types (multi-select, one or more of those in `types.md`, or `all`); scope (whole repo, folders, modules, screens). Scope options come from the map of point 4, so launch it first.
4. **Map**: `Explore` (haiku, ≤ 40 lines): stack and versions, platforms (web, Android, desktop, CLI, API), structure and size of parts, run, test and build commands, existing test coverage, documents (`docs/`, ADRs, `CLAUDE.md`, profile `.claude/pilot.md` or legacy `.claude/obiettivo.md`), codegraph present. Plus the **Map** items of each chosen type in `types.md`.
5. **Base documents**: if the decisions file or action plan is missing, create it from `templates.md`; if the profile is missing, say so: `/pilot` will ask at first start (or `/kickoff` on existing code).
6. In FILE: `mode: <types> — <scope> — <name>` at the top of "Resume".

### 1. Scan → `docs/refactor/<name>/analysis.md`
**Prepare** (parallel subagents, each with one area of the scope and a report ≤ 40 lines in the finding format below):
- the **Scan** of each chosen type in `types.md`, split by area of the scope when large.
- Finding format: `F-NN · area · title · where (file:line or screen) · proof (measure or excerpt ≤ 2 lines) · harm · impact H/M/L · risk H/M/L · cost S/M/L · one-line proposal`.

**Write** `analysis.md`: scope and baseline measures on top; findings by priority (high impact and low cost first; high risk lowers priority when tests are missing); 2–3 lines of summary per area. F-NN IDs are never reused.

**Ask**: show the 10 most important findings in chat (≤ 15 lines) and ask whether the diagnosis fits, with "manca qualcosa che ti dà fastidio" among the options: what the user adds becomes a finding (with a targeted scan if needed).

### 2. Goals and untouchables → `analysis.md` ("Choices"), decisions file
- **Features first**, if chosen: its **Goals** in `types.md`.
- **Ask**: which findings to tackle (multi-select per area, at most 4 per question, recommended first); the target (code quality, speed, accessibility, look, ease of adding features); how bold (touch-ups | restructure by parts | rewrite a module); what is **not** touched (public APIs, saved data formats, URLs, screens, behavior users know, dependencies); constraints (no new dependencies, compatibility with versions or devices, timing). For each chosen finding with several possible solutions, ask which.
- **Write**: findings chosen, deferred (with why) and dropped; untouchables; every choice in the decisions file.

### 3. Direction → `analysis.md` ("Target"), `docs/mockups/<name>/`
- The **Direction** of each chosen type in `types.md`; ask for confirmation of each and record it in the decisions file.

### 4. Safety net → `analysis.md` ("Net")
- **Prepare**: for each touched part, which tests exist and which behaviors are uncovered (`test-strategist`, with the scope and chosen findings).
- **Ask** and **write**:
  - the **characterization tests** to write before touching code (they pin today's behavior, known defects that are not fixed included), plus the tests in the **Net** of each chosen type;
  - the **target metrics** with thresholds, each with the command that measures it, from the **Net** of each chosen type;
  - what "behavior unchanged" means here (same tests green, same CLI output, same URLs).

### 5. Plan → action plan, handoff
- **Prepare**: new phases in the action plan, after the existing ones (before unstarted ones only if the user chooses). The first phase of each area is the safety net (characterization tests and baseline measures recorded); then findings by priority (across types, in the order given at the top of `types.md`), one small PR per step, each with the F-NN it closes and the mockup it follows (the first visual phase cites its path). Each phase has completion criteria with the proving command (round 4 metrics). The last phase compares final measures with the baseline.
- **Ask**: show the plan in chat (≤ 15 lines) and ask if it is right, likeliest edits as options.
- **Write** the action plan and the handoff with the prompt `/pilot phase N` and, under "Good to know", the paths of `analysis.md` and the mockups.

### 6. Closing
1. **Check**: every chosen finding sits in a step; every phase has criteria with a command; every mockup is approved and recorded; untouchables are in the decisions file; no open choice that `/pilot` would have to make alone.
2. **Commit** documents and mockups (and what the **Closing** of a chosen type adds) in the profile's mode: branch `docs/refactor-<name>` from `origin/<base>`, PR and `~/.claude/scripts/pr-wait.sh --merge <pr> <CI estimate>` in background (existing remote); in local mode just the commit; commit via `~/.claude/scripts/commit-task.sh` so `D-?` gets numbered. Message `docs: refactor plan <name>`.
3. `KR close`.
4. **Final message** (short, Italian): findings found and chosen; mockups (absolute paths); phases added; decisions taken in autonomy; missing skills with install command; next step: a new chat in the project folder with `/pilot phase N`.
