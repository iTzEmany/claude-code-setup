# Refactor plain-ids — target (confirmed by the owner, round 3, 2026-12-14)

## 1. Chat rule (claude/CLAUDE.md, user-facing text section)
- **Say what it is.** The first time a message cites an ID (D-, R-, K-, I-, F-, FE-, B/G/N), a phase, a step or a PR, add its short title, rendered briefly in Italian from the doc title: «D-48 (la copia vendorizzata resta intatta)», «step 3b (titolo)», «PR #70 (titolo)». Documents and agent reports keep English titles. Later mentions in the same message: bare. No title known: say what it is in ≤ 8 words.
- **Jargon.** Internal terms (`~/.claude/skills/kickoff/glossary.md`) and technical terms: avoid them, or gloss in ≤ 3 words when the owner must decide or act on them. Otherwise leave them out.
- **Questions.** Every option readable without opening a document. Context needed to answer goes inside the `ask` questions (briefly) or in text after the call, never only in text before it.
- **Agent reports and script lines** are translated, not pasted: no raw table rows, no internal tokens (RESULT, WAITING, holder).

## 2. Title formats (templates.md)
- Decision: `Question` = `Area: title` (≤ 8 words), e.g. `Naming: /obiettivo becomes /pilot`.
- Requirement, risk: new `Title` column (≤ 8 words) after `ID`.
- Idea: unchanged (`## I-01 — <title>` already has one); /ideas shows `B2 → I-03 (title)`.
- F-NN, FE-NN: skeletons of analysis.md and features.md added to templates.md; the title field already exists.
- Legend line under each document's H1: `IDs: R-NN requirement · K-NN risk · D-NN decision · I-NN idea · F-NN refactor finding · FE-NN feature (glossary: ~/.claude/skills/kickoff/glossary.md)` (only the prefixes the document uses).
- Docs writing rule: first citation of an ID in a section carries the title.

## 3. Glossary (claude/skills/kickoff/glossary.md, live at ~/.claude/skills/kickoff/glossary.md so every project can read it; ≤ 30 lines: term · one line · where defined)
- phase / step: a block of the action plan / one small PR inside it · docs/action-plan.md
- wave: tasks of one step run in parallel by /pilot · claude/skills/pilot/SKILL.md
- implementer: agent that writes the code and tests of one task · claude/agents/implementer.md
- reviewer: agent that reviews a diff before commit · claude/agents/reviewer.md
- breaker: agent that tries to break what was just built (mutations, hostile use) · claude/agents/breaker.md
- mutant / surviving mutant: a deliberate code change; it survives when no test notices · breaker.md
- heavy: a build or test queued so only one runs at a time (`watch.sh --heavy`) · claude/scripts/watch.sh
- profile: per-project /pilot settings, `.claude/pilot.md` · templates.md
- handoff: `docs/handoff.md`, where the next chat resumes · templates.md
- FILE / state file: a skill run's own status file under `~/.claude/pilot/` · kickoff, refactor SKILL.md
- KO / KR: shorthand for `kickoff.sh` / `kickoff.sh refactor` inside the skills · kickoff, refactor SKILL.md
- Net (safety net): tests written before a refactor to pin today's behavior · refactor SKILL.md round 4
- characterization test: a test that records current behavior, defects included · refactor SKILL.md
- milestone: a /pilot progress notice on Telegram (PR opened, CI red, merged, phase done, blocked) · pilot SKILL.md
- Your turn: section of the /pilot state with what only the owner can do · pilot SKILL.md
- notebook: diagnosing-bugs-plus's running log of hypotheses and evidence · diagnosing-bugs-plus SKILL.md
- worktree: a second checkout of the repo on its own branch · git
- isolate.sh: runs an app with fake HOME/config so real data is untouched · claude/scripts/isolate.sh
- seed: the random seed breaker prints so a run can be repeated · breaker.md
