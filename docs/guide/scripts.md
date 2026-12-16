# Scripts

Everything in `claude/scripts/` is linked into `~/.claude/scripts/`. Skills, agents and hooks call these scripts instead of re-deriving the same shell logic each time. All are bash (plus `python3 -I` where noted) for Linux and GNU coreutils. Every script `X.sh` has a self-test `X-test.sh` next to it that fakes its environment (temp dirs, `CLAUDE_DIR`, fake `gh`, fake `/proc/meminfo`); see [maintaining.md](maintaining.md). `settings.json` pre-approves most of them in `permissions.allow` so they do not prompt.

Scripts that fail when used wrongly print a one-line usage to stderr and exit 2.

| Group | Scripts |
|---|---|
| Routine state | `lib.sh`, `pilot.sh`, `pilot-stop.sh`, `kickoff.sh`, `commit-task.sh`, `on-base.sh`, `pr-wait.sh` |
| Resources | `watch.sh`, `cleanup.sh`, `isolate.sh`, `free-port.sh` |
| Devices and screenshots | `device.sh`, `shot.sh` |
| Costs and metrics | `costs.sh`, `usage.sh`, `context.sh`, `health.sh`, `evals.py`, `deny-count.sh`, `guard-denies.sh`, `risk-map.sh`, `routine-lint.sh` |
| Detective mode | `detective-mode.sh` |

Common dependencies: `bash`, `git`, `jq`, `flock`, `python3`. Extra ones are listed per script.

---

## Routine state

### lib.sh
Not run directly: sourced (`. lib.sh`) by `pilot.sh`, `kickoff.sh`, `pilot-stop.sh`, `commit-task.sh`, `cleanup.sh`, `context.sh`, `health.sh` and `detective-mode.sh`. Functions:

| Function | Result |
|---|---|
| `pilot_dir [cwd]` | Per-project state directory `~/.claude/pilot/<repo-name>-<6-char hash of repo path>`. Same from every worktree of a repo (derived from the git common dir) and outside the repo. If `<repo>/.claude/pilot/.sessions` already exists it is used instead. `PILOT_DIR` overrides it. |
| `repo_root [cwd]` | The main worktree of the repo. |
| `profile_file [root]` | `<root>/.claude/pilot.md` (or the legacy `.claude/obiettivo.md`), the project profile; empty if none. |
| `session_project sid [transcript] [fallback]` | Directory where session `sid` started (`CLAUDE_PROJECT_DIR`, else the first `cwd` of its transcript). |
| `status_of file` | The value of the `status:` line. |
| `proc_alive pid start` / `process_key` | Liveness of a `claude` process by pid plus start time (guards against pid reuse); `process_key` returns `proc-<pid>-<start>` of the `claude` ancestor. `PILOT_PROC` replaces `/proc` (tests). |

### pilot.sh
The state file of an autonomous goal ("pilot" mode, see [workflows.md](workflows.md)) and its link to the Claude Code session. Goal files live in `$(pilot.sh dir)` as Markdown with fixed sections (Goal, Done criterion, Plan table, Decisions made autonomously, Your turn, Questions, Resume, Log). The session is identified by `CLAUDE_CODE_SESSION_ID` (set by Claude Code in the commands it runs) and, after a `/clear`, by the `claude` process key.

```
pilot.sh new "<goal text>"                      create the file, bind it to this session, print its path
pilot.sh file                                   path of the file bound to this session
pilot.sh log "<line>"                           append a dated log line ("-" reads stdin)
pilot.sh close DONE|BLOCKED|PAUSED "<reason>"   set the status; DONE and BLOCKED drop the session link
pilot.sh close <goal-file> DONE|BLOCKED|PAUSED "<reason>" [--force]
                                                any goal (path or basename); refused while a live session owns it unless --force
pilot.sh resume [file]                          bind a goal to this session (default newest IN_PROGRESS or PAUSED), set IN_PROGRESS
pilot.sh step <n> <state> [PR]                  update row n of the plan (todo|in progress|done|blocked|yours|skipped)
pilot.sh section "<name>" "<text>"              replace the body of "## <name>" ("-" reads stdin, "" empties it)
pilot.sh decision "<line>"                      append a line to "## Decisions made autonomously"
pilot.sh status [--all] [file]                  summary and timing line (elapsed, minutes per step, ETA, tokens via costs.sh);
                                                with no goal: list open goals (--all: every goal)
pilot.sh worktree <name> [ref]                  git worktree ../<repo>-<name> on new branch <name> from <ref> (default HEAD),
                                                then run the profile's "Worktree setup:" line there; prints the path
pilot.sh dir                                    the state directory
```

- Reads/writes: goal files and `.sessions/<sid>` and `.sessions/proc-<pid>-<start>` link files in the state dir; the profile for `worktree`.
- Env: `CLAUDE_CODE_SESSION_ID`, `CLAUDE_PROJECT_DIR`, `PILOT_DIR`, `PILOT_PROC`.
- Exit: 0 ok; 1 error (message `pilot: ...`); 2 usage. `log` with no bound goal drops the line with a warning and exits 0.
- Called by: the `pilot` skill, `pilot-stop.sh`, `costs.sh`, `context.sh`.

### pilot-stop.sh
A Stop hook, not a command; see [hooks.md](hooks.md). It reads the hook JSON on stdin and keeps the session working while its goal is `IN_PROGRESS`. Env: `PILOT_MAX_IN_ROW` (default 5) and `PILOT_MAX_TOTAL` (default 30) cap the retries; at the cap the goal becomes `PAUSED`.

### kickoff.sh
The state file of the interview-style skills `kickoff` (new project or feature) and `refactor`, so a long interview survives compaction. File: `<state dir>/kickoff/status.md` (`refactor/status.md` for refactor).

```
kickoff.sh start                  resume the IN_PROGRESS kickoff or create one; print the path
kickoff.sh new                    archive the current one and create a fresh one
kickoff.sh close [DONE|CANCELLED] set the status (default DONE)
kickoff.sh status                 path, status and the rounds table
kickoff.sh refactor <command>     the same commands for the refactor file
```

Exit 0 ok, 1 error, 2 usage. `context.sh start` re-injects the file after a compaction while it is `IN_PROGRESS`.

### commit-task.sh
Commits a task's files with the guard rails run by a script.

```
commit-task.sh -m "<message>" [--reason "<text>"] -- <file...>
```

Steps: (1) `git add -A -- <files>`; (2) refuse if the index holds anything outside the list; (3) run the profile's `fast checks` command (table row in `.claude/pilot.md`); (4) scan the staged diff for added lint suppressions, `.skip`/`.only` tests, TODO or "not implemented", empty catch blocks, lowered coverage or lint thresholds in config files, a net loss of assertions, deleted test files, and test lines changed only in their digits; (5) in `docs/decisions.md`, number `D-?` table rows as the next free `D-<n>` (max of the file and `origin/<base>`, plus one) and refuse an id already defined on the base branch or twice; (6) `git commit`.

If step 4 finds anything, it exits 1 and lists the lines; `--reason` lets the commit through and records the reason in the commit body. Exit 0 committed, 1 refused (files stay staged), 2 usage. Needs `git`, `awk`. Called by the `pilot` skill and `github-ci` agent. Add the attribution trailer your setup requires to `-m` yourself.

### on-base.sh
"Was it already red on the base branch?" Runs a command in a throwaway detached worktree of the base ref, so no `git stash` is needed.

```
on-base.sh [--ref origin/<base>] -- <command> [args...]
```

Default ref: `origin/HEAD`, else `origin/main`, else `origin/master`. Worktree under `/tmp/claude-$UID/` (`ON_BASE_ROOT` overrides), always removed on exit. A fresh checkout has no untracked build artifacts (no `node_modules`): install or link them inside the command. Exit code is the command's; 2 usage, 3 worktree could not be created.

### pr-wait.sh
Waits for a pull request's outcome with a time limit, never an endless loop, never two waits on one PR (a new wait kills the old one, tracked in `$XDG_RUNTIME_DIR/claude-pr-wait/`).

```
pr-wait.sh [--merge] <PR number> [estimate: 15m or 15, default 10 minutes]
```

Polls `gh pr view` every 20 s and prints a line only when something changes. At 2x the estimate it prints a diagnosis and goes on; at 3x it stops. A new push restarts the timer. With `--merge`, two consecutive all-green polls with auto-merge off trigger `gh pr merge --squash`. `/pilot` and the agents always use `--merge` and never enable auto-merge; a human may enable auto-merge on their own PRs instead. The last output line is always `RESULT <name>`.

| Exit | RESULT | Meaning |
|---|---|---|
| 0 | `MERGED` / `GREEN_NO_AUTOMERGE` | merged (warns if non-required checks were not green) / all green, auto-merge off, no `--merge` |
| 1 | `RED` | a check failed; prints failure lines and the last 40 lines of the failed log |
| 2 | `TIMEOUT` | time ran out, or no check started in 5 minutes (diagnosis printed) |
| 3 | `CLOSED` | closed without merge |
| 4 | `STOPPED` | conflict, draft, green for 3 min but not merged, merge command failed, or no CI at all with `--merge` |
| 5 | `STOPPED` | `gh` not responding (5 failures), not installed, or not logged in |

Env: `PR_REPO=<owner/repo>` (else `gh repo view` in the current folder), `PR_WAIT_POLL` (seconds, default 20), `PR_WAIT_NOCHECK` (seconds without any check before giving up, default 300). Needs `gh` and `jq`. Run it with `run_in_background`; the notification arrives on exit. On `RED` the `pilot` skill hands the PR to the `github-ci` agent.

---

## Resources

### watch.sh
Runs a long command with a written estimate so nothing waits forever, and serializes heavy jobs machine-wide.

```
watch.sh [--heavy] <estimate: 90s | 10m | 1h> <log file> -- <command> [args...]
# e.g.
watch.sh --heavy 12m /tmp/claude-$UID/test.log -- npm test
```

- The estimate needs a unit; a bare number is rejected.
- Output of the command goes to the log; stdout and the log get only status lines prefixed `## `: `START`, `WAITING`, `DEADLINE` (at 2x: a diagnosis of processes and log tail, the command continues), `STOPPED` (at 3x: the whole process group is killed, exit 124), `END exit <rc>`.
- One log per command: a second watch on a log held by a live watch fails with exit 2. The previous log is kept as `<log>.1`.
- `--heavy`: one heavy command at a time on the whole machine, across chats and subagents (`flock` slot `$XDG_RUNTIME_DIR/claude-heavy.lock`, FIFO tickets so nobody starves). A second slot opens only when `MemAvailable` is at least 8 GiB. While waiting it prints each holder's project, command, elapsed and estimate; the wait does not count toward the estimate, and it prints `LONG WAIT` when a holder is past 3x its estimate. Nested calls (`WATCH_HEAVY` already set) skip the lock.
- Before starting it waits (up to 3x the estimate) while `MemAvailable` is under 2 GB.
- Env: `WATCH_MEMINFO=<file>` replaces `/proc/meminfo` (tests), `XDG_RUNTIME_DIR`, `ANDROID_HOME` (defaults to `~/Android/Sdk` if present).
- Exit: the command's exit code; 124 stopped at 3x; 2 usage or log busy.
- To be woken at 2x as well, wait on the log with a bounded loop (the `guard-processes.sh` hook denies unbounded ones): `timeout 20m bash -c 'until grep -qE "^## .* (DEADLINE|STOPPED|END)" <log>; do sleep 5; done'`.
- Called by: `implementer`, `breaker`, the `pilot` skill, `cleanup.sh ram` reads its lock files.

### cleanup.sh
Targeted disk and RAM cleanup with guard rails: it deletes only the paths you name, and only when that is safe.

```
cleanup.sh measure [path...]   free space and sizes (default: heaviest git-ignored things in the repo)
cleanup.sh via <path>...       delete the paths and print the space freed
cleanup.sh rust [days]         cargo-sweep artifacts unused for N days (default 7) in the repo and its worktrees
cleanup.sh ram [--stop]        list (with --stop: SIGTERM) idle orphaned dev leftovers
```

`via` skips (with the reason) a path that: is outside the repo and its worktrees, the pilot state dir, `/tmp/claude-<uid>/`, a recent top-level `/tmp/<name>` you own, or a cache in `CLEANUP_EXTRA` (colon-separated); is the repo root, a `.git` dir or home; is listed in `<state dir>/.keep`; contains git-tracked files, secrets (`.env*`, `*.pem`, `*.key`, SSH keys, keystores, `credentials*`) or a nested repo. A linked git worktree is removed with `git worktree remove` and `prune`, refused if it has uncommitted work or a HEAD on no branch. Never `git clean`.

`ram` considers only processes matching dev-tool patterns (Gradle and Kotlin daemons, flutter tester, Xvfb, headless browsers, playwright, vite, webpack, dev servers, emulators) that are orphans (parent is pid 1 or systemd) and used no CPU over a 2-second sample. Gradle daemons are also left alone while a heavy `watch.sh` job or a Gradle client runs. It never sends SIGKILL. Env: `CLEANUP_EXTRA`, `CLEANUP_RAM_PATTERN` and `CLEANUP_RAM_CLIENT` (tests). `rust` needs `cargo-sweep` and refuses while `cargo` or `rustc` runs. Exit 0, 1 on error, 2 usage.

### isolate.sh
Runs a command with a throwaway `HOME`, `XDG_*` dirs and `TMPDIR`, no access to the real display, Wayland, D-Bus or audio sockets, so GUI apps and tests cannot touch your config or data.

```
isolate.sh [--xvfb] -- <command> [args...]
```

`--xvfb` runs the command under `xvfb-run -a` (needs `xvfb`). Toolchain caches keep their real paths (`PUB_CACHE`, `GRADLE_USER_HOME`, `CARGO_HOME`, `RUSTUP_HOME`, `npm_config_cache`, `ANDROID_HOME`, `PLAYWRIGHT_BROWSERS_PATH`, each overridable). The temp dir (`/tmp/claude-$UID/isolate.XXXX`) is removed on exit. Exit is the command's; 2 usage. Called by `implementer`, `breaker`, test routines.

### free-port.sh
```
free-port.sh <port>
```
Stops the process listening on a TCP port: SIGTERM, SIGKILL after 5 s. Refuses (exit 1) if any listener is not owned by your user. Exit 0 freed or already free, 2 usage. Needs `ss`. Used instead of `pkill`, which the guard hook denies.

---

## Devices and screenshots

### device.sh
Shared Android test devices: exclusive use, an unlock that never prints the PIN, and a settings snapshot/restore. Needs `adb`. Note that `approve-install` taps the button labelled "Installa" (a MIUI install dialog in Italian) and `unlock` uses fixed swipe coordinates, so adapt both for another phone.

```
device.sh preflight <serial>             adb sees it and the PIN file exists with mode 0600; prints OK or what is missing
device.sh take <serial> [pkg]            claim the device (fails if another live session holds it); records owner and package
device.sh free <serial>                  exit 0 if free, else print the holder and exit 1
device.sh release <serial>               release (only the holder)
device.sh unlock <serial>                wake, swipe, type the PIN from the PIN file; no-op if already unlocked
device.sh snapshot [--force] <serial>    save `settings list system|secure|global`; refuses if an unrestored snapshot exists
device.sh restore <serial>               put changed settings back, delete added ones; deletes the snapshot on success
device.sh foreground <serial>            package of the foreground app
device.sh approve-install <serial> [secs]  run in background during `adb install`: taps the install dialog (default 120 s)
```

- Files: PIN `~/.config/pilot/pin/<serial>` (mode 600 or `unlock` refuses; never printed or logged, `set +x` is forced); locks in `$XDG_RUNTIME_DIR/claude-devices/`; snapshots in `~/.local/state/pilot/device/`.
- Env: `ADB` (command, default `adb`), `PILOT_DEVICE_TTL` (seconds before a lock is reported stale, default 7200), `PILOT_DEVICE_STATE`, `PILOT_PIN_DIR`, `CLAUDE_CODE_SESSION_ID` (holder label).
- A dead holder is reclaimed; a live but stale one is reported, never waited for. `health.sh` warns about a lock whose owner died.
- Exit 0 ok, 1 refused or failed, 2 usage. Called by `breaker` (phase mode) and any skill that works on a phone.

### shot.sh
Headless screenshot at one or more widths; several widths become one labelled sheet.

```
shot.sh <url|file.html> <out.png> [widths, default 360,1440]
```
Needs `google-chrome` (and ImageMagick `montage` for several widths). Window height is fixed at 900. Prints the output path. Exit 1 if Chrome or `montage` is missing or a shot fails, 2 for a bad width or usage. Called by `implementer` for visual tasks.

---

## Costs and metrics

### costs.sh
Tokens (not money) spent by a goal, by model, by agent and by step, read from Claude Code transcripts.

```
costs.sh [FILE] [--from "YYYY-MM-DD HH:MM"] [--to "YYYY-MM-DD HH:MM"] [--sessions "<sid> ..."]
```
`FILE` is a goal file (default: the one bound to this session). Sessions come from its `sessions:` line (written by `pilot.sh`). Reads `~/.claude/projects/*/<sid>.jsonl` and `<sid>/subagents/agent-*.jsonl` with their `.meta.json`. Steps come from log lines of the form `step N done`. Output: three Markdown tables. Needs `jq`. Exit 1 if no transcript is found, 2 on a bad flag. Called by `pilot.sh status`.

### usage.sh
Token spend of all sessions in the last N days by model and agent type, priced at API rates as a yardstick (a subscription bills differently). The price table inside the script is hard-coded; update it when prices change.

```
usage.sh [--days N] [--top N]      # default 14 days, 25 rows
```
Prints totals, model shares, main-chat share, reviews share, average context per call, median agent entry context, then a per-(model, agent) table. Env: `USAGE_PROJECTS` overrides `~/.claude/projects` (tests). Needs `python3`. Also parsed by `bin/measures.py main-share` (see [maintaining.md](maintaining.md)).

### context.sh
A multi-event hook script; wiring is in [hooks.md](hooks.md). Subcommands (each reads hook JSON on stdin):

| Subcommand | Event | What it does |
|---|---|---|
| `post` | PostToolUse | main chat only: when context reaches (compact window - 50k tokens), asks the model to write its handoff (goal `Resume` section, kickoff state, or `handoff/<sid>.md`); asks again every further 50k |
| `precompact` | PreCompact | prints compaction instructions (what the summary must keep) and writes `handoff/<sid>.mechanical.md` (open goal, branch, `git status`, last typed message); never blocks |
| `start` | SessionStart `startup|compact|clear` | injects: reply language, Telegram status line (when the optional router is installed), the `health.sh` line; after `compact`/`clear` also the handoff and open goal or kickoff |
| `end` | SessionEnd | removes this session's detective marker on a real exit |

Env: `CLAUDE_CODE_AUTO_COMPACT_WINDOW` (e.g. `300k`; else read from `settings.json` `autoCompactWindow`, else 400000), `CONTEXT_WARN` (first threshold), `CONTEXT_STEP` (re-warn step, default 50000), `CONTEXT_MAX_CHAR` (injection cap, default 9000), `DETECTIVE_MARK_DIR`. Files: `<state dir>/handoff/`. It always exits 0 and, without `jq`, does nothing (health.sh then reports `jq missing`). The language line injected at start is the user's language (Italian in this copy); change the string in the `start` branch for another.

### health.sh
Prints one line `⚠ setup: <problem> · ... → <fix> ; ...` when something is wrong, nothing when healthy. Always exits 0. Called by `context.sh start`. Checks: `jq` present; every managed path linked (`install.sh --check --quiet`); settings drift; every hook command in the live `settings.json` resolves; stale detective markers (removed); phones locked by a dead session; rule-metrics rows due; the last weekly eval result (failed, error, skipped, or older than 10 days) when the timer is enabled; a changed systemd unit needing `daemon-reload`. Add a check by writing `chk_<name>` calling `add "<problem>" "<fix command>"` and listing it in `CHECKS`. Env: `CLAUDE_DIR`, `DETECTIVE_MARK_DIR`, `SYSTEMD_USER_DIR`, `SYSTEMCTL`, `PILOT_PROC`.

### evals.py
Behaviour evals: runs each case in `claude/evals/*.json` through `claude -p` and judges which skill or agent the model called first. Real runs cost money (about 1.5 USD for the default set).

```
python3 -I evals.py [--case NAME] [--runs 3] [--min-pass 2] [--budget 2.0] [--run-cap 0.30]
                    [--timeout 180] [--grace 5] [--claude PATH] [--out FILE] [--self-check]
```
- A case file has `prompt` and `expect`: `{"skill": "<name>"}`, `{"agent": {"subagent_type": "...", "model": "..."}}` or `{"none": true, "reply_regex": "..."}`; optional `forbid` list and `model`. A case passes when at least `--min-pass` of `--runs` pass. Each run is one turn in an empty temp directory with no session persistence.
- `--budget` is the total cap in USD; once the next run could exceed it the remaining cases are marked skipped. `--run-cap` is the per-run cap and the assumed cost of a timed-out run.
- Writes the result to `--out` (default `$CLAUDE_DIR/state/evals/last.json`, `CLAUDE_DIR` default `~/.claude`), read by `health.sh`.
- `--self-check` runs the offline judging tests.
- Exit 0 all pass, 1 a case failed or an error, 2 usage or config error. Scheduled weekly by the systemd units in `claude/systemd/` (see [maintaining.md](maintaining.md)).

### deny-count.sh and guard-denies.sh
`deny-count.sh` is sourced by the guard hooks and defines `deny_count <hook> <rule>`: it appends `date<TAB>hook<TAB>rule` to `${GUARD_DENY_FILE:-$CLAUDE_DIR/state/guard-denies.tsv}` (default under `~/.claude/state/`). Only fixed tokens are written, never command text, and it never fails its caller. `guard-denies.sh` reads that file:

```
guard-denies.sh [--days N] [--now YYYY-MM-DD]     # default 30 days, today
```
Prints counts per (hook, rule), most first; a rule that never fires, or fires constantly, is a candidate for review. Exit 1 if neither `HOME` nor `CLAUDE_DIR` is set, 2 on a bad flag.

### risk-map.sh
Which changed executable lines the tests run and which they do not, from an lcov coverage file.

```
risk-map.sh <lcov file> <git range or sha>      # e.g. risk-map.sh coverage/lcov.info origin/main..HEAD
```
Run inside the repo. Prints UNCOVERED changed lines (the `reviewer` reads these in depth), COVERED lines (the `breaker` mutates these), files with NO DATA, and a last line `Opus review: yes (<paths>)|no`, a heuristic flag set when paths or diff lines match authentication, crypto, secrets, tokens, migrations, backup/restore, export or database terms (patterns `OPUS_RE` and `OPUS_DIFF_RE` in the script; tune them if noisy). Produce the lcov with your project's coverage tool (vitest/jest `--coverage`, `flutter test --coverage`, `cargo llvm-cov --lcov`, ...). Exit 2 on usage or a missing file.

### routine-lint.sh
Consistency check of the routine documents (global `CLAUDE.md`, the pilot, kickoff, refactor, ideas, detective and diagnosing-bugs-plus skills, and the agent files): every cited script path exists, every subcommand or `--flag` cited right after a script name appears in that script, every agent named has a definition, and legacy names carry a marker word. Prints `file:line · problem` per finding and exits 1 on any. `LINT_HOME` is the root that `~/.claude` resolves to (default `~/.claude`); `bin/test-all.sh` runs it with `LINT_HOME=<repo>/claude`.

---

## Detective mode

### detective-mode.sh
Arms or disarms the read-only guard (`hooks/detective-guard.sh`) for the current session, used by the `detective` skill when investigating a problem on the machine.

```
detective-mode.sh on|off|status
```
The marker is `${DETECTIVE_MARK_DIR:-/tmp/claude-<uid>/detective}/<CLAUDE_CODE_SESSION_ID>`; its first line records the owning `claude` process so `health.sh` can remove a marker whose owner died. The guard ignores a marker idle longer than `DETECTIVE_MAX_AGE_MIN` (default 120 minutes) and refreshes it on every judged call. `status` prints `on (<n> min)` or `off`. Exit 2 if `CLAUDE_CODE_SESSION_ID` is unset or on usage error, 1 if `off` cannot remove the marker.
