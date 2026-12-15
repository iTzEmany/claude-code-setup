# Refactor plain-ids — analysis

## Scope
Types: copy (text Claude writes to the owner: chat, Telegram mirror, questions, reports) and docs (record templates and this repo's docs).
Scope: everything that produces text for the owner: `claude/CLAUDE.md`, skills (pilot, kickoff, refactor, ideas, detective, diagnosing-bugs-plus), agents' report formats, scripts whose output Claude relays, `claude/skills/kickoff/templates.md`, `docs/`.
Owner constraint: output stays concise; token saving matters (no verbose expansions).

## Baseline (last 30 days of transcripts, all projects, 2026-12-14; heuristic: no "(", ":", "—", "=", "è/sono" within 40 chars after the token)
- 10411 assistant text blocks.
- Record IDs (D/R/K/I/F/FE-n, B/G/N+digit): 2116 tokens in 799 blocks, 1785 bare (84%).
- "fase/step N": 3314 in 2182 blocks, 2819 bare (85%).
- "PR #N": 1634 in 1509 blocks, 1172 bare (72%).
- Bare record-ID citations inside this repo's docs: decisions.md 96, 01-requirements.md 59, action-plan.md 31, 04-constraints-and-risks.md 22, 03-architecture.md 14, handoff.md 5.
- No rule anywhere asks to explain an ID or a technical term; no glossary; no ID legend.

## Findings by priority
F-01 · rule · No "say what it is" rule for owner-facing text · claude/CLAUDE.md:30-35 · `Updates: a short message ... (what's done, what's next, tests/CI)`; baseline 84%/85%/72% bare · owner gets "D-12", "step 3b", "PR #38" with no meaning · H · L · S · one global rule: first mention of an ID/phase/step/PR in a message = ID + short title as written in the docs; later mentions bare; jargon glossed only when the owner must act or decide on it.
F-02 · rule · Question options not required to be self-contained · claude/CLAUDE.md:29 (and the `ask` sentence) · `Write the question as terminal text: context, numbered options` · options like "K-2, K-5" force a doc lookup · H · L · S · each option readable alone; IDs always with title.
F-03 · docs · Decision rows have no citable title · templates.md:81-83, docs/decisions.md:3-9 · `Question` column holds a 1-word area ("Setup", "Naming", "Models") · "D-48" can only expand to "Skills": the F-01 rule has nothing to cite · H · L · S · Question becomes a ≤ 8-word title (`Area: title`); backfill this repo's rows.
F-04 · docs · Requirement and risk rows have no short title · templates.md:23-25, :71-73; 01-requirements.md:9, 04-constraints-and-risks.md:14-16 · rows start with a long sentence · expanding R/K costs a sentence each time · H · L · S · Title column (≤ 8 words); backfill this repo.
F-05 · pilot · Final message, milestones, blocked-step question cite IDs/steps bare · claude/skills/pilot/SKILL.md:89,141,148,157,159 · `Final message in Italian: merged PRs, tokens (...), "Your turn" ..., autonomous decisions` · the most important recap is the least readable · H · L · S · point to the global rule; final message lists `PR #n title`, `D-xx title`, one line each.
F-06 · kickoff · Round summaries and multi-selects use R-/K- IDs · claude/skills/kickoff/SKILL.md:84,108,166 · `Then risks: one multi-select with the top 4` · owner picks "K-2, K-5" blind · H · L · S · each option `K-02 title`.
F-07 · refactor · Findings shown in chat by F-NN without the rule to print the title · claude/skills/refactor/SKILL.md:72,76,91,98 · `show the 10 most important findings in chat (≤ 15 lines)` · owner picks findings blind · H · L · S · chat line = F-NN + title + one-line harm (title field already exists).
F-08 · ideas · B1/G1/N1 chat labels, then I-NN in the file, no mapping shown · claude/skills/ideas/SKILL.md:37-45 · `replies like «B2 N1»` then `/kickoff feature I-03` · two names for one idea; "I-03" never shown next to "B2" · H · L · S · B/G/N legend in the first line of the question; each line `B2 · title — why`; step 6 prints `B2 → I-03 title`; commands carry the title.
F-09 · script · pilot step and resume lines are bare numbers / raw table rows · claude/scripts/pilot.sh:178, claude/scripts/pilot-stop.sh:76-80 · `echo "step $n: $st${pr:+ ($pr)}"`; `$next` = raw row `| 3b | ... |` · the most pasted status line · H · L · S · print the step title (row cell already scanned) and `PR #n`; strip `$next` to `step <n> <title>`.
F-10 · script · pr-wait lines: bare PR number, `2x/3x` tokens · claude/scripts/pr-wait.sh:48-201 (`say()`) · `PR $pr: waiting (estimate N min: diagnosis at 2N, stop at 3N ...)` · every wait ends with a pasted line · H · M (RESULT tokens are parsed by skills, pinned by pr-wait-test.sh:26-36) · M · fetch the PR title once into `say()`; keep RESULT tokens unchanged.
F-11 · docs · Action-plan steps have no handle; phase headings are long · templates.md:90-94, docs/action-plan.md:4,23,34,58,60 · "Phase 4 — diagnosing-bugs-plus, detective's strengths in code-bug diagnosis (kickoff 2026-12-14)" · "step 5 of phase 4" needs the plan open · M · L · S · each step gets a ≤ 8-word label; heading = short name, date on the State line.
F-12 · agents · Report formats carry decisions/bugs/PRs without titles · claude/agents/implementer.md:18-20, breaker.md:40-55, github-ci.md:30 · `the orchestrator records it as D-?`; `PR #<n> · cause: ...` · the orchestrator pastes them · M · L · S · decisions and bugs get a ≤ 6-word title; `PR #n "title"`.
F-13 · detective / diagnosing-bugs-plus · Reports cite hypotheses H1.., "phase 1–5", unexplained terms · claude/skills/detective/SKILL.md:52, claude/skills/diagnosing-bugs-plus/SKILL.md:35 · `write in the chat, Italian, ≤ ~15 lines` · report is a puzzle for a non-specialist · M · L · S · first line = cause in plain words; technical term glossed on first use.
F-14 · docs · No legend of ID prefixes; "R" also means priority "deferrable" · templates.md:22 and whole file · no section explains R-/K-/D-/I-/F- · M · L · S · 1-line legend at the top of each generated document.
F-15 · docs · Bare ID citations inside docs · counts in Baseline · 03-architecture.md:35 `requirements R-30–R-40; delivers R-27 ... (D-48)` · reader opens another file per ID · M · L · M · writing rule: first citation in a section carries the title.
F-16 · docs · No glossary of internal jargon · grep: none · wave, breaker, heavy, profile, FILE, KR, net used undefined (e.g. claude/skills/refactor/SKILL.md:19,25; docs/03-architecture.md:57,59) · M · L · S · `docs/glossary.md` (≤ 30 lines), linked from CLAUDE.md "Documents".
F-17 · skill · F-NN / FE-NN formats live outside templates.md · claude/skills/refactor/SKILL.md:68, types.md:29 · templates.md has no F-/FE- · M · L · S · analysis.md and features.md skeletons in templates.md with the legend.
F-18 · script · commit-task numbering line · claude/scripts/commit-task.sh:113-128 · `numbered up to D-$((max+1))+` · "D-11+" odd, no title · L · L · S · print each new number with its title.
F-19 · script · watch.sh / device.sh jargon relayed · watch.sh:86-161 (`WAITING behind`, `holder`), device.sh:47-137 (bare serial) · tokens are loop contracts (watch-test.sh:13-25) · L · M · S · no script change: the F-01 rule makes Claude translate them.
F-20 · rule · Context text written right before an `ask` call can be lost before the mirror sees it · ~/.claude/projects/<claude-setup>/f980c786-….jsonl: the two long context texts before an ask in this session ("La mappa è pronta…", "Le analisi sono finite…") are absent from the transcript (message output_tokens 1098 vs ~270 recorded), short ones are present; mirror .pos = file size, so the mirror processed everything it had · owner never received the round-1 diagnosis; claude/CLAUDE.md Telegram rule says "context goes before the call" · H · L · S · rule: context the owner needs to answer goes inside the ask questions (short) or in a text after the ask; root cause in Claude Code to be diagnosed separately (/detective).

Dropped: hook deny texts (agent-facing, the owner does not read them); telegram-mirror (other repo, has no ID→title mapping).

## Summary per area
- Rules (CLAUDE.md): the root cause; one rule + question line fixes most volume at zero test cost (F-01, F-02).
- Records/templates: without short titles the rule has nothing cheap to cite (F-03, F-04, F-11, F-14, F-17).
- Skills: final messages and multi-selects are where IDs hurt most (F-05..F-08, F-13).
- Scripts/agents: the most pasted lines (step, PR) can carry the title themselves (F-09, F-10, F-12); the rest is covered by the rule.

## Choices (round 2, owner, 2026-12-14)
- Chosen: F-01, F-02, F-20 (rules); F-05, F-06, F-07, F-08 (routine skills); F-13 (detective, diagnosing-bugs-plus); F-12 (agent reports); F-03, F-04 (short titles; decisions use `Area: title` in the Question column, requirements/risks get a Title column); F-14, F-17 (legend, F/FE templates); F-15 (titled first citation in docs); F-16 (docs/glossary.md + chat rule); F-09, F-10, F-18 (scripts).
- Backfill: this repo's decisions, requirements and risks now; other projects when /pilot or /kickoff next touch them.
- Chat rule size: title ≤ 8 words on first mention in a message, later bare; technical terms glossed only when the owner must decide or act.
- Deferred: F-11 (step labels, shorter phase headings): not chosen.
- Dropped: F-19 (watch.sh/device.sh jargon: covered by the chat rule, tokens are loop contracts).
- Untouchables: ID formats and numbers, file names, machine-read tokens (RESULT, WAITING, END exit, STOPPED), skill behavior. Boldness: touch-ups (wording, templates, small script output changes).
- F-20 root cause (Claude Code not persisting long text before a tool call) is out of scope: owner may run /detective.

## Target
See `target.md` (chat rule, title formats, glossary list), confirmed by the owner in round 3.

## Net (round 4)
Characterization tests, written before any script change (test-strategist, 2026-12-14):
- `claude/scripts/pilot-test.sh`: `[ "$(P step 1 done "#70")" = "step 1: done (#70)" ]` (nothing pins the printed line today; calls go to /dev/null); stop-hook reason contains `restart from ` + the in-progress row, plus an all-steps-done case pinning the fallback "the first step not done" (today only `.decision == block` and the substring "write the test" at :31-35, :170).
- `claude/scripts/pr-wait-test.sh`: stub gains `*title*) echo "My title" ;;` before its `*)` branch, which must not touch `views` (else `chk "$(wc -l <views)" 2` breaks); gh-failure path (`$t/nogh`: `pr view` exits 1) asserts `gh not responding` and `RESULT STOPPED` rc 5. Never assert the `date +%T` prefix: grep -E only.
- `claude/scripts/commit-task-test.sh`: `grep -qF 'numbered up to D-10+' <<<"$LAST"` after :57.
New-behavior tests (with each script step): step line with title and `PR #70`, plus a no-PR row (ids like 3b, 1.9.1 still match); stop reason `restart from step 1 write the test` with no `|` and no 200-char cut; pr-wait lines `PR #7 "My title"`, bare `PR #7` when the title call fails, RESULT unchanged; commit-task prints each `D-n Area: title` for a two-row batch and handles a one-cell row.
Text edits: `bash claude/scripts/routine-lint.sh` and `bash claude/scripts/plus-anchors-test.sh` stay green (do not rename the pinned headings of diagnosing-bugs, detective SKILL.md, sweep.md, notebook.md); RESULT tokens stay named in the skills.

Target metrics (command: `python3 -I bin/bare-ids.py --days N`, written in the first phase with a fixture self-check; heuristic: no "(", ":", "—", "=", "è/sono" within 40 chars after the token):
- baseline (30 days to 2026-12-14): record IDs 84% bare, "fase/step N" 85%, "PR #N" 72%.
- target after ≥ 7 days of use with the new rules (`--days 7`): record IDs ≤ 20% bare, step/phase ≤ 30%, PR ≤ 30% (superseded below).
- Re-measured with `bin/bare-ids.py` (2026-12-15, `--days 30`, 10423 blocks): record IDs 1197/2168 bare (55%), step/phase 1545/3648 (42%), PR 646/1634 (40%). Totals match the 2026-12-14 run (PR 1634 = 1634), the bare share does not: the ad-hoc script behind 84/85/72 was not kept and no single window reproduces it (1 char: 92/89/97; 3: 82/70/68; 10: 77/60/63; 20: 69/53/52). This is the baseline from now on.
- Target (same relative cut as the original 84→20, 85→30, 72→30): record IDs ≤ 13% bare, step/phase ≤ 15%, PR ≤ 17% (superseded below).
- Re-measured 2026-12-15 after the phase review, counting only the first mention of each ID per text block (the rule lets later mentions stay bare): record IDs 1129/2017 bare (56%), step/phase 1405/3354 (42%), PR 639/1619 (39%), 10460 blocks. Target: record IDs ≤ 13%, step/phase ≤ 15%, PR ≤ 16%. Window for phase 9: `--since <date of the live pull that includes the rule>` (≥ 7 days of use), not `--days 7`.

"Behavior unchanged" here: every existing `*-test.sh` green with no assert removed; RESULT/WAITING/END exit/STOPPED tokens and exit codes identical; ID numbering identical (commit-task-test.sh :52-68); skills keep their steps, only wording of user-facing text changes.
