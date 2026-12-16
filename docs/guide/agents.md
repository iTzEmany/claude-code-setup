# Agents

A Claude Code **subagent** is a Markdown file with YAML frontmatter, stored in `~/.claude/agents/` (here linked from `claude/agents/`). The frontmatter fixes its `name`, a `description` (how the main session decides to call it), an optional `tools` allowlist, a `model` and an `effort`. The body is its system prompt. The main session launches it with the `Agent` tool (`subagent_type: <name>`) and only sees its final report; the agent never sees the main chat, so the launch prompt must carry everything it needs.

This setup has five agents. All run on Sonnet. The orchestrating session (Opus) plans, supervises and judges; agents do the bounded work. For skills that call them see [skills.md](skills.md) and [workflows.md](workflows.md).

| Agent | Model / effort | Tools |
|---|---|---|
| `implementer` | sonnet / medium | Read, Edit, Write, Bash, TaskStop, ToolSearch, WebFetch, WebSearch, codegraph_explore |
| `reviewer` | sonnet / medium | Read, Grep, Glob, Bash |
| `breaker` | sonnet / high | Read, Edit, Write, Bash, Grep, Glob, TaskStop, ToolSearch, codegraph_explore, and the Claude-in-Chrome tools (tabs, navigate, computer, read_page, get_page_text, find, form_input, javascript_tool, console, network, resize_window) |
| `test-strategist` | sonnet / medium | Read, Grep, Glob, Bash |
| `github-ci` | sonnet / medium | Read, Grep, Glob, Bash, Edit, Write |

The orchestrator may override model or effort per call (for example `reviewer` at high effort in risky areas, or Opus for reviews of authentication, crypto or data-migration code).

## The model-guard rule

Hook `claude/hooks/agent-model-guard.sh` (PreToolUse, matcher `Agent`) exists for cost: an agent that inherits the parent's Opus is expensive. It denies a launch when:

1. `subagent_type` is `implementer`, `model` is `opus`, and the prompt does not contain `OPUS-OK: <reason>` (a non-empty reason). Use it only for a crypto or data-loss fix.
2. No `model` is passed and the type is empty, `Explore`, `general-purpose`, `Plan` or `claude` (built-in types with no model of their own).
3. No `model` is passed and the agent definition (`~/.claude/agents/<type>.md`, or a plugin's `agents/<name>.md` for `plugin:name` types) has no `model:` line, or `inherit`, or `opus`.

Otherwise it allows. Unknown types and any parse error also allow (fail open). The deny message tells the caller to pass `model` explicitly: `haiku` for work needing no judgment, `sonnet` otherwise, `opus` only for architecture, auth, crypto or persisted-data migrations. Each denial increments a counter (see [hooks.md](hooks.md)). The five agents here all declare `model: sonnet`, so they never trigger rules 2-3.

A second hook, `handback-length.sh` (SubagentStop), asks any agent whose final report exceeds 40 lines to resend it in 25 or fewer; see [hooks.md](hooks.md).

## implementer

- **Purpose**: implement one task (code, tests, touched docs) in the files it is assigned.
- **Input**: the files and symbols, the plan, the tests to write, the targeted test command.
- **Steps**: edit only the assigned files; run formatter and linter on them only; run the targeted tests through `watch.sh --heavy` (see [scripts.md](scripts.md)); for a bug fix write the test first and show it red; if a red looks pre-existing, check it with `on-base.sh`; GUI or user-data code runs only under `isolate.sh`; visual changes get a `shot.sh` screenshot cited in the report. Waits use a `timeout`-bounded `until grep` loop on the watch log, and it stops its own background jobs before reporting.
- **Returns**: one report of at most 15 lines: done, files touched, decisions (each with a title of at most 6 words), tests run, not verified, requests on other tasks' files.
- **Called by**: `pilot` (each task of a wave, fixes after review, merge conflicts), `kickoff` (project skeleton), `refactor`.
- **Limits**: no commits (except a merge the orchestrator assigns), no `git stash`, never edits the decisions file, never stops a process it did not start; a heavy queue is waited for and handed back only when a holder is past 3x its estimate.

## reviewer

- **Purpose**: review one change against its spec and `docs/CODING_STANDARDS.md`.
- **Input**: a commit sha, a range, or `git diff --cached` (outside pilot the review happens before the commit), plus the task spec. Optionally a risk-map path (`risk-map.sh`) and a report path.
- **Steps**: read only the change, the spec and the standards. With a risk map, read UNCOVERED changed lines in depth (an uncovered branch with logic is itself a finding), COVERED lines at normal pace. Check: spec met and every new mode reaches all call sites; input validated where it enters; environment assumptions; test quality (one per behavior, no tautologies, bug fix has a test seen red); UI against the mockup; docs updated.
- **Returns**: one line per finding, `[high|medium|low] file:line · problem · scenario · fix`. No scenario, no finding. "No findings" is valid. With a report path it writes all findings there and returns at most 25 lines.
- **Called by**: `pilot` (once per step, phase architecture review, re-check of a fix round); also before any commit over about 50 lines per the global routine.
- **Limits**: read-only (no Edit/Write); the orchestrator verifies each finding by reading the cited line.

## breaker

- **Purpose**: break what was just built, fix nothing.
- **Input**: mode (`step` or `phase`), branch or diff, tests written, targeted command. Phase mode also needs the app start command, the flow list and the screenshot budget.
- **Step mode** (after the wave commit, never on a device): hostile scenarios and input first (empty, huge, NaN, odd unicode, boundary dates, repeated or interrupted calls), then mutations on decision lines only (negated condition, off-by-one, removed validation, dropped `await`), running only that file's tests after each; a still-green test means a surviving mutant. Finally it judges whether the new tests prove anything.
- **Phase mode** (30-minute time box by default): drives the running app like a hostile user. Web via Claude in Chrome in a new tab; Android via `device.sh` and a seeded `adb monkey`; desktop under `isolate.sh --xvfb`; CLI with odd arguments, stdin and signals; API with malformed or bursty requests.
- **Returns**: full report to the path given in the prompt; to the caller at most 25 lines (bugs, top 5 surviving mutants, counts of "Try by hand" and "Not tried"). Each bug has severity, repro with seed, suspected location and a proposed regression test.
- **Called by**: `pilot` (step mode only for risky logic; phase mode at phase end).
- **Limits**: tree must be clean at start and end (every mutation undone with `git checkout`); local only, test devices only, no external services; never touches the real desktop; adds no dependency; seeds written in the report.

## test-strategist

- **Purpose**: decide which few tests matter and which to run locally.
- **Input**: a step description with expected files (before) or a diff (after).
- **Steps**: understand the change; find dependents (codegraph if `.codegraph/` exists, else grep on exported symbols and changed strings); read existing tests; apply the rules (one test per behavior, none for glue, getters or config, offline and deterministic, lowest level that proves it).
- **Returns**: tests to write, tests not to write, tests to delete (obsolete, redundant, mock-only), the targeted command with an estimate, and whether the full suite is needed locally (default no: CI runs it).
- **Called by**: `pilot` (each step), `refactor` (preparation).
- **Limits**: read-only; it reports, the orchestrator assigns deletions.

## github-ci

- **Purpose**: red or stuck CI on a PR, workflow writing, repo practice.
- **Input**: the PR number and, if available, the failed check log.
- **Steps**: read `gh pr view` and `gh run view --log-failed | tail -n 80`; classify the cause as code, workflow, flaky, transient or conflict; fix the cause (never disable tests or lower thresholds); a flaky test is rerun once and logged in `docs/flaky.md`, and at two reds is reported as "stabilize"; a transient failure is rerun once; a conflict is merged from base. Verify locally if cheap, commit via `commit-task.sh`, push.
- **Returns**: `PR #n "title" · cause · type`, the fix, whether verified locally, the commit.
- **Called by**: `pilot` when `pr-wait.sh` prints `RED`; `kickoff` (CI workflow, first-push check).
- **Limits**: never pushes to the base branch, force-pushes, merges, enables auto-merge, or touches protections or secrets. PR bodies go through `--body-file`. Workflow rules it enforces: `concurrency` per branch, minimal `permissions`, `timeout-minutes`, pinned third-party actions, no `paths:` filter on required checks.

## Adapting

To add an agent, create `claude/agents/<name>.md` with a `model:` line (otherwise the guard denies launches that omit `model`) and a narrow `tools:` allowlist (a restricted list costs fewer tokens on entry than the full toolset). To change what an agent may do, edit its body; changes are live as soon as the repository is linked.
