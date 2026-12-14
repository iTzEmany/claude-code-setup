# Kickoff document templates
Skeletons: a section without real content is dropped. Short sentences, lists, tables. Documents link to each other instead of repeating. Profile template: `~/.claude/skills/pilot/profile-template.md`.
New projects use these English names; an existing project keeps its own (use whichever name it already has, e.g. `00-visione.md`).

## docs/00-vision.md
```markdown
# Vision — <project>
**In one sentence:** <what it does, for whom, why>
## Problem
## Users
| Who | Need | Where and how used |
|---|---|---|
## Success criteria
- <measurable: number, time, observable behavior>
## What it is not
- <what could be confused with the project and stays out>
```

## docs/01-requirements.md
```markdown
# Requirements
Priority: **I** essential · **U** useful · **R** deferrable (after v1).
| ID | Requirement | Priority | Acceptance criterion (verifiable) | Phase |
|---|---|---|---|---|
| R-01 | … | I | <given X, does Y within Z> | 1 |
## Non-functional requirements
| ID | Requirement | Measure |
|---|---|---|
| NFR-01 | … | <e.g. starts < 2 s> |
## Out of scope
- <what, why> — IDs are never reused: a removed requirement stays, priority "removed", with the reason.
```

## docs/02-stack.md
```markdown
# Stack
Versions verified on <date> from <sources>.
| Component | Choice | Version | Why | Rejected alternatives |
|---|---|---|---|---|
## Commands
| What | Command |
|---|---|
| install · run · targeted tests · static · full suite · build | … |
**Dependency policy:** <which are added without asking (license, size, upkeep)>.
```

## docs/03-architecture.md
```markdown
# Architecture
## Components
| Component | Responsibility | Depends on | Folder |
|---|---|---|---|
## Main flows
<1–3 flows, step by step or mermaid>
## Data
<entities, where they live, who writes them>
## Invariants
- <rules the code must never break: boundaries, security, data format>
## Where new code goes
- <type of change → folder/module>
```

## docs/04-constraints-and-risks.md
```markdown
# Constraints and risks
## Constraints
| Constraint | Detail | Consequence for the project |
|---|---|---|
<platforms, hardware, budget, schedule, privacy, licenses, offline, accessibility>
## Risks
| ID | Risk | Probability | Impact | Mitigation | Alarm signal |
|---|---|---|---|---|---|
| K-01 | … | medium | high | … | … |
```

## docs/decisions.md
```markdown
# Decisions
Register of every choice, the user's or taken autonomously. A changed decision is never deleted: a new one supersedes it.
New rows (from /pilot too): same columns. Agents write `D-?`; `commit-task.sh` assigns the number (the max between the file and origin/<base>, plus one). Who = user or autonomy.
| ID | Date | Question | Choice | Alternatives | How to revert | Who |
|---|---|---|---|---|---|---|
| D-? | YYYY-MM-DD | … | … | … | … | user |
```

## docs/action-plan.md
```markdown
# Action plan
Phase state: todo · in progress · done. A phase closes only with verified criteria; each step is a small PR.
## Phase 1 — <name>
State: todo · Requirements: R-01, R-04 · Depends on: —
**Goal:** <what works at the end, from the user's view>
**Visual spec:** <if it changes what the user sees: chosen `docs/mockups/…` file and its D-?>
**Steps:** 1. <logical change> — <files or modules touched>
**Completion criteria:**
- [ ] <verifiable behavior> — `<command that proves it>` · targeted tests and CI green
**Manual checks (user):** <if needed: device, what to look at>
```

## docs/handoff.md
```markdown
# Handoff
Updated: <date> · State: <one line>
## Next session
Start prompt: `/pilot` (next open phase)
## Next goals
1. <phase or goal> — recommended because …
## Your turn
- [ ] <device: command to paste — why>
## Good to know
- <what is not elsewhere: traps, pending decisions>
```

## docs/CODING_STANDARDS.md (≤ 40 lines)
```markdown
# Coding standards
Read by the reviewer: every line applies to every diff. A bug class seen twice becomes a line here (or a profile fast check if a grep finds it).
## Recurring bug classes
- <class>: <one-line example, e.g. "off-by-one in pagination: `slice(0, n-1)`">
## Environment assumptions
- <what the code may assume: OS, versions, timezone, locale, paths, network>
```

## docs/gotchas.md
```markdown
# Gotchas
Traps found while working; one row each, newest last.
| Name | Symptom | Since |
|---|---|---|
| <trap> | <what breaks, how it shows> | YYYY-MM-DD |
```

## docs/flaky.md
```markdown
# Flaky tests
Read by /pilot and github-ci: a listed test is rerun once on red; at Reds ≥ 2 it becomes a "stabilize" step (root fix, never a longer timeout or a skip). Remove the row once fixed.
| Name | Symptom | Since | Reds | Last |
|---|---|---|---|---|
| <test name> | <how it fails, OS> | YYYY-MM-DD | 1 | YYYY-MM-DD |
```

## CLAUDE.md (≤ 60 lines)
```markdown
# <project>
<one sentence: what it is and for whom>
## Commands
<install, run, targeted tests, static, full suite, build>
## Documents
- `docs/00-vision.md` … `docs/04-constraints-and-risks.md`, `docs/decisions.md`, `docs/action-plan.md`, `docs/handoff.md`, `docs/CODING_STANDARDS.md`
- Autonomous routine profile: `.claude/pilot.md`
## Invariants
<the 3–7 key rules of the architecture document, in full>
## Project rules
<prohibitions, risk areas, commit and document language, devices>
```

## docs/ideas.md
```markdown
# Ideas
Written by /ideas. Status: proposed · chosen · discarded · in development · done. IDs never reused; chosen ideas continue with `/kickoff feature I-xx`.
| ID | Kind (baseline/gap/new) | Title | Why | Value | Effort | Status | Date |
|---|---|---|---|---|---|---|---|
| I-01 | gap | … | … | high | S | proposed | YYYY-MM-DD |
## I-01 — <title>
**Problem:** <what the user cannot do or suffers>
**Use cases:** <2–3 one-liners>
**Where in the app:** <screens, menus, entry points>
**Acceptance:**
- <verifiable behavior>
- <verifiable behavior>
- <verifiable behavior>
```
