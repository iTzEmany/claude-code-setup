---
name: diagnosing-bugs-plus
description: "Diagnose hard code bugs: regressions (\"it used to work\"), a suspected or recently changed dependency, flaky bugs, non-evident causes, an unexplained red in /pilot, a case handed over by /detective, or a `diagnosing-bugs` run whose hypotheses were all refuted or that could not build a feedback loop. Simple cases (clear stack trace into own code, new code) belong to `diagnosing-bugs`."
---

# Diagnosing bugs plus

The vendored `diagnosing-bugs` plus: timeline, known-bug search, pre-registered hypotheses, counterevidence, an Italian report. Talk to the user in Italian; notebook, prompts and commands are English.

## Procedure
Read `~/.claude/skills/diagnosing-bugs/SKILL.md` and follow its phases in order, with the additions below. Never load it with the Skill tool: it would run alone, without them. Additions are anchored on its phase titles.
Questions and Telegram updates: the global CLAUDE.md format (numbered options in text, no AskUserQuestion; short update at the start and end of each step). Inside /pilot, questions, Telegram updates and the report stay in the notebook and the pilot goal file, not to the user.
Redaction: as detective rule 2 (`~/.claude/skills/detective/SKILL.md`): tokens, passwords, emails, ids, PINs, private hostnames become `<REDACTED>` in the notebook, report, agent prompts and web queries.

### Intake (before "Phase 1: Build a feedback loop")
- Does a good state exist (commit, version, date it worked)?
- A `diagnosing-bugs` run already found a loop or hypotheses: reuse them, do not redo them.
- Handed over by detective (notebook path given): continue that notebook, skip the steps whose sections are filled, and start "Phase 1: Build a feedback loop" from the symptom command. It is not yet a loop: wrap it in a red-capable check (an assertion on the symptom) as that phase requires.
- Notebook, unless detective handed one over (also when switching from a vendored run): create `~/.claude/diagnosis/<YYYY-MM-DD>-<slug>.md` with the Write tool (it creates the folder; slug `[a-z0-9-]`, at most 40 characters) from `~/.claude/skills/detective/notebook.md`: drop its comments, ignore fields that do not apply (case types) and its own path line (`~/.claude/detective/...`: the path is this `~/.claude/diagnosis/...`), status `open`. Update it with Edit as facts arrive.

### Timeline (only with a good state; before "Phase 3: Hypothesise", may run right after the intake)
Run the commands of the `## repo` section of `~/.claude/skills/detective/sweep.md` between the last good and the first bad state; add the lockfile diff and the toolchain versions. Short output (`git log --oneline`, `diff --stat`): read it in the main chat. Long: one `Explore` agent with `model: haiku`, returns ≤ 40 lines. Skip the commands that need a remote or an upstream (`git fetch`, `HEAD..@{u}`) when there is none. Remote URLs and tokens never go in the notebook (redact `git remote -v` output). Record in the notebook Timeline. No good state: skip the timeline, write "no good state" there, but still record the exact versions (lockfile, toolchain) in the notebook: the known-bug search needs them.

### Known-bug search (at its triggers; at the latest before a second round of "Phase 3: Hypothesise")
Triggers: the timeline or a stack trace points at a dependency, or all hypotheses of a round are refuted. One `general-purpose` agent with `model: haiku`, prompt template of detective Phase 2 (b) in `~/.claude/skills/detective/SKILL.md`. Versions come from the lockfile or toolchain output, never from memory. It may run in parallel with the vendored phases, but its result must be in the notebook Known bugs section before the counterevidence and the report: wait for the agent's notification (end the turn: it wakes you; never a sleep loop), never conclude with it still running.

### At "Phase 3: Hypothesise"
Each hypothesis gets: a prediction (if X, then...), a refuting test chosen to discriminate between hypotheses, the expected outcome if true. Write all three in the notebook before running any test. The vendored phase says to show the ranked list to the user before testing: show it in the chat (Italian) and proceed without waiting; the user may interrupt or re-rank (as detective Phase 4). Inside /pilot it stays in the notebook.
Refuting tests may change temporary copies, temp venvs or `git worktree`/`git archive` checkouts, never the user's working tree before "Phase 5: Fix + regression test".
A favoured hypothesis still gets a refuting test and at least two real alternatives.
All refuted: run the known-bug search if not run yet, then one second round (notebook section "Hypotheses — round 2") from the new evidence. At most 2 rounds, then the report with what stays open.

### Before "Phase 5: Fix + regression test"
1. Counterevidence: try to refute the winner: what else predicts the same observation, what is not excluded. Record it in the notebook.
2. Report in the chat, Italian, ≤ ~10 lines, cause first in plain words, technical terms glossed on first use (global "say what it is" rule), block modelled on detective Phase 6:
```
Causa: <one or two sentences, plain words>
Prove: <2-4 items: comando -> output ridotto>
Sicurezza: alta|media|bassa — <tests that confirmed it, what is not excluded>
Correzione proposta: <what to change>
Aperto: <only if unsolved: what is left and the next test>
```
Confidence: high only with a confirming test and a failed refutation; medium without a discriminating test; low from timeline or logs alone.
3. Continue with "Phase 5: Fix + regression test" and "Phase 6: Cleanup". After the fix is verified (end of Phase 5, not before), set the notebook Verdict and status `solved` or `open` (a handed-over detective notebook: replace its Verdict and status).

## Implementers
Implementer agents do not run this skill: one that meets an unexplained red reports it to the orchestrator in one line.
