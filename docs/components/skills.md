# Skills

Own skills live in `claude/skills/` (linked into `~/.claude/skills/`). Third-party skills are listed at the end, not vendored.
The routine skills (pilot, kickoff, refactor, ideas, retro) and `detective` are `disable-model-invocation: true`: only the user can type them. When one is needed, the main chat prints the full command to paste.

| Skill | Invoked | Arguments |
|---|---|---|
| `pilot` | user only | `[goal \| phase N]`, `status`, `pause`, `resume [file]`; empty = next open phase of `docs/action-plan.md` |
| `kickoff` | user only | `[project idea]`, `feature <description \| I-xx>`, `status`, `resume`, `cancel` |
| `refactor` | user only | `[types: ui,structure,features,data,deps,docs,flows,platform,build,copy \| all] [scope]`, `status`, `resume`, `cancel` |
| `detective` | user only | `<problem>`, or none = list and resume open cases |
| `ideas` | user only | `[focus]` (empty = whole app) |
| `retro` | user only | none (the session to review may be named in the prompt) |
| `diagnosing-bugs` | model or user (no `disable-model-invocation`) | none; triggered by "diagnose", "debug this", broken/slow reports |
| `diagnosing-bugs-plus` | model or user (no `disable-model-invocation`) | none; triggered by regressions, suspected dependencies, flaky or non-evident bugs, unexplained /pilot red, detective handoff |
| `writing-for-agents` | model or user | none; triggered when editing skills, `AGENTS.md`, `CLAUDE.md` |
| `reading-documents` | model or user | none; triggered when a task needs a .docx/.pptx/.xlsx/.xls/.msg/.epub/.html or long text-only PDF |

## pilot
Purpose: carries one goal to merged PRs autonomously after a single up-front interview. Opus supervises, Sonnet agents execute.
- `allowed-tools`: only the routine scripts (pilot, watch, pr-wait, cleanup, costs, commit-task, on-base, isolate, shot, device, free-port).
- A project can override it with `.claude/skills/pilot/SKILL.md` (or legacy `obiettivo`); "Roles and models", "Subagent budget", "Cleanup" still apply.
- Flow: 1 Start (`pilot.sh new`, read profile `.claude/pilot.md`, checks, start interview, mockups first if visual) → 2 Goal plan (done criterion, steps = one small PR each) → 3 Step cycle (branch; test-strategist; step plan; architecture review of the plan; waves of implementers; wave commit; reviewer + breaker in parallel; one fix round; step check; PR; `pr-wait.sh --merge`; close and cleanup) → 4 End of phase (haiku runs completion commands, architecture review, breaker phase mode, cleanup) → 5 Time and loops (`watch.sh` deadlines) → 6 Decisions during execution → 7 User needed → 8 End of goal (docs, token report via `costs.sh`, `pilot.sh close`).
- Step 9 "Step check" holds the flaky rule: a test in `docs/flaky.md` is rerun once and its Reds bumped; at Reds >= 2 it becomes a "stabilize" step.
- Agents: implementer, reviewer, breaker, test-strategist, github-ci, plus `Explore` and general-purpose (haiku). Skill dependencies: `design-taste-frontend` (visual goals), `diagnosing-bugs-plus` (unexplained red).
- Scripts: `pilot.sh` (state), `watch.sh`, `pr-wait.sh`, `commit-task.sh`, `cleanup.sh`, `costs.sh`, `on-base.sh`, `isolate.sh`, `shot.sh`, `device.sh`, `free-port.sh`, `risk-map.sh` (via the profile `coverage` row).
- Hooks involved: Stop (`pilot-stop.sh`, keeps the chat working while status is IN_PROGRESS, lets it stop only with non-empty `## Questions`), `agent-model-guard.sh`, `guard-processes.sh`.
- State: goal file in `~/.claude/pilot/<project>-<hash>/` (Resume, Questions, Your turn, plan, log, `plans/`, `reports/`, `.keep`); project profile `.claude/pilot.md`; docs `docs/action-plan.md`, `docs/decisions.md`, `docs/handoff.md`, `docs/gotchas.md`, `docs/flaky.md`.
- Outputs: merged PRs, decisions rows `D-?` (numbered by `commit-task.sh`), `docs/handoff.md`, token report, Italian final message and push notification.
- Chat output (final messages, milestones, findings, ideas, reports): IDs and steps carry a short title per the global "say what it is" rule; behavior and tokens unchanged.

## kickoff
Purpose: round-by-round interview that writes the documents `/pilot` runs on. Each round: prepare (research in subagents), ask, write.
- Rounds: 0 start (folder, existing code map, idea) · 1 goal and users · 2 requirements (R-xx) · 3 constraints and scope · 4 stack (verified versions) · 5 look (2-3 mockups, only with UI) · 6 architecture and risks · 7 process and autonomy (writes profile, `CLAUDE.md`, `CODING_STANDARDS.md`) · 8 plan and handoff · 9 skills and automations (via `find-skills`) · 10 repo setup (commit, CI via `github-ci`, skeleton via `implementer`).
- Feature mode (`feature <desc | I-xx>`): rounds 0, 2, 3, 4, 5, 6, 8, 10 only; adds a phase to an existing plan; an idea card becomes `in development`.
- Agents: Explore (haiku), general-purpose (haiku research, sonnet mockups, opus for large architecture draft), implementer, github-ci. Skills: `design-taste-frontend`, `find-skills`.
- Scripts: `kickoff.sh` (state: start, status, close, new). Templates: `claude/skills/kickoff/templates.md` (document formats, decisions table, `analysis.md` and `features.md` skeletons; titles in IDs, legend line under each H1). Glossary of internal terms: `claude/skills/kickoff/glossary.md` (live at `~/.claude/skills/kickoff/glossary.md`).
- State: kickoff file (Resume, Unwritten answers) outside the repo (inferred: same `~/.claude/pilot/` area); outputs in the project `docs/` and `docs/mockups/`.

## refactor
Purpose: plan a refactor of existing code; changes no product code. Sister of kickoff: scan first, propose findings by priority, interview, write analysis, decisions and phases for `/pilot phase N`.
- Rounds: 0 start (types, scope, map) · 1 scan to `docs/refactor/<name>/analysis.md` (findings `F-NN`) · 2 goals and untouchables · 3 direction (mockups for ui) · 4 safety net (characterization tests, target metrics) · 5 plan · 6 closing (PR `docs/refactor-<name>`).
- Types and their instructions: `claude/skills/refactor/types.md` (ui, structure, features, data, deps, docs, flows, platform, build, copy). Behavior does not change unless the user approves it as a recorded decision.
- Agents: Explore (haiku), general-purpose (sonnet scans), test-strategist; plugin agents `pr-review-toolkit:silent-failure-hunter`, `type-design-analyzer`, `code-simplifier`; `ponytail:ponytail-audit`.
- Scripts: `kickoff.sh refactor` (`KR`), `shot.sh`, `commit-task.sh`, `pr-wait.sh`.

## detective
Purpose: generic investigator for problems with the PC, a program, a repo or a service; independent of pilot, kickoff and project docs. Read-only until the report; fixes only on request. Requirements R-01…R-25, R-28.
- Flow: 0 resume (no args) · 1 intake + notebook + guard on · 2 explore (haiku agents: sweep and timeline, known-bug web search, logs) · 3 facts (IS / IS NOT, symptom command) · 4 hypotheses (3–5, falsifiable, written before testing) · 5 verify (counterevidence, max 2 rounds) · 6 report in Italian, guard off · 7 fix on request. Code bug in a repo hands off to `diagnosing-bugs`; third-party bug gets a workaround only.
- Files: `claude/skills/detective/{SKILL.md,sweep.md,notebook.md}` (sweep commands per case type and timeline sources; notebook template).
- Agents: `Explore`/general-purpose on haiku, max 3 at a time, ≤ 40-line summaries.
- Scripts and hooks: `detective-mode.sh on|off` (marker), hook `detective-guard.sh` (denies state changes while the marker exists); `watch.sh --heavy` for long commands.
- State: notebooks `~/.claude/detective/<date>-<slug>.md` (`status: open|solved|abandoned`, kept forever, never committed).
- Outputs: Italian report in chat (Causa, Prove, Sicurezza, Correzione, Aperto); `claude/CLAUDE.md` tells the model to suggest `/detective` for non-code problems.

## ideas
Purpose: when the user is out of ideas. Reads vision, requirements, decisions and the real code; three analyses (missing baseline for the genre, incomplete features via a 10-point use-case checklist, new ideas); user picks; writes `docs/ideas.md` (ids `I-01…`, never reused). Chosen ideas continue with `/kickoff feature I-xx`; tiny gaps go to `/pilot "<line>"`.
- Agents: Explore (haiku), three general-purpose (one haiku, two sonnet). Script: `commit-task.sh` (only if the user asks to commit). Ranked lists use ids B/G/N.

## retro
Purpose: retrospective on a session or on many sessions, proposing changes to the agent environment (navigation, automated checks, coding standards, CLAUDE.md size, tool economy, no-ops, information access). Starts with `writing-for-agents`; runs `guard-denies.sh --days 30` for guard hooks; for token spend uses `usage.sh --days N` and compares with the baseline in `docs/decisions.md`. Outputs: ranked candidates in chat.
Source: third-party, vendored with local edits — Matt Pocock, https://github.com/mattpocock/skills `skills/engineering/retro/` (MIT), upstream change of 2026-12-04. Local differences (3 lines, checked 2026-12-15): points to `usage.sh --days N` and the memory baseline; step-1 wording; the `guard-denies.sh --days 30` step (D-92). Updating from upstream: reapply those lines.

## diagnosing-bugs
Six phases: build a tight feedback loop (the core), reproduce and minimise, hypothesise, instrument, fix with regression test, cleanup. Redacts secrets. `/pilot` uses `diagnosing-bugs-plus` for an unexplained red. Bundled: `scripts/hitl-loop.template.sh`.
Source: third-party, vendored unmodified — Matt Pocock, https://github.com/mattpocock/skills `skills/engineering/diagnosing-bugs/` (MIT), upstream commit of 2026-10-07 (#1209); byte-identical when checked on 2026-12-12; enforced by `claude/scripts/vendored-check-test.sh`. Do not edit: local rules about it (e.g. suggesting `/detective`) go in `claude/CLAUDE.md`. Update: copy the upstream folder over it. Install alternative: `npx skills@latest add mattpocock/skills -a claude-code`.

## diagnosing-bugs-plus
Purpose: hard code bugs. Wraps the vendored `diagnosing-bugs` (read by path, never loaded with the Skill tool) and adds, anchored on its phase titles: intake (good state, reuse of a vendored run, detective handoff), timeline, known-bug search, pre-registered hypotheses (max 2 rounds), counterevidence and an Italian report before the fix. Notebook: `~/.claude/diagnosis/<date>-<slug>.md` (Verdict and status written after the fix is verified; the known-bug result must be in it before the report).
Files cited: `~/.claude/skills/diagnosing-bugs/SKILL.md`, and from `detective/`: `notebook.md`, `sweep.md` (`## repo`), `SKILL.md` (rule 2, Phase 2 (b), Phase 4, Phase 6); `routine-lint.sh` checks these paths exist, `plus-anchors-test.sh` the titles.
Split rule: simple case (clear stack trace into own code, new code) → `diagnosing-bugs`; regression, suspected dependency, flaky or non-evident cause → this skill; switch when all hypotheses are refuted or no loop can be built. Entry points: `claude/CLAUDE.md`, `/pilot` unexplained red, `/detective` code-bug handoff.
Requirements R-30–R-40; decisions D-59–D-64.

## writing-for-agents
Style guide for documents agents read (skills, `CLAUDE.md`): context pointers, the two loads, branches. Companion `SKILL-MECHANICS.md` covers frontmatter and invocation. Used by `retro`, `refactor` docs type.
Source: third-party, vendored unmodified — Matt Pocock, https://github.com/mattpocock/skills `skills/productivity/writing-for-agents/` (MIT), upstream change of 2026-08-19; `SKILL.md` and `SKILL-MECHANICS.md` byte-identical on 2026-12-12 (upstream `agents/openai.yaml` not vendored). Do not edit: local rules go in `claude/CLAUDE.md`.

## reading-documents
Converts office and other text documents to Markdown with `markitdown` (microsoft/markitdown, MIT) before reading them: `Read` cannot open .docx/.pptx/.xlsx/.xls/.msg. Install (not done by install.sh): `uv tool install 'markitdown[docx,pptx,xlsx,xls,pdf,outlook]'` (measured 2026-12-15: v0.1.10, 288 MB). Document extras only: no image captioning, OCR or audio transcription, which call web services (image: an OpenAI-style client; audio: Google's unofficial speech API, `_transcribe_audio.py`). Images stay with `Read`, audio with local `trascrivi.sh`.

## Legacy
`skills/obiettivo/` legacy wrappers: retired 2026-12-12 (no project cites them; D-30). The legacy profile name `.claude/obiettivo.md` is still read by `lib.sh`.

## Third-party skills (not in this repo)
Install, one form everywhere: `npx skills add https://github.com/<owner>/<repo> --skill <name> -a claude-code -y --copy`, plus `-g` for a global install (`refactor`) and without it at project level (`kickoff` round 9). `find-skills` is third-party and keeps its own shorter wording (`owner/repo@skill`).
| Skill | Source | Used for | Own skill that depends on it |
|---|---|---|---|
| `find-skills` | vercel-labs/skills | discover and install skills (`npx skills find`) | kickoff round 9 |
| `design-taste-frontend` | Leonxlnx/taste-skill | anti-AI-slop UI, mockups (headless Chrome, many tokens) | kickoff round 5, refactor ui, pilot visual goals, global CLAUDE.md |
| `accessibility` | addyosmani/web-quality-skills | WCAG 2.2 audit | refactor (ui), kickoff templates |
| `web-perf` | cloudflare/skills | Core Web Vitals, Lighthouse | refactor (ui, build) |
| `refactoring-patterns` | wondelai/skills | Fowler smell catalog | refactor (structure) |

Plugins enabled in `claude/settings.json` (`enabledPlugins` true): `cc-plugin-you-should-know@builtin`, `pr-review-toolkit@claude-plugins-official`, `ponytail@ponytail`. Present but off: frontend-design, rust-analyzer-lsp, claude-code-setup, commit-commands, context7, telegram (all `@claude-plugins-official`). Read a plugin's hooks before installing it.
