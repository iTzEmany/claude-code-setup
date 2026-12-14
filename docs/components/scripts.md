# Scripts (`claude/scripts/`)

Installed as `~/.claude/scripts/`. All are bash unless noted; every `*-test.sh` is a self-test run by hand (no runner). "Called by" lists references found by grepping `claude/` (skills, agents, hooks, settings.json permissions, CLAUDE.md); a script only listed in `settings.json` is merely pre-approved in `permissions.allow`.

## Overview

| Script | Purpose | Called by | Test |
|---|---|---|---|
| `lib.sh` | Shared functions (state dir, profile, session binding) | pilot.sh, kickoff.sh, commit-task.sh, cleanup.sh, context.sh, pilot-stop.sh | covered via pilot-test.sh |
| `pilot.sh` | Autonomous-goal file + session link | /pilot skill, costs.sh, pilot-stop.sh (message text), settings allow | pilot-test.sh |
| `kickoff.sh` | State file of /kickoff and /refactor | /kickoff, /refactor skills, context.sh (reads its file), settings allow | kickoff-test.sh |
| `commit-task.sh` | Commit with guard rails | /pilot, /kickoff, /refactor, /ideas skills, github-ci agent | commit-task-test.sh |
| `pr-wait.sh` | Bounded wait for a PR outcome | /pilot, /kickoff, /refactor skills, github-ci agent, profile template | pr-wait-test.sh |
| `watch.sh` | Run a long command with estimate, deadline, heavy slots | CLAUDE.md, /pilot, /kickoff, /refactor, implementer, breaker, guard-processes.sh (deny text), pr-wait.sh/cleanup.sh (comments) | watch-test.sh |
| `on-base.sh` | Run a command on a clean checkout of the base branch | /pilot, implementer, github-ci | on-base-test.sh |
| `costs.sh` | Tokens of one goal (by model/agent/step) | pilot.sh status, /pilot | costs-test.sh |
| `usage.sh` | Token spend of all sessions, API-priced (python3) | /retro skill | usage-test.sh |
| `risk-map.sh` | Covered/uncovered changed lines from lcov + Opus-review flag | CLAUDE.md, /pilot, profile template | risk-map-test.sh |
| `routine-lint.sh` | Consistency check of the routine docs | nobody (manual) | routine-lint-test.sh |
| `cleanup.sh` | Guarded deletion, Rust sweep, orphan RAM cleanup | CLAUDE.md, /pilot, breaker, profile template | cleanup-test.sh |
| `isolate.sh` | Run with throwaway HOME/XDG/TMPDIR | CLAUDE.md, /pilot, implementer, breaker, /diagnosing-bugs | isolate-test.sh |
| `device.sh` | Shared Android phone: lock, unlock, snapshot/restore | CLAUDE.md, /pilot, /refactor, breaker, profile template | device-test.sh |
| `free-port.sh` | Kill the listener of a TCP port (own processes only) | /pilot, guard-processes.sh (deny text) | free-port-test.sh |
| `vendored-check-test.sh` | Test only: pins sha256 of the vendored `diagnosing-bugs` files | bin/test-all.sh | itself |
| `plus-anchors-test.sh` | Test only: every section title `diagnosing-bugs-plus` cites in vendored/detective files exists | bin/test-all.sh | itself |
| `shot.sh` | Headless Chrome screenshot sheet | /pilot, /kickoff, /refactor, implementer | shot-test.sh |
| `context.sh` | Hook: context-window handoff warning + session start context | settings.json (PostToolUse, SessionStart) | pilot-test.sh |
| `pilot-stop.sh` | Hook: keep a session working while its goal is IN_PROGRESS | settings.json (Stop) | pilot-test.sh |
| `detective-mode.sh` | `on\|off\|status` of the per-session read-only marker | skills/detective (DM on/off); named in the guard's deny reason | detective-mode-test.sh |
| `detective-guard-test.sh` | Test of `hooks/detective-guard.sh` | - | (is a test) |
| `guard-test.sh` | Test of `hooks/guard-processes.sh` | - | (is a test) |
| `agent-guard-test.sh` | Test of `hooks/agent-model-guard.sh` and `hooks/handback-length.sh` | - | (is a test) |

Env/state conventions shared by the routine scripts:
- **Project state dir** (`pilot_dir` in lib.sh): `~/.claude/pilot/<repo-name>-<md5 first 6 of repo root>/`, derived from the git *common* dir so every worktree shares it. `PILOT_DIR` overrides it (tests). Exception: `<repo>/.claude/pilot/` is used if it already exists with a `.sessions/` subdir.
- Inside it: `*.md` goal files, `.sessions/<session-id>` and `.sessions/proc-<pid>-<start>` (link to the bound goal file), `.sessions/*.n` (Stop-hook retry counters), `plans/`, `handoff/`, `kickoff/status.md`, `refactor/status.md`, `.keep` (paths cleanup.sh must never delete).
- **Profile**: `<repo>/.claude/pilot.md`, fallback legacy `.claude/obiettivo.md` (`profile_file`). Rows read by scripts: "fast checks" (commit-task.sh), "Worktree setup:" (pilot.sh worktree).
- `CLAUDE_CODE_SESSION_ID` is set by Claude Code in Bash commands; `CLAUDE_PROJECT_DIR` pins the project dir.
- Hardcoded `~/.claude/...` paths appear in `settings.json`; scripts themselves use `$HOME`/`readlink -f "$0"`.

---

## Routine core

### lib.sh (sourced, not executed)
Functions: `pilot_dir`, `repo_root`, `profile_file`, `session_project` (dir where the session started: `CLAUDE_PROJECT_DIR`, else first `"cwd"` in the transcript), `status_of` (reads `status:` line), `process_key` (walks `$PPID` up to the `claude` process, returns `proc-<pid>-<start>`).
- Trap handled: after `/clear` the session id differs between Bash (`CLAUDE_CODE_SESSION_ID`) and hooks (`session_id`); the claude process does not, hence the second "process link".

### pilot.sh
Autonomous goal file and its binding to the session; the Stop hook reads that link.
```
pilot.sh new "<goal>"            create goal file (status IN_PROGRESS), bind it, print path
pilot.sh file | dir              path of the bound goal | state dir
pilot.sh log "<line>" | -        dated log line ("-" = stdin); silently dropped (exit 0) if no goal is bound
pilot.sh close DONE|BLOCKED|PAUSED "<reason>"   DONE/BLOCKED remove the session links
pilot.sh resume [file]           bind newest IN_PROGRESS/PAUSED goal (or file) and set IN_PROGRESS
pilot.sh step <n> <state> [PR]   rewrite State (and PR) cell of plan row n (n like 3, 2.1, 4a)
pilot.sh section "<name>" "<text>|-"   replace body of "## <name>"
pilot.sh decision "<line>"       append "- line" to "## Decisions made autonomously"
pilot.sh status [file]           summary, plan rows, Your turn, last 6 log lines, timing line (elapsed, avg min/step, ETA, tokens via costs.sh); outside a goal lists all goals
pilot.sh worktree <name> [ref]   git worktree ../<repo>-<name>, new branch <name> (no-track), then runs the profile's "Worktree setup:" command
```
- Writes: goal file under the state dir, `.sessions/` links; `sessions:` line in the file (read by costs.sh).
- Exit: 0 ok; 1 `die` (no goal bound, bad args, unclosed goal on `new`); 2 usage (unknown subcommand).
- Goal file sections: Goal, Done criterion, Plan (table), Decisions made autonomously, Your turn, Questions, Resume, Log.
- Traps: `new` refuses if this session's link still points to an unclosed goal; `close PAUSED` keeps the link; `step` fails (exit 1) if row n is absent; the reason of `close` is sed-escaped; warns if `CLAUDE_CODE_SESSION_ID` is missing (Stop hook would not see the goal).
- Test: pilot-test.sh (lifecycle, resume selection, `log -`, `step`, `status`).

### kickoff.sh
State file of the `/kickoff` (and `/refactor` via `kickoff.sh refactor <cmd>`) interview: rounds table, Resume, Deferred questions, Unwritten answers, Log. File: `<state dir>/kickoff/status.md` (or `refactor/status.md`).
```
kickoff.sh start | new | close [DONE|CANCELLED] | status        (prefix with "refactor" for /refactor)
```
- `start` resumes an IN_PROGRESS file (rebinding the session) else creates one; `new` archives the current file as `status-<timestamp>.md` and creates a fresh one. Round lists: kickoff 0-10, refactor 0-6.
- context.sh re-injects the file after compaction while IN_PROGRESS and bound to the session (matched by `session:` line).
- Exit: 0; 1 `die`; 2 usage. No self-test.

### commit-task.sh
```
commit-task.sh -m "<msg>" [--reason "<text>"] -- <file...>
```
Steps: (1) `git add -A -- files`; (2) refuse if the index holds anything else; (3) run the profile's "fast checks" command (from `pilot.md` table; skipped if it starts with `<`); (4) scan staged diff; (5) renumber `D-?` in `docs/decisions.md`/`docs/decisioni.md`; (6) `git commit -- files`.
- Step 4 findings (exit 1 unless `--reason`, which is recorded in the commit body as "Checks overridden: ..."): lint suppressions (`noqa`, `eslint-disable`, `@ts-ignore`, `type: ignore`, `@Suppress`, `pylint: disable`, `#[allow`, `// ignore`), lowered coverage/lint/threshold values in config files, `.skip/.only/xit(/@Ignore/#[ignore]`, `TODO`/"not implemented", empty catch/`except: pass`, net loss of `expect/assert` lines per file (moved/reindented lines ignored), deleted test files, test lines changed only in digits.
- Step 5: `D-?` becomes max(file, origin/<base>) + 1, one number per table row starting `| D-?` (prose mentions stay); refuses an id already defined on the base or defined twice.
- Exit: 0 committed; 1 refused (files stay staged); 2 usage.
- Trap: a `D-?` not at the start of a table row is never numbered.
- Test: commit-task-test.sh (outside-list refusal, suppression detection, `--reason`, assertion false positives, `D-?` numbering, duplicate refusal).

### pr-wait.sh
```
pr-wait.sh [--merge] <PR number> [estimate: 15m | 15, default 10m]
```
Polls `gh pr view` every `PR_WAIT_POLL` s (default 20). At 2x estimate prints a diagnosis, at 3x exits. Prints a line only on change; last line is always `RESULT <name>`. A new push (headRefOid change) restarts the timer. Run with `run_in_background`.
| Exit | RESULT | Meaning |
|---|---|---|
| 0 | MERGED / GREEN_NO_AUTOMERGE | merged (warns on non-green non-required checks) / all green, auto-merge off, no `--merge` |
| 1 | RED | a check failed; prints failure lines and log tail |
| 2 | TIMEOUT (and bad usage) | time ran out, or no check started within `PR_WAIT_NOCHECK` s (default 300) |
| 3 | CLOSED | closed unmerged |
| 4 | STOPPED | conflict, draft, green 3 min but not merged, merge command failed, no CI with `--merge` |
| 5 | STOPPED | gh not responding 5 times, or repo undetectable |
- `--merge`: after 2 consecutive all-green polls with auto-merge off, runs `gh pr merge --squash`, then waits for MERGED. Never merges a PR nothing verified.
- State: lock `${XDG_RUNTIME_DIR:-/tmp}/claude-pr-wait/<owner_repo>/<pr>.pid`; a new wait for the same PR kills the previous one ("overlapping loops" of past sessions).
- Env: `PR_REPO` (default from `gh repo view`), `PR_WAIT_POLL`, `PR_WAIT_NOCHECK`. Required checks read from branch protection (needs admin; otherwise ignored).
- Test: pr-wait-test.sh (gh stubbed, no network).

### watch.sh
```
watch.sh [--heavy] <estimate: 90s|10m|1h> <log> -- <command> [args...]
```
Runs the command under `setsid` with output to the log; stdout (and log, prefixed `## `) only gets `START`, `WAITING`, `DEADLINE` (2x, with process/log diagnosis), `STOPPED` (3x: TERM the process group, KILL after 10 s, exit 124), `END exit N`. Unit on the estimate is mandatory (a bare "2" once meant 2 m and killed the command after 6 s).
- Log: one watch per log file (`flock`); busy -> exit 2.
- `--heavy`: global slot(s) `${XDG_RUNTIME_DIR:-/tmp}/claude-heavy.lock` and `.2.lock` (second only if MemAvailable >= 8 GiB at acquire time; `WATCH_MEMINFO` fakes meminfo); FIFO tickets in `claude-heavy.queue/`; `.who` files record holder (start, estimate, project, command). Waiting prints each holder; "LONG WAIT" if a holder is past 3x its estimate (hand back, do not stop it). Nested call (`WATCH_HEAVY` set) takes no second lock.
- Memory gate: MemAvailable < 2 GB waits up to 3x estimate. Sets `ANDROID_HOME=~/Android/Sdk` if that dir exists. The lock fds are closed for the child so daemons (gradle) do not hold the slot.
- Exit: command's code; 124 at 3x; 2 usage/log busy. Wake pattern: `until grep -qE '^## .* (STOPPED|END)' <log>; do sleep 5; done`.
- Test: watch-test.sh covers heavy slots only.

### on-base.sh
```
on-base.sh [--ref origin/<base>] -- <command> [args...]
```
Runs the command in a detached worktree under `/tmp/claude-$UID/on-base.XXXXXX` (`ON_BASE_ROOT` overrides the root, tests only) at the base ref (origin/HEAD, else origin/main, origin/master); always removed on exit. Replaces `git stash` for "was it already red?". Exit: the command's code; 2 usage/no base; 3 worktree creation failed. Trap: fresh checkout has no untracked build artifacts (node_modules, .venv).

### costs.sh
```
costs.sh [FILE] [--from "YYYY-MM-DD HH:MM"] [--to "..."] [--sessions "<sid> ..."]
```
Tokens (no money) per model, per agent (type + description from `agent-*.meta.json`) and per step (windows between `step N done` log lines), from `~/.claude/projects/*/<sid>.jsonl` plus `<sid>/subagents/agent-*.jsonl`. Sessions come from the goal file's `sessions:` line. Dedupes by `message.id` (last line wins). Reads legacy Italian keys (`sessioni:`, `inizio:`, `## Registro`, `passo N fatto`). Needs `jq`. Exit 1 on no goal/transcript, 2 bad flag. Test: costs-test.sh (fake transcript: duplicates, subagent, steps, window; its header comment is in Italian).

### usage.sh
```
usage.sh [--days N] [--top N]      (default 14, 25)
```
All sessions in the last N days (files by mtime), priced at API rates for opus/sonnet/haiku (table hardcoded in the python block, cached 2026-11-03; update when prices change). Prints share by model, main chat vs reviews, context stats, per-agent table. `USAGE_PROJECTS` overrides the projects dir. Exit 2 on non-numeric args. Test: usage-test.sh (dedupe of split responses, prices, agent types, review tagging).

### risk-map.sh
```
risk-map.sh <lcov file> <git range|sha>      (inside the repo)
```
Maps changed lines (from `git diff -U0`) onto lcov `DA:` hits: UNCOVERED (reviewer reads in depth), COVERED (breaker mutates), NO DATA. Last line `Opus review: yes (<paths>)|no` from a regex heuristic on changed paths and added/removed lines (auth, crypto, secrets, tokens, migrations, backup/restore, export, db). A single sha means that commit only. Exit 2 on usage/missing lcov/bad range. Test: risk-map-test.sh (temp repo, fake lcov). No args prints the usage lines (header lines 4-6) and exits 2.

### routine-lint.sh
Checks `CLAUDE.md`, `skills/{pilot,kickoff,refactor,ideas,detective,diagnosing-bugs-plus}/*.md`, `agents/*.md` under `LINT_HOME` (default `~/.claude`): cited script and `skills/` paths exist; subcommand/`--flag` after a script name appears in its source (aliases PL=pilot.sh, KO/KR=kickoff.sh); named agents have `agents/<n>.md` (built-ins Explore, Plan, general-purpose, claude-code-guide excepted); legacy names (`obiettivo`, `pr-attendi`, `costi.sh`, `contesto.sh`, `decisioni.md`...) need a marker word on the line. Prints `file:line · problem`; exit 1 if any. Test: routine-lint-test.sh (good and bad input per rule). The backticked-name agent check is built from the files in `agents/*.md` (a new agent needs no script edit; a bare backticked name of a deleted agent is no longer flagged, only the "`x` agent" form). CI runs it with `LINT_HOME=$PWD/claude`.

---

## Environment safety

### cleanup.sh
```
cleanup.sh measure [path...]    free space + sizes (default: heaviest git-ignored things)
cleanup.sh via <path>...        delete paths, print freed space
cleanup.sh rust [days]          cargo sweep in repo + worktrees (default 7, needs cargo-sweep, refuses if cargo/rustc runs)
cleanup.sh ram [--stop]         list (or SIGTERM) idle orphaned dev leftovers
```
- `via` skips (with reason) anything outside: repo/worktrees, state dir, `/tmp/claude-<uid>/`, a top-level `/tmp/<name>` owned by you and modified < 24 h ago, `CLEANUP_EXTRA` (":"-separated caches). Always protected: `/`, `$HOME`, `.git`, repo root, paths in `<state dir>/.keep`, git-tracked files, nested git repos, secret-like files (`.env*`, `*.pem`, `*.key`, `id_rsa*`, `*.jks`, `key.properties`, `credentials*`). Exceptions inside `/tmp/claude-<uid>/` (clones, fake secrets OK unless they hold the current repo, a worktree, or a repo with uncommitted work). Linked worktrees are removed with `git worktree remove --force` + `prune`, refused if dirty, HEAD on no ref, or ignored secrets.
- `ram`: candidates matched by pattern (Gradle/Kotlin daemons, flutter_tester, analysis_server, Xvfb, headless browsers, playwright, vite, webpack, dev servers, qemu/emulator, godot headless; `CLEANUP_RAM_PATTERN` overrides, tests only; `CLEANUP_RAM_CLIENT` overrides the Gradle-client pgrep pattern, tests only); only orphans (parent is PID 1/systemd) with no CPU use in a 2 s sample; Gradle daemons spared while a heavy watch slot is held or a Gradle client runs. Never SIGKILL.
- "Never `git clean`": would delete `.env`, models and ignored data.
- Exit: 0; 1 `die`; 2 usage. Test: cleanup-test.sh (only touches temp dirs it creates).

### isolate.sh
```
isolate.sh [--xvfb] -- <command> [args...]
```
Throwaway HOME/XDG_*/TMPDIR/XDG_RUNTIME_DIR under `/tmp/claude-$UID/isolate.XXXX` (removed on exit), `GSETTINGS_BACKEND=memory`, unsets `WAYLAND_DISPLAY`, `DISPLAY`, `DBUS_SESSION_BUS_ADDRESS`; `--xvfb` wraps in `xvfb-run -a`. Toolchain caches (pub, gradle, cargo, rustup, npm, Android SDK, Playwright) keep their real paths; `XDG_CACHE_HOME` stays real. Required by CLAUDE.md for GUI apps, user config or user data. Exit: command's code, 2 usage. Known limit (code comment): Godot export templates are not linked. Test: isolate-test.sh.

### device.sh
Shared Android devices (test phone serial in CLAUDE.md).
```
device.sh preflight <serial>        OK or what is missing (adb state, PIN file mode 0600)
device.sh take <serial> [pkg]       claim exclusively (flock + holder file); dead owner reclaimed; live owner -> exit 1, shows foreground app; lock older than TTL reported STALE (never waited for)
device.sh release <serial>          only the holder
device.sh free <serial>             exit 0 free, else prints holder, exit 1
device.sh foreground <serial>       foreground package
device.sh unlock <serial>           wake, check keyguard, slow swipe (400 ms, MIUI ignores fast ones), type PIN, ENTER
device.sh snapshot|restore <serial> settings list system/secure/global; restore rewrites changed values and deletes added keys
device.sh approve-install <serial> [secs=120]   taps only the button with text exactly "Installa" on MIUI's install dialog (run in background during adb install)
```
- Files: locks `${XDG_RUNTIME_DIR:-/tmp}/claude-devices/<serial>.{lock,holder}`; snapshots `${XDG_STATE_HOME:-~/.local/state}/pilot/device/<serial>.settings`; PIN read from `~/.config/pilot/pin/<serial>` (must be mode 600, never printed; `set +x` to avoid xtrace leaks).
- Env: `PILOT_DEVICE_TTL` (7200), `ADB`, `PILOT_DEVICE_STATE`, `PILOT_PIN_DIR`.
- Traps: unlock stops if the keyguard is not showing (typing PIN+ENTER on an open phone launches random apps); unknown keyguard state counts as unlocked; no `grep -q` after pipes (SIGPIPE + pipefail flakiness). Holder = the `claude` ancestor pid.
- Exit: 0 ok; 1 failure/held/not holder; 2 usage. Test: device-test.sh (adb stubbed).

### free-port.sh
```
free-port.sh <port>
```
TERM the listener(s) (via `ss`), KILL after 5 s. Refuses (exit 1) if any listener is not owned by you; exit 0 if already free; 2 non-numeric port. This is the sanctioned alternative to `pkill`/`kill` blocked by guard-processes.sh. No self-test.

### vendored-check-test.sh
Test only (no script to call). Pins sha256 of `claude/skills/diagnosing-bugs/SKILL.md` and `scripts/hitl-loop.template.sh` (upstream mattpocock/skills, commit f3fc5632f) and fails on any other file in the folder. Why: D-48 (vendored copy never edited) and D-61 (`diagnosing-bugs-plus` anchors on its phase titles). Red = re-anchor `diagnosing-bugs-plus/SKILL.md` on the new phase titles, then update `SKILL_SHA`/`HITL_SHA` in the test (`sha256sum` of the two files). Self-checks on temp copies (flipped byte, extra file).

### plus-anchors-test.sh
Test only. One `ANCHORS` array at the top lists each title `diagnosing-bugs-plus/SKILL.md` cites in another file (vendored phase titles, detective `## repo`, notebook headings, detective rule 2, Phase 2 (b), Phases 4 and 6); each must appear in plus and in the target. Why: routine-lint checks only paths (K-13, D-64). Red = update plus's SKILL.md or the list together. Self-checks on temp copies (renamed heading, typo in plus).

### shot.sh
```
shot.sh <url|file.html> <out.png> [widths, default 360,1440]
```
Headless `google-chrome` at each width (height 900); several widths are combined into one labelled sheet with ImageMagick `montage`. Exit 1 if chrome/montage missing or a shot fails; 2 bad args/width. No self-test.

### Process guards (hooks, documented in [hooks.md](hooks.md))
`guard-processes.sh` points denied commands to `free-port.sh`/TaskStop; tests: guard-test.sh (17 deny/allow cases). `agent-model-guard.sh` and `handback-length.sh`: agent-guard-test.sh.

---

## Hooks-invoked

### context.sh
```
context.sh post     PostToolUse
context.sh start    SessionStart (startup|compact|clear)
```
Reads the hook JSON on stdin (`session_id`, `cwd`, `transcript_path`, `source`, `agent_id`); output is `{"hookSpecificOutput":{hookEventName, additionalContext}}`. Never blocks (always exit 0).
- `post` (main chat only, skips subagents): tokens of the last assistant message (input + cache) vs the window; warns at window-50k and then every +50k (marker `handoff/.warned-<sid>` stores the level). Window: `CLAUDE_CODE_AUTO_COMPACT_WINDOW` (e.g. `300k`), else `modelSettings[model].autoCompactWindow`, else `autoCompactWindow` from `~/.claude/settings.json`, else 400000. The message asks, depending on state, to update the goal file's Resume, the kickoff/refactor state file, or to write `handoff/<sid>.md`.
- `start`: always injects "Reply to the user in Italian" and the Telegram status line (`~/.local/bin/telegram-router status --line`, else detects `--channels` in an ancestor's cmdline). After `compact`: handoff file + IN_PROGRESS goal or kickoff state (up to `CONTEXT_MAX_CHAR`, default 9000 chars). After `clear`: newest unused handoff < 2 h old (renamed `*.used.md`), plus a hint about an unbound IN_PROGRESS goal/kickoff (`/pilot resume`).
- Env: `CLAUDE_CODE_AUTO_COMPACT_WINDOW`, `CONTEXT_WARN`, `CONTEXT_STEP`, `CONTEXT_MAX_CHAR`.
- Test: pilot-test.sh (per-model window, re-warn, start message).

### pilot-stop.sh
Global Stop hook. Returns `{"decision":"block","reason":...}` to send Claude back to work while this session's goal is IN_PROGRESS. Lets it stop (exit 0, silent) when: the project has its own `.claude/hooks/pilot-stop.sh` (or legacy `obiettivo-stop.sh`); no bound goal; goal DONE/BLOCKED/CANCELLED (links removed) or PAUSED; background tasks are running; `## Questions` holds an open item (non-blank, non-comment, not `- [x]`); or the cap is hit: more than `PILOT_MAX_IN_ROW` (5) retries with the goal file unchanged, or `PILOT_MAX_TOTAL` (30) total -> goal set to PAUSED, log line, `systemMessage` to the user. Retry counters in `.sessions/<sid>.n` (`total consecutive mtime`). Falls back to the process link after `/clear`. Any error: exit 0. Test: pilot-test.sh ("pilot-stop link across /clear").

---

### detective-mode.sh
```
detective-mode.sh on|off|status
```
Marker file `${DETECTIVE_MARK_DIR:-/tmp/claude-<uid>/detective}/$CLAUDE_CODE_SESSION_ID` (content: ISO time). `on` creates it, `off` removes it, `status` prints `on (N min)`, `off`, or `off (idle >2h)` (the guard refreshes the marker on every judged call and ignores one idle longer than 120 min). Missing session id or bad usage: exit 2. Test: detective-mode-test.sh.
