---
name: kickoff
description: "Start a project, new or existing. Runs a round-by-round interview and writes the documentation /pilot runs on (vision, R-xx requirements, verified stack, architecture, constraints and risks, decisions, phased action plan, handoff, CLAUDE.md, CODING_STANDARDS, .claude/pilot.md profile). Builds 2-3 mockup variants when the project or feature has a UI or visual choices. Then proposes skills and automations for approval and sets up repo and CI. Resumes after a compaction. `/kickoff feature <description | I-xx>` runs the same interview for one new feature (or an idea from docs/ideas.md) of a started project and adds it as a new phase. Typed by the user only."
argument-hint: "[project idea] | feature <description | I-xx> | status | resume | cancel"
disable-model-invocation: true
allowed-tools: Bash(~/.claude/scripts/kickoff.sh *)
---

# Project kickoff

Arguments: `$ARGUMENTS`
Talk to the user in Italian; everything you write for agents and files is English (user-facing text of the product excepted).
`KO` = `~/.claude/scripts/kickoff.sh` · document templates: `~/.claude/skills/kickoff/templates.md` · routine scripts: `~/.claude/scripts/`

Interpretation (run `KO status` first):
- `status` → summarize in 3 lines and stop.
- `resume` → a kickoff is IN PROGRESS: `KO start` (resumes it), reread the printed file (first "Resume" and "Unwritten answers"), continue from the first round not `done`. If none, say so and stop.
- `feature <description>` or `feature I-xx` → **feature mode** (§Feature mode); with a kickoff IN PROGRESS ask the question below first.
- empty or other text, kickoff IN PROGRESS → ask: resume it, or archive it and restart (`KO new`).
- empty or other text, no kickoff open → new kickoff; the text is the project idea. Rounds 0–10 in order.
- `cancel` → `KO close CANCELLED` and stop.

## Fixed rules
1. **The state file (FILE) is the handoff.** At the end of a round update it: round `done`, files written, "Unwritten answers" emptied, "Resume" holding the next action. After a compaction: `KO status`, reread FILE, read **only** the documents the next round needs.
2. **On disk at once.** Write each document when its round closes; fix later with Edit. An answer for a later round goes to FILE immediately ("Deferred questions" or "Unwritten answers").
3. **Subagents do the research** (web, docs, existing code and documents) and return a **short summary** (never whole web pages or files in the main chat): state the format and a line cap in the prompt, and ask for sources and dates. Independent searches start together in one message.
4. **Questions follow the global CLAUDE.md format**: numbered options in plain text, recommended first with the reason, "Altro: scrivi tu" last; replies like "1a 2b". AskUserQuestion only when Telegram is not active (1–4 questions per call, 2–4 options). No cap on questions per round, but send them in forms of at most 8 (the Telegram `ask` limit) and wait for each form's answers before the next: a round is not closed until every open choice has an answer. Open questions become options too: offer the likeliest answers from the idea and what you know. Choices without a real trade-off are not asked one by one: list them at the end of the round in one confirmation ("Confermo tutte" / "Da rivedere"). Skip what the documents, the code or the decisions file already answer. Free text is for the idea (round 0) and corrections.
5. **Every choice goes in the decisions file** at once as `D-?` (round 10 commits it via `commit-task.sh`, which numbers it; references to a decision in other documents use the number read after that commit). Decide alone only what the user explicitly leaves to you or says they don't know (the simplest reversible option), with "Who" = autonomy; list those in the final message.
6. **Verify, never recall**: versions, compatibility, licenses, limits and prices come from a search, with source and date. A fact from an experiment (spike) goes in the documents with its proof: the command, the observed output and the tool version; without a source or proof it is a hypothesis, written as an open question or a verification step.
7. **What exists stays.** Existing documents, `CLAUDE.md` and profile are extended with Edit, never overwritten. New projects use the English document names of `templates.md`; an existing project keeps its names (e.g. Italian `00-visione.md`, `decisioni.md`): use whichever name the project already has, never duplicate. Documents with other names go in the profile under "Docs to read at start"; write only what is missing. Document language: the project's own; new projects English.
8. **Completeness before speed.** Goal: documentation detailed enough to cover every possible feature (deferred ones too) and every choice `/pilot` will meet, so it never decides anything about the product alone. Time is no constraint. A small project (script, tool) may merge rounds 1+2 and 3+4+6, never skip questions.
9. **Off the machine only with a yes.** Remote repo, push, installs and external services only if approved in the round that concerns them.
10. **Interruptible.** End each round with one line: «Puoi chiudere la chat quando vuoi: riparti con `/kickoff resume`». If the user stops mid-round, write the answers received to FILE ("Unwritten answers") and the next question to "Resume", then stop; the kickoff stays IN PROGRESS.
11. **UI and style choices go through `design-taste-frontend`** (taste-skill v2): load it with the Skill tool before proposing any look, mockup or token. Mockups are local `.html` files in `docs/mockups/`, opened with `xdg-open`; never Artifacts, never /tmp.

## Subagents
Pass `model` only to agents without one in their definition (Explore, general-purpose); omit it for implementer, reviewer, breaker, test-strategist, github-ci.

| Work | Who | model |
|---|---|---|
| Read existing code and documents | `Explore` | haiku |
| Web research: versions, compatibility, licenses, alternatives, similar products; skill search | general-purpose | haiku |
| Mockup variants (with `design-taste-frontend`) | general-purpose | sonnet |
| Draft of the architecture document in a large project | general-purpose | opus |
| Project skeleton (code and tests) | `implementer` | from its file |
| CI workflow | `github-ci` | from its file |

## Rounds
Each round: **prepare** (research, draft options), **ask**, **write** (documents, decisions, FILE). Read `templates.md` once, at the first document.

### 0. Starting point
1. **Folder.** Kickoff state and hooks follow the folder the session started in. If you are in the home or a folder other than the project's: ask for the path and create it (`mkdir -p`). Then tell the user to run `cd <path> && claude` and type `/kickoff <idea>` (give the idea written in full, ready to paste), and stop.
2. `KO start` → print FILE. Use it from here on.
3. **What exists.** If the folder has code or documents: `Explore` (haiku), summary ≤ 40 lines: stack and versions (from lockfiles), structure, test and build commands, CI, existing documents and what they cover, what works today. Note it in FILE.
4. **Idea.** It is `$ARGUMENTS`; if missing ask in chat: «Descrivi il progetto in poche righe: cosa fa, per chi, perché ora». The only mandatory open question.
5. **Confirm the idea.** Rewrite it in 3 lines (what, for whom, why now) without adding what the user did not say; ask whether it is right (options "È giusta" / "Da rivedere"). With "Da rivedere" and no text, ask in chat what is off. The confirmed version goes in FILE and becomes the vision's first sentence.
6. **Size.** Small, medium or large? Note in "Resume" which rounds you merge. Also note whether the project or feature has a UI or visual/style choices (round 5 runs only then).

### 1. Goal and users → vision document
- **Ask**, with options drawn from the idea: user profiles and where they use it; the problem and typical use; success criteria (3–4 measurable, multi-select); what the project is not (multi-select).
- **Write** the vision document; open the decisions file.

### 2. Requirements → requirements document
- **Prepare:** the full list of candidate requirements, from the vision and a search (haiku, ≤ 30 lines, with sources) on what similar products offer, secondary functions included (settings, export, errors, accessibility, first run, empty data).
- **Ask:** per area, one multi-select question with at most 4 candidates; a larger area splits into several. Then, among those not chosen as essential, which are useful and which deferrable. For each requirement with several possible behaviors ("what happens if…") ask which. With "Altro" the user adds what is missing; finally ask whether anything is missing, until the answer is no.
- **Write:** IDs R-01… (never reused), priority I/U/R and a verifiable acceptance criterion written by you. The "Phase" column stays empty until round 8.

### 3. Constraints and scope → constraints document (Constraints), requirements document (Out of scope)
- **Ask** only what matters for this project: platforms and devices; budget for paid services; data and privacy (local only or cloud); deadlines; license; what stays out (multi-select among candidates). Machine limits (RAM, disk) you derive yourself.
- **Write** the Constraints section and "Out of scope".

### 4. Stack → stack document
- **Prepare:** one haiku search per open choice (language, framework, data, UI, distribution), all started together, each ≤ 25 lines with sources: 2–3 candidates compatible with the constraints, latest stable version, maintenance, license, compatibility between pieces, known traps. A stack imposed by existing code is not discussed: verify versions and useful updates only.
- **Ask:** one question per open choice; those with a clearly better candidate go in the end-of-round confirmation (rule 4).
- **Write** the stack document with verified versions (date and source), commands (install, run, targeted tests, static, full suite, build) and the dependency policy.

### 5. Look → `docs/mockups/` (only if the project or feature has a UI or visual choices)
- **Prepare:** if the subject already exists (site, repo, model, user document) find it in `~/Documents` or the web first and cite the path. Load `design-taste-frontend`; for 2–3 directions justified by the product and its users (not by fashion), a sonnet subagent writes one static, self-contained `.html` per variant in `docs/mockups/<name>/` (key screen, realistic content, local CSS and images, no mandatory CDN). Screenshots: `~/.claude/scripts/shot.sh <file.html> <out.png>` (360 and 1440 wide, one composite sheet; read the sheet).
- **Ask:** give the absolute paths and `xdg-open <file>`, show the sheets; the user picks a variant (or a mix) and says what to change; iterate until approved.
- **Write:** the choice in the decisions file (variant, tokens: colors with checked contrast, type scale, spacing); the approved mockup is the visual spec: the action plan's first visual phase cites its path (round 8). Audio, maps or other things seen or heard follow the same rule with a sample (image, clip).

### 6. Architecture and risks → architecture document, constraints document (Risks)
- **Prepare:** the simplest architecture that covers the essential requirements: components and boundaries, 1–3 main flows, data, invariants and where new code goes. On existing code, describe what is there and where it should go. In a large project an opus subagent reads the documents from disk, writes the architecture document and returns only the open choices (≤ 10 lines). Then risks: 5–8 (technical, stack, data, schedule), each with mitigation and an alarm signal.
- **Ask:** architecture choices with a real trade-off, one question each; the rest in the confirmation (rule 4). Then risks: one multi-select with the top 4 (each option `K-02 title`), the user picks the most worrying and adds missing ones with "Altro".
- **Write** the architecture document and the Risks.

### 7. Process and autonomy → `.claude/pilot.md`, `CLAUDE.md`, `docs/CODING_STANDARDS.md`
- **Prepare:** `git remote -v` and `gh auth status`, so you offer only possible options.
- **Ask** (one call):
  - **mode:** PRs on GitHub with CI, merged by `pr-wait.sh --merge` when green (new private repo, or the existing one) or local (commits only);
  - **new dependencies:** free if maintained and permissively licensed, or always approved;
  - **risk areas:** multi-select, from the architecture;
  - **prohibitions and manual checks:** multi-select among candidates (files not to read, data not to touch, read-only devices).
- **Write** the profile from `~/.claude/skills/pilot/profile-template.md` (an existing profile, `.claude/pilot.md` or legacy `.claude/obiettivo.md`, is extended, never renamed):
  - Docs to read at start: `CLAUDE.md`, the action plan, the decisions file, the handoff; on demand the vision … constraints documents and existing ones;
  - mode, base branch, branch naming; commit and document language: English for new projects unless the user asks otherwise; existing projects keep theirs;
  - commands from the stack document, with numeric starting estimates (e.g. `2m`: `watch.sh` accepts nothing else), replaced by measured ones in round 10;
  - fast checks for `commit-task.sh`; default parallelism;
  - cleanup derived from the stack (build folders, reports, incremental caches; dependency caches under "never");
  - risk areas and prohibitions.

  Then `CLAUDE.md` (≤ 60 lines, invariants in full) and `docs/CODING_STANDARDS.md` seeded from the stack's known traps.

### 8. Plan → action plan, handoff
- **Prepare:**
  - **phases:** each delivers something usable. Phase 1 is the minimal end-to-end path; essentials first, then useful, deferrable in "After v1". The first visual phase cites the round 5 mockup.
  - **steps:** each a small PR; **criteria:** verifiable, each with its proving command; every essential R-xx sits in a phase.
- **Ask:** show the plan (≤ 15 lines: phases and requirements each with its short title, main criterion); ask if it is right, likeliest edits as options.
- **Write** the action plan, the "Phase" column of the requirements document (Edit) and the handoff, with the start prompt `/pilot`.

### 9. Skills and automations
- **Prepare:** a haiku subagent uses the `find-skills` skill (`npx skills find <keywords>` on stack and domain) and, if the `claude-code-setup` plugin is active, `claude-code-setup:claude-automation-recommender` on the documents (optional). Instructions for the subagent:
  - **exclude** what is installed (`~/.claude/skills/`, `~/.claude/plugins/installed_plugins.json`) and what overlaps ponytail, codegraph, commit-commands or pr-review-toolkit;
  - **verify** the source: ≥ 1K installs and a trustworthy author;
  - **read** each candidate's SKILL.md, scripts and hooks and say what they run, download and touch outside the project;
  - **return** ≤ 8 proposals, one line each: name · what · why here · source and installs · risks · install command.
- **Ask:** multi-select, grouped by type (skill, plugin, MCP). Proposed hooks and agents are not installed: they go in the handoff under "Good to know" as ideas. No valid proposal → round `skipped` with the reason.
- **Install** only approved ones, project-level not global:
  - skill: `npx skills add https://github.com/<owner>/<repo> --skill <skill> -a claude-code -y --copy` (project level: no `-g`);
  - plugin: `claude plugin install <plugin>@<marketplace> --scope project`;
  - MCP: `claude mcp add --scope project …`.

  Record each in the decisions file (and `CLAUDE.md` if it changes how to work).

### 10. Repo setup
1. **Git:** `git init -b main` if missing. Add to `.gitignore` only missing lines (`.env*`, `.codegraph/`, the stack's build artifacts). Add `.gitattributes`: `<decisions file> merge=union` and the same for every other append-only register of the project. On an existing repo look at `git status --short` first: the user's uncommitted work is not touched.
2. **Green, measured commands:**
   - new project: an `implementer` subagent creates the skeleton with the stack's official generator (versions of the stack document), adds a smoke test and makes the profile's commands (static, suite, build) green. Nothing else: features are Phase 1 work;
   - existing project: run each profile command once.

   Always via `~/.claude/scripts/watch.sh --heavy <estimate> <log> -- <command>`. Then the measured times replace the starting estimates in the profile and go under "Measured estimates". A red command on existing code is not fixed here: note it in the handoff under "Good to know".
3. **CI** (PR mode): `github-ci` writes `.github/workflows/ci.yml`, or extends the existing CI with Edit. It runs on pull_request and push to main, does static and the **full suite** (plus build if fast), caches dependencies, pins action versions and keeps stable job names (they become the required checks). Write the job names in the profile.
4. **Commit** only kickoff files (documents, mockups, `CLAUDE.md`, `.claude/pilot.md`, `.gitignore`, `.gitattributes`, skeleton, workflow, installed skills) with `~/.claude/scripts/commit-task.sh -m "chore: project kickoff" -- <files>` (never `git add -A`; it numbers the `D-?`). Then replace `D-?` references in other documents (action plan) with the numbers and `git commit --amend --no-edit` them before any push. The branch:
   - repo created now: main;
   - existing repo with remote: `git fetch -q && git switch --no-track -c chore/kickoff origin/<base>`. Uncommitted user changes stay in the folder and out of the commit; if the switch refuses them, ask the user.
5. **Remote** (PR mode, if approved in round 7):
   - remote to create: `gh repo create <name> --private --source . --push`, then `gh repo edit --delete-branch-on-merge`;
   - existing remote: `git push -u origin chore/kickoff`, `gh pr create`, then `~/.claude/scripts/pr-wait.sh --merge <n> <CI estimate>` in background. Never push straight to main.
6. **Codegraph**: no `.codegraph/` and the repo has code → one line in "Your turn" of the handoff (indexing is the user's decision).
7. **CI on the first push** (repo created now): `gh run list -b main -L 1`. Red → `github-ci`; running → handoff "Good to know".
8. **Your turn** (in the handoff, if main is not already protected): protect main with the required check.
   `echo '{"required_status_checks":{"strict":false,"contexts":["<job>"]},"enforce_admins":false,"required_pull_request_reviews":null,"restrictions":null}' | gh api -X PUT repos/<owner>/<repo>/branches/main/protection --input -`
   A private repo needs GitHub Pro for this; without it nothing enforces the required check: write that, with the alternatives (public repo, local mode).

## Feature mode
For a new feature of a started project: same interview, same rules and detail. Rounds that run: 0, 2, 3, 4, 5, 6, 8, 10 (3, 4, 5 `skipped` with the reason when the feature opens nothing). Rounds 1, 7, 9 do not run: if the feature changes users, problem or "what it is not", Edit the vision in round 2; new risk areas or prohibitions → Edit the profile in round 6; a new technology → suggest `find-skills` in the final message. Existing documents are extended with Edit (rule 7), never rewritten.
- **First:** the action plan, decisions file and profile must exist; if not, tell the user to run `/kickoff <idea>` (on existing code it writes only what is missing) and stop.
- **Round 0:** points 1–2 as above. Then in FILE: `mode: feature — <description>` at the top of "Resume" (after a resume this line holds) and rounds 1, 7, 9 as `skipped (feature mode)`. `Explore` (haiku, ≤ 40 lines): existing requirements and last R-xx, open and closed phases, architecture and code the feature touches, relevant decisions. `feature I-xx`: the card in `docs/ideas.md` is the starting brief (skip questions it already answers) and the idea's status becomes `in development`. Confirm the feature as in point 5 (3 lines), and note whether it has a UI or visual choices.
- **Round 2:** as above, only for the feature: research how similar products do it, new IDs after the last R-xx. Also ask how it must coexist with existing features (what changes for the user, what must not).
- **Rounds 3 and 4:** only constraints and stack choices the feature opens (new dependencies, versions verified); none → `skipped` with the reason.
- **Round 5:** mockups, same procedure, when the feature has a UI or visual choices; the new screens must fit the existing style (cite its tokens or mockup). Otherwise `skipped`.
- **Round 6:** the feature's architecture: where the code goes, what changes in existing components, data migrations and compatibility with saved data. Edit the architecture document (one section for the feature) and the feature's risks in the constraints document, regressions among the first.
- **Round 8:** one or more new phases after the existing ones (before unstarted ones only if the user chooses), with steps and criteria; the first visual phase cites the chosen mockup; "Phase" column of the new R-xx; handoff with the prompt `/pilot phase N`. For an idea, the phase cites I-xx.
- **Round 10:** only the commit of touched documents and mockups, in the profile's mode: branch `docs/feature-<name>` from `origin/<base>`, then PR and `pr-wait.sh --merge` as in 10.5 (existing remote); in local mode just the commit; via `commit-task.sh`. No skeleton or CI. Message `docs: kickoff of feature <name>`.

## End
1. **Check** (for a feature, narrowed to it):
   - every document exists;
   - every essential R-xx has a phase;
   - every phase has criteria with a command;
   - no open product choice: reread requirements and plan and ask what `/pilot` would otherwise decide alone;
   - UI or visual choices have an approved mockup cited by the plan;
   - the profile has the commands with measured estimates, and the cleanup;
   - kickoff files are committed: the rest of `git status` is not the kickoff's concern.
2. `KO close`.
3. **Final message** (short, Italian, per the global "say what it is" rule): documents written; decisions taken in autonomy; skills installed; "Tocca a te" (device and commands); next step: a new chat in the project folder with `/pilot` (Phase 1).
