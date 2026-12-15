# Agents

Files in `claude/agents/`. Every agent is Sonnet; the orchestrator may raise model or effort per call (Opus only for architecture reviews (phase review when it touches auth, crypto, schema or migrations, backup/restore or export of user data, or adds a module), reviews of auth/crypto/persisted-data-migration code, and an implementer on a crypto or data-loss fix with `OPUS-OK: <reason>`; the `agent-model-guard` hook denies Agent calls that would inherit Opus, and `implementer` with `model: opus` unless the prompt has `OPUS-OK: <reason>`). Haiku work (search, running commands, waiting) uses built-in `Explore` and general-purpose with `model: haiku`, not an agent file.

| Agent | Role | Model / effort | Tools |
|---|---|---|---|
| implementer | One /pilot task: code, tests, touched docs, in assigned files only | sonnet / medium | Read, Edit, Write, Bash, TaskStop, ToolSearch, WebFetch, WebSearch, codegraph_explore |
| reviewer | Reviews a step's diff against spec and `docs/CODING_STANDARDS.md` | sonnet / medium | Read, Grep, Glob, Bash |
| breaker | Hostile tester: step mode (scenarios, mutations, test quality), phase mode (running app) | sonnet / high | Read, Edit, Write, Bash, Grep, Glob, TaskStop, ToolSearch, codegraph_explore, Claude-in-Chrome tools (tabs, navigate, computer, read_page, get_page_text, find, form_input, javascript_tool, console, network, resize_window) |
| test-strategist | Decides tests to write/delete and the targeted command | sonnet / medium | Read, Grep, Glob, Bash |
| github-ci | Red or stuck CI, workflows, repo practice | sonnet / medium | Read, Grep, Glob, Bash, Edit, Write |

## implementer
- Used: each task of a wave in `/pilot` step cycle; fixes after review (first round via `SendMessage`, later a new agent); merge conflicts (it commits the resolution); skeleton in kickoff.
- Returns: one report, <= 15 lines (done, files, decisions (each with a ≤ 6-word title), tests run, not verified, requests on other files).
- Rules: touch only assigned files; no commits (except assigned merge) and no `git stash`; never edit the decisions file (lists decisions instead); tests only through `watch.sh --heavy`; bug fix = test red first; GUI or user data only under `isolate.sh`; never kill processes it did not start.

## reviewer
- Used: once per step (whole diff) when diff > 50 lines or touches auth, tokens, escaping, persisted data, network; phase architecture review (sonnet/high, or opus/high for risky phases); re-check of a fix round.
- Returns: <= 25 lines; full list in the report path given. Format `[high|medium|low] file:line · problem · scenario · fix`. "No findings" is valid.
- Rules: reads only the diff, spec, `CODING_STANDARDS.md`; with a risk map reads uncovered changed lines in depth; no scenario, no finding; orchestrator verifies by reading cited lines only.

## breaker
- Used: step mode after the last wave only for risky logic (never UI-only or refactor steps, never on a device); phase mode at phase end on the running app (30 min time box, screenshot budget).
- Returns: <= 25 lines (bugs, each starting with a ≤ 6-word title, top 5 surviving mutants, counts of "Try by hand" and "Not tried"); full report to file. Fixes nothing.
- Rules: clean tree at start and end; every mutation undone with `git checkout`; seeds and time limits; local only; never touches user desktop, real app or data; devices via `device.sh take/snapshot/unlock/restore/release`; no new dependencies.

## test-strategist
- Used: before a step (what to test) or after (on the diff).
- Returns: tests to write (one per behavior), tests not to write, tests to delete, targeted command with estimate, full suite yes/no (default: CI does it).
- Rules: lowest level that proves it; offline and deterministic; uses codegraph or grep to find dependents.

## github-ci
- Used: `pr-wait.sh` returns RED; workflow writing and repo practice checks; flaky handling.
- Returns: short report (PR #n "title", cause, type code/workflow/flaky/transient/conflict, fix, commit).
- Rules: reads `--log-failed | tail -n 80` only; flaky = rerun once, bump `docs/flaky.md` Reds, at Reds >= 2 report "stabilize"; transient rerun once; commits via `commit-task.sh`; PR body via `--body-file`; never merges, force-pushes, touches protections, secrets, auto-merge.
