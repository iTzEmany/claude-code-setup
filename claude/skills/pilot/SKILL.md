---
name: pilot
description: "Interviews the user once up front, then carries a goal through autonomously: parallel-wave plan, code by implementer agents, targeted tests, code and architecture review, a breaker agent that tries to break every step and phase, docs, PR merged when CI is green, CI with deadlines, disk cleanup, token report. Opus supervises, Sonnet agents execute. Typed by the user as /pilot [goal | phase N], /pilot status | pause | resume [file]."
argument-hint: "[goal | phase N] | status | pause | resume [file]"
disable-model-invocation: true
allowed-tools: Bash(~/.claude/scripts/pilot.sh *), Bash(~/.claude/scripts/watch.sh *), Bash(~/.claude/scripts/pr-wait.sh *), Bash(~/.claude/scripts/cleanup.sh *), Bash(~/.claude/scripts/costs.sh *), Bash(~/.claude/scripts/commit-task.sh *), Bash(~/.claude/scripts/on-base.sh *), Bash(~/.claude/scripts/isolate.sh *), Bash(~/.claude/scripts/shot.sh *), Bash(~/.claude/scripts/device.sh *), Bash(~/.claude/scripts/free-port.sh *), Bash(~/.claude/scripts/risk-map.sh *)
---

# Autonomous goal

Arguments: `$ARGUMENTS`
Talk to the user in Italian; everything you write for agents and files is English.
Scripts in `~/.claude/scripts/`: `pilot.sh` (`PL`) · `watch.sh` · `pr-wait.sh` · `cleanup.sh` · `costs.sh` · `commit-task.sh` · `on-base.sh` · `isolate.sh` · `shot.sh` · `device.sh` · `free-port.sh`.

**0. Project version.** If the repo has `.claude/skills/pilot/SKILL.md` (or the legacy `.claude/skills/obiettivo/SKILL.md`), read and follow it instead of sections 1–8 (Start … End of the goal). "Roles and models", "Subagent budget" and "Cleanup" apply wherever it is silent.

Interpretation:
- `status` → `PL status`, summarize in 5 lines, stop.
- `pause` → `PL close PAUSED "user request"`, write where you are (3 lines), stop.
- `resume [file]` → `PL resume [file]`, reread the printed file (Resume section first). Steps `blocked` on a user choice: ask now (rule 2), record the answer in the decisions file. Then go to **step 3** from the first step not `done`.
- **empty** → goal = the next open phase of `docs/action-plan.md` (or of the profile's plan).
- `phase N` or any other text → **the goal**: steps 1–8 in order.

## Fixed rules
1. **Ask everything at the start** (§1.5). After that ask nothing; decide alone only to work around an execution problem (§6). Answers live in the decisions file.
2. **Questions**: global CLAUDE.md format (numbered options in plain text, recommended first, "Altro: scrivi tu"; replies like "1a 2b"). `AskUserQuestion` only when Telegram is not active.
3. **The goal file (FILE) is your memory**; its Resume section is the handoff. Update both every step with `PL section Resume -`, `PL section "Your turn" -` and `PL decision "<line>"` (no hand-written edits of FILE). After a compaction: `PL file`, reread, continue from the first step not done.
4. The Stop hook sends you back to work while status is `IN_PROGRESS`. To really stop: `PL close DONE|BLOCKED|PAUSED "<reason>"`.
5. Every long command has an **estimate** and runs through `watch.sh` in the background (`--heavy` for builds and tests); every PR wait runs through `pr-wait.sh`. For a port: `free-port.sh`; for your jobs: TaskStop. Never `pkill`, sleep polling (except the until-grep on a watch log, §5), `gh run watch`, two waits on one thing, or a rerun of a failed command without a change.
6. A guard or permission denial: read the reason, follow the alternative.
7. User message mid-goal: answer briefly. "Stop", "pause" or a change of course → `PL close PAUSED`; a question → answer and resume.
8. Understand code with codegraph first when `.codegraph/` exists. Missing and the repo has code → one line in "Your turn" (indexing is the user's decision).
9. Cleanup only through `cleanup.sh via` (never `rm -rf`, `git clean`).
10. Domain and platform facts (units, formats, binary fields, constants, environment variables, API behavior) come from a source or an experiment, never from model memory. A fact from an experiment (spike) is written with its proof: the command, the observed output and the tool version. A fact without a source or proof is a hypothesis: make it a parameter with a declared default, or a verification step, never a statement in the docs.

## Roles and models
**You (Opus) supervise, you do not implement**: plan, waves, architecture review, decisions, integration, commits, PRs. Product code and tests are written by agents. Pass `model` only to agents without one in their definition (Explore, general-purpose); omit it for implementer, reviewer, breaker, test-strategist, github-ci. Without a `model`, an agent that has none in its definition inherits yours, the most expensive (the `agent-model-guard` hook denies such calls).

| Work | Who | model / effort |
|---|---|---|
| Search, read, map code, logs, docs (read-only) | `Explore`, after codegraph | haiku / low |
| Web research (versions, libraries, similar products), doc lookups | general-purpose | haiku |
| Run commands and report: test runs and failure lists, CI log reading, inventories, waiting and polling | general-purpose | haiku / low |
| Mechanical edits with an exact spec (renames, moves, a given list of replacements) | general-purpose | haiku |
| Implement a task (code + tests + touched docs) | `implementer` agent | from its file |
| Which tests are needed | `test-strategist` | from its file |
| Code review of a step (§Review) | `reviewer` agent | sonnet; effort passed explicitly |
| Review of a block touching authentication, crypto or migrations of persisted data | `reviewer` agent | opus / high (pass `model`) |
| Red CI: diagnosis and fix | `github-ci` | from its file |
| Merge conflicts, fixes after review (also of opus findings) | `implementer` | from its file; opus only for a crypto or data-loss fix, with `OPUS-OK: <reason>` in the prompt |
| Step plan review; 4th–5th failed fix | you | — |
| Phase architecture review | agent, read-only | opus / high when the phase touches authentication, crypto, schema or migrations, backup/restore or export of user data, or adds a module (`risk-map.sh` prints `Opus review: yes/no`); else `reviewer` sonnet / high |
| Re-check of a fix round | `reviewer` | sonnet, whatever the first review's model |
| Try to break the step and the phase | `breaker` | from its file |

Haiku costs about 1/20 of Sonnet: anything that needs no judgment on code goes to haiku, and you judge its report.
**Your own turns are the most expensive** (each one rereads the whole chat, often 200–400k tokens): no run of more than ~5 mechanical tool calls in the main chat (polling, reading long files or logs, repeated greps, waiting loops). Delegate it to a haiku agent that returns a short summary.

`implementer` and `reviewer` carry their own fixed brief. Your prompt gives: exact files and symbols (codegraph: path, name, line), the step plan path, the tests to write, the targeted command.

## Subagent budget
Every new agent pays its entry again and everything it reads stays in its context. Spend where risk justifies it; log each choice with a one-line reason so the token report can judge it.
- **Splitting**: split when each task has real work (about half an hour or a different code area). Tiny things (strings, a note, a button) merge into the neighboring task of the same wave.
- **Fixes**: each `SendMessage` resume rereads the agent's whole context (150–200k after two rounds). The **first** round of findings (review + breaker, one message) goes to the task's implementer via `SendMessage` (deferred tool: ToolSearch "select:SendMessage"). From the **second** round, or when the original is closed for over an hour or findings touch another task's files: a **new agent** with commit shas, the findings and the files to touch. After a `SendMessage`, stop: the report arrives as a notification.
- **Breaker, step mode**: only when the step touches risky logic (data and migrations, network, concurrency and queues, parsers and rules, protocols, audio, profile risk areas). UI, layout, refactors and test-only steps skip it: phase mode finds UI bugs on the real app. Effort `high` for those areas, `medium` otherwise. No fixed mutant count (its file sets priority and stop rule). Never on a device: devices belong to phase mode.
- **Breaker, phase mode**: the flows the diff touches; screenshot budget proportional to how many change appearance.
- **Reviewer effort** (explicit in the call): `medium`; `high` when the block touches concurrency, shared state, persisted data, protocols or profile risk areas. Opus only for blocks touching authentication, crypto or migrations of persisted data (`reviewer` with `model: opus`). Never `/code-review high` inside /pilot: it starts many agents.
- **What you read**: per task, the reviewer outcome and `git diff --stat`. The full diff only in risk areas, on a doubtful finding, or before architecture review. Subagent screenshots stay out of the main chat: description and path suffice. Images: one composite sheet per check (`shot.sh`), never single PNGs.

## Review
1. **One reviewer per step** (the step's whole diff), not per task or file: every new agent pays its entry context again (measured: ~11–13k tokens with a `tools:` allowlist, ~28k without) and rereads it on each turn (measured: about 1/3 of a Sonnet review's cost). Split into blocks only when (a) the diff exceeds ~1000 changed lines, or (b) part of it needs another model or effort: the authentication, crypto or persisted-data-migration files go to their own opus block, the rest to one sonnet block. Each reviewer gets: the shas and its files, the task specs, the risk map path, a report path `$(PL dir)/reports/step-<n>-reviewer.md`.
2. **Risk map** (only when the profile has a `coverage` row): you run that command on the step's targeted tests with `watch.sh --heavy` in background, then `~/.claude/scripts/risk-map.sh <lcov> origin/<base>..HEAD > $(PL dir)/plans/step-<n>-risk.md` (two calls, no agent); you do not read the map, you pass its path. Uncovered changed lines → the reviewer reads them in depth (and each is a candidate missing test); covered changed lines → the breaker mutates them. No `coverage` row: no map, reviewers and breaker work as before.
3. **You verify findings, you do not re-review**: for each finding read only the cited lines (± 20) and its scenario; keep it or discard it with a reason. Read all cited ranges of a report in **one** Bash call (`sed -n` per finding, chained), never one call per finding: each of your turns rereads the whole chat (measured: ~160k tokens a turn at Opus price). The whole diff only before architecture review.

## Parallelism
1. A step's plan splits work into **tasks**, tasks into **waves**: tasks in a wave are independent and **own disjoint files** (written in the plan); waves run in sequence. Two tasks on two sides of an interface: the contract (names, signatures, data shape) is in the plan and identical in both prompts; integrated proof before the PR.
2. Launch a wave's tasks **in one message**, at most `parallel` (profile; default 3, 2 if `MemAvailable` < 4 GB at start).
3. Implementers of a wave share the worktree, touch **only their files**, **do not commit** (exception: a merge or conflict resolution you assign them, which they commit), never edit the decisions file, run builds and tests only with `watch.sh --heavy`. You commit at wave end, one commit per task.
4. Reading, search and review are read-only: always parallel. The `breaker` mutates the worktree: it runs on a clean tree, never with implementers; only reviews reading commits (`git show`) may run alongside.
5. Steps (PRs) in parallel only when independent, one worktree each (`PL worktree <name> origin/<base>`), free disk ≥ 20 %; otherwise in sequence, overlapping CI wait with the next step.

## 1. Start
1. `PL new "<goal>"` → prints FILE.
2. Read the profile `.claude/pilot.md` (legacy `.claude/obiettivo.md`: use it as is, do not rename). If the profile, `CLAUDE.md` or project hooks cite the old `skills/obiettivo/scripts/` folder or the old script names (sorveglia, pulizia, pr-attendi, costi, obiettivo.sh), update them to `~/.claude/scripts/` (watch.sh `--heavy`, cleanup.sh, pr-wait.sh, costs.sh, pilot.sh) in the goal's first commit. Missing: derive it once from `${CLAUDE_SKILL_DIR}/profile-template.md`, `CLAUDE.md`, justfile/package.json/Makefile/pyproject/Cargo.toml, CI workflows, `gh api repos/{owner}/{repo}/branches/<base>/protection`, `git log` (commit language and format) and `cleanup.sh measure`. Write it, note it in Decisions. Unknown estimates are measured on the first run and added.
3. Read the profile's docs and only the plan part the goal touches. Action plan and decisions missing **and** the goal needs product choices → `PL close BLOCKED "docs missing: run /kickoff"`, stop. A self-explanatory technical goal proceeds.
4. Check: `git status --short` · `git fetch -q --prune && git log --oneline -1 origin/<base>` · `gh pr list` · `gh run list --branch <base> -L 10 --json workflowName,conclusion,event` (last completed run of each workflow: red → first plan step; no workflow on PRs → step "minimal CI" with `github-ci`) · `cleanup.sh measure` · `grep MemAvailable /proc/meminfo`.
   - Uncommitted work that is not yours → `PL worktree <name> origin/<base>`.
   - Disk ≥ 90 % → the profile's "disk ≥ 90 %" cleanup, then continue.
5. **Start interview.** List the product and design choices the goal needs that you cannot find in the decisions file, ADRs or `CLAUDE.md` (unspecified behavior, edge cases, texts, priorities, new dependencies to approve). Ask them all at once (Questions rule, recommended first; each option readable alone, per the global "say what it is" rule), copy them into «Questions» (`PL section Questions -`) and end the turn: the Stop hook lets you wait only while «Questions» holds items. Record each answer at once in the decisions file and FILE, then empty it (`PL section Questions ""`). None open → skip. A goal that uses a device: `device.sh preflight <serial>` before the interview; what is missing (PIN file, device, which phone is the test one) becomes an interview question.
   - **Visual goal** (changes what the user sees: UI, graphics, style): BEFORE the interview build 2–3 static mockups as local .html in `docs/mockups/` (xdg-open; never Artifacts or /tmp), designed with `design-taste-frontend`, screenshots via `shot.sh`; the user picks during the interview and the choice goes in the decisions file. The plan has no mockup step. If the subject already exists (site, repo, model, user document), find it in ~/Documents or the web first and cite the path. Skip all this when the decisions file already records a chosen mockup for this scope (e.g. from /kickoff or /refactor).

## 2. Goal plan
Write in FILE:
1. **Done criterion**: what must be true at the end and which commands prove it.
2. **Plan**: one row per step; a step = one small PR (one logical change) or an action without a PR. Per step: dependencies, estimate, state `todo`. Multi-phase goal: detail only the current phase. Update rows with `PL step <n> <state> [PR]` (states: todo · in progress · done · blocked · yours · skipped).
3. What only the user can do (sudo, credentials, devices in hand, listening or visual checks, go/no-go, tags, releases) → "Your turn" with paste-ready commands and the device, plan state `yours`. It blocks no other step. Phase "Not tried" items from the previous phase become steps here.
4. `echo "plan written: N steps" | PL log -`.

## 3. Step cycle (while steps are `todo`)
Start: `PL step <n> "in progress"`.
1. **Branch**: `git fetch -q && git switch --no-track -c <type>/<description> origin/<base>`, or `PL worktree <name> origin/<base>` (runs the profile's "Worktree setup"; the default ref HEAD is only for stacking on the current branch).
2. **Tests**: `test-strategist` with the step and expected files → tests to write (one per behavior), tests to delete and the targeted command. Obsolete tests are deleted by the implementer that owns the step's files, in the same task, committed with `--reason "obsolete: <behavior> removed in step N"`; redundant ones outside the step's files become one cleanup item at phase end.
3. **Step plan**: you write it in `$(PL dir)/plans/` (not in the repo): tasks, files owned per task, waves, the test-strategist's tests assigned, the interface contracts. Tiny step: one task, no plan file.
4. **Architecture review of the plan** (you, before code): respects `docs/03-architecture*`, ADRs and `CLAUDE.md` invariants; duplicates nothing that exists (codegraph); right boundaries and dependencies; simplest design that suffices. Fix the plan before launching waves.
5. **Waves**: launch the wave's tasks (§Parallelism). Each implementer: code + its tests + touched docs (`CHANGELOG.md` if present); **targeted tests green** before returning. Unexplained red at first attempt: the implementer reports it and you diagnose with `diagnosing-bugs-plus` (hypotheses go in the diagnosis, not to the user). Red after 3 different approaches → task `blocked` with the diagnosis. App with GUI, user config or user data: only through `isolate.sh`.
6. **Wave commit** (you, targeted tests green): one commit per task: `commit-task.sh -m "<msg>" -- <task files>` (Conventional Commits in the profile's language, attribution lines as the session's system instructions say; it stages exactly those files, runs the profile's fast checks). Decisions the implementers listed in their reports: you write them as `D-?` in the decisions file and commit it with its own `commit-task.sh` call, which numbers them. It flags suppressions, skipped or removed tests and asserts, TODO stubs, changed test numbers: fix what it flags, or justify with `--reason "<text>"` and repeat the reason in the PR. Never secrets, models, databases, binaries. Then the next wave; review and breaker work on commits.
7. **Review and breaker, in parallel, after the last wave** (one review for the whole step, §Review; review an earlier wave on its own only when later waves build on its code). The reviewer reads only commits (`git show <sha>`). The reviewer runs when the diff is > 50 lines or touches auth, tokens, escaping, persisted data or network; otherwise you read it and targeted tests suffice. Blocks, risk map and model: §Review. **Breaker** (clean tree, only if the step touches risky logic, §Budget): step mode with the branch, tests written, targeted command, effort, the risk map path when there is one, and the report path `$(PL dir)/reports/step-<n>-breaker.md` (phase mode: `phase-<n>-breaker.md`). Reviewer and breaker return ≤ 25 lines; the full lists stay in those files: do not read them, pass their paths.
8. **One fix round** for review and breaker together: wait for both, verify the findings, send each implementer the verified findings on its files and the report paths in one message (§Budget). Bugs the breaker reproduced → regression test (the reproduction) then fix; surviving mutants that matter → stronger tests. Then targeted tests and commit as in 6. Discarded findings and what you leave unfixed go in the PR with the reason. A serious unsolved problem → task `blocked`.
9. **Step check**: rerun the test-strategist's command on the step's final diff, plus the profile's fast static check, with `watch.sh --heavy`. Full suite locally only if the test-strategist asks or in local mode at phase end; in PR mode CI runs it. Run every command or recipe you hand over. Red: get the failing test names with one `grep` on the log, never page it with repeated `tail`/`sed` (more than one read → a haiku agent returns the list). A red that may be old: `on-base.sh -- <cmd>` ("was it already red?"); a test listed in `docs/flaky.md`: rerun once and bump its Reds; at Reds ≥ 2 (in any goal) or a second red in this goal it becomes a "stabilize" step.
10. **PR** (PR mode): `git push -u origin <branch>`; body in a file (what, why, honest "How I verified it": local tests and reviews done, full suite by CI, discarded findings, `--reason` justifications); `gh pr create --title "<title>" --body-file <file>`. Always `--body-file`; to change it: `gh api -X PATCH repos/{owner}/{repo}/pulls/<n> -F body=@<file>` (`gh pr edit` fails with Projects classic). Then step 11. Local mode: no push, wave commits are the checkpoints.
    - Milestone (only when the session has the tgrouter `reply` tool with a `milestone` field, i.e. chat started with `ctg`; otherwise skip): `reply` with `milestone: {kind: "pr", text: "PR #N aperta: <title>"}` after `gh pr create`.
11. **Wait and merge**: `pr-wait.sh --merge <n> <CI estimate from the profile>` with `run_in_background` (never enable or touch auto-merge: the script merges once checks are green); meanwhile the next step if independent, else stop (the notification wakes you). Last line `RESULT …`:
    - `MERGED` → step 12. A `⚠ merged with non-required checks not green` line becomes a plan step (fix that job) before any tag.
      - Milestone (only when the session has the tgrouter `reply` tool with a `milestone` field, i.e. chat started with `ctg`; otherwise skip): `milestone: {kind: "merged", text: "PR #N unita: <title>"}`.
    - `RED` → `github-ci` with the PR number and the printed log (diagnose, fix, push), then wait again. At most **3 fixes**; a transient failure is rerun **once** with `gh run rerun <id> --failed`, uncounted.
      - Milestone (only when the session has the tgrouter `reply` tool with a `milestone` field, i.e. chat started with `ctg`; otherwise skip): `milestone: {kind: "ci_red", text: "CI rossa su PR #N: <title>"}` on each RED.
    - `TIMEOUT` → read the diagnosis, act on the cause (check never started → empty commit and push; GitHub slow → one more wait, once).
    - `STOPPED` (conflict, draft, merge refused e.g. by a required review, or "no CI runs on this PR") → conflict: an `implementer` runs `git merge origin/<base>`, resolves and **commits the resolution** (it is the one who resolves who commits), you push and wait again; any other cause: step `blocked` with the printed diagnosis.
    - `GREEN_NO_AUTOMERGE` → rerun the wait with `--merge`. `CLOSED` → diagnose, step `blocked`.
    - After 3 failed fixes: `gh pr ready <n> --undo`, diagnosis in the PR and FILE, step `blocked`, continue with the others.
12. **Step close and cleanup**: TaskStop every background job and agent of this step still listed (waits whose command exited, idle agents) · `git diff --stat origin/<base> <branch>` empty · merged local branch deleted (`git branch -d`) · step worktree removed (`git worktree remove`, `git worktree prune`) · "after each step" cleanup · `cleanup.sh ram --stop` · `PL step <n> done <PR>` · Resume updated · `echo "step N done: PR #n (actual X, estimate Y), freed Z" | PL log -`. Put the line printed by `PL status` (start, elapsed, avg per step, steps left, ETA, tokens) in the end-of-step message to the user.

## 4. End of a phase
When the phase's steps are `done` (or `yours`/`blocked` with diagnosis):
1. Run the phase's completion commands and the smoke script (profile `smoke` row, default `scripts/smoke.sh`, when it exists; on a test device or instance only); local mode: the full suite too. A **haiku** `general-purpose` agent (effort low) runs them all, in sequence through `watch.sh --heavy`, and returns ≤ 15 lines: pass/fail per command, failing test names with their first error line, log paths. You do not read the logs; a red goes to an implementer with that list and the log path.
2. **Phase architecture review** (model per §Roles) on the whole phase diff (`git diff <phase start>..origin/<base>`) against the architecture docs: coupling, duplication, drift, debt introduced. Verified findings become plan steps (or `docs/action-plan.md` entries for the next phase); discarded ones go in FILE with the reason. A bug class seen twice in the phase becomes a line of `docs/CODING_STANDARDS.md` (judgment) or a profile fast check (when a grep finds it).
3. **Breaker on the phase** (parallel to 2): phase mode with the report path `$(PL dir)/reports/phase-<n>-breaker.md`, the app start command and platforms, on the device if connected (**never over the user's real app or data**: only a test install with another package or flavor and test data; none available → only read-only things on the device, the rest in "Your turn". A device the profile declares **test** is free. Multi-device features only between the profile's test devices and breaker-started instances: name them in the prompt; take a device with `device.sh take`, snapshot before, restore and release after, unlock with `device.sh unlock`; PIN never in prompts, files or messages), the flows the phase diff touched, the screenshot budget. Each reproduced bug becomes a phase step (fix + regression test, and its breaker `replay` appended to the smoke script, created on first use: runs unattended, exits non-zero on failure), closed before the next phase; the breaker skips what the smoke script already covers; "Try by hand" goes in "Your turn"; "Not tried" becomes an entry of the next phase's plan.
4. **End-of-phase cleanup**: everything the next phase does not use (§Cleanup), after `cleanup.sh measure`.
5. If the phase implements an idea I-xx from docs/ideas.md, set its status to done.
6. More phases in the goal: continue without stopping (§2 for the new phase).
7. Milestone (only when the session has the tgrouter `reply` tool with a `milestone` field, i.e. chat started with `ctg`; otherwise skip): `milestone: {kind: "phase", text: "fase N finita: <phase title>"}`.

## 5. Time and loops
Write the estimate before a long command (profile; if missing estimate and note it). `watch.sh [--heavy] <estimate> <log> -- <cmd>` in background: at 2× it prints `DEADLINE` with a diagnosis (really advancing: let it finish; stuck: stop it); at 3× it stops it (exit 124: a failure, retry **once** or change way). Waiting for another heavy command does not count. To wake at 2×: a second background Bash `timeout <about 2x the estimate> bash -c 'until grep -qE "^## .* (DEADLINE|STOPPED|END)" <log>; do sleep 5; done'` (always bounded).

Ambiguous subagent notification ("waiting on its own background work", "may be interim", "delivered to you as a message" without the message): read the tail of its `<output-file>` (`tail -c 3000`) before saying it is still running; the report there means it finished. When its report is already delivered (in the output file or as a hand-back message), TaskStop that agent at once.

## 6. Decisions during execution
1. Look in the decisions file, then ADRs and `CLAUDE.md` invariants.
2. **Execution problem** (a library fails, an API differs, a plan approach fails): pick the nearest sensible alternative to what is decided, simpler and reversible. Write it **at once** in FILE ("Decisions made autonomously") and in the decisions file (date, problem, choice, alternatives, how to revert; you write it as `D-?`, `commit-task.sh` numbers it). An ADR-grade decision (big dependency, data schema, invariant) needs its ADR in the same PR. An unverified domain fact is not an execution choice: make it a parameter with a declared default, or a verification step before delegating.
3. **New product choice** the interview missed and not workaround-able: not yours. Step `blocked`, the question with options readable alone in "Your turn" ("answer, then `/pilot resume`"), continue with what does not depend on it.
4. New dependencies only if profile, decisions or interview allow; else as in 3 ("approve `<name>`").
5. Never stop to decide: work around (2) or block only that step (3).

## 7. When the user is needed or something is stuck
- User-only steps: "Your turn" in FILE (device + paste-ready commands, short lines), state `yours`, one `PushNotification` line in Italian (at most one per hour; skip if the tool is missing). Continue with the rest.
- A step impossible or broken after attempts: `blocked` with diagnosis, continue with independent steps.
- Milestone (only when the session has the tgrouter `reply` tool with a `milestone` field, i.e. chat started with `ctg`; otherwise skip): on a goal or step `blocked`, `milestone: {kind: "blocked", text: "bloccato: <step title>, <reason>"}`.

## 8. End of the goal
When no step is `todo` or `in progress`:
1. Run the done criterion's commands; write the true outcome in FILE.
2. Final docs (in a PR, PR mode). A procedure done by hand that will be repeated (release signing, device setup, data import) becomes a script in the repo cited from the handoff, never only chat history. `docs/handoff.md` (≤ 80 lines: state, start prompt for the next session, 2–4 next goals with a recommendation), `docs/action-plan.md`, `docs/gotchas.md` (every trap found).
3. Final cleanup: merged step plans in `$(PL dir)/plans/` and goal artifacts no longer needed (§Cleanup); keep FILE.
4. **Token report** (after cleanup, once per goal; per-phase split via `costs.sh --from "<phase start from the log>"`): `~/.claude/scripts/costs.sh` → "Tokens" section in FILE with the full table and your reasoned comment: total per model, per phase and step, who spent most (main chat or which agent), on which task and why (repeated reads, redone reviews or fixes, red CI, compactions), what to change next time.
5. `PL close DONE "<one line>"` (or `BLOCKED "<reason>"` if the criterion is not met).
   - Milestone (only when the session has the tgrouter `reply` tool with a `milestone` field, i.e. chat started with `ctg`; otherwise skip): before `PL close BLOCKED`, `milestone: {kind: "blocked", text: "bloccato: <goal or step title>, <reason>"}`.
6. `PushNotification` in Italian: "<project>: obiettivo finito (<outcome in 6 words>)".
7. Final message in Italian, per the global "say what it is" rule (merged PRs as `PR #n (title)`, decisions as `D-xx (title)`, one line each): merged PRs, tokens (total per model, the 3 costliest items and why), "Your turn" (device and commands), autonomous decisions, space freed, next goals; the handoff is written, a new chat can start.

## Cleanup
Disk is scarce: after each step free what the next does not use. **Only `cleanup.sh via <paths>`** (refuses tracked files, secrets, paths outside the project and allowed caches; paths in `$(PL dir)/.keep` are never deleted; files to deliver go there).
- **After each task**: its temp files (logs, test output, screenshots already read).
- **After each merged step**: branch and worktree; the profile's "after each step" artifacts. Rust and `Cargo.lock` changed: `cleanup.sh rust 1`. Keep what an open "Your turn" item needs (e.g. the APK to try) until the user is done.
- **End of phase**: platform and module builds the next phase does not touch; Rust: `cleanup.sh rust`.
- **Disk ≥ 90 %**: incremental build caches too. Dependency caches only at ≥ 95 %.
- Log every cleanup with space freed and disk before and after. A missing profile entry: decide with `cleanup.sh measure`, then add it.

## Context
After a compaction: run `PL file`, reread it, continue from the first step not done.
