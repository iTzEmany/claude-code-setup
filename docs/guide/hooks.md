# Hooks

A Claude Code **hook** is a command that Claude Code runs at a fixed point of a session: before a tool call (`PreToolUse`), after one (`PostToolUse`), when the model tries to stop (`Stop`, `SubagentStop`), at `SessionStart`, `SessionEnd`, `PreCompact`, `UserPromptSubmit`, and so on. The command receives a JSON description of the event on stdin. It answers through its exit code and optional JSON on stdout:

- `permissionDecision: "deny"` with a reason (PreToolUse) stops the tool call and shows the reason to the model.
- `decision: "block"` with a reason (Stop, SubagentStop) refuses the stop and sends the model back to work with that reason.
- `hookSpecificOutput.additionalContext` adds text to the model's context.
- Exit 0 with no output means "no opinion".

Hooks are registered in the `hooks` block of `settings.json` (`claude/settings.json` in this repo, copied to `~/.claude/settings.json`; see [maintaining.md](maintaining.md)). A `matcher` filters by tool name or event source; `timeout` is in seconds; `async: true` runs the hook without waiting. Commands run through a shell, so they are written as `$HOME/.claude/...`.

**Design rule for every hook here: fail open.** Any parse error, missing `jq`, missing `HOME`, or doubt means exit 0 with no output, so a broken hook never blocks your work. `health.sh` reports a hook command that no longer resolves.

## What is wired

| Event | Matcher | Command | Timeout | Purpose |
|---|---|---|---|---|
| Stop | all | `scripts/pilot-stop.sh` | 15 s | keep an autonomous goal running |
| Stop | all | `hooks/telegram-mirror.py` | 15 s, async | optional Telegram mirror (external) |
| PostToolUse | all | `scripts/context.sh post` | 10 s | ask for a handoff near the compaction window |
| PostToolUse | all | `hooks/telegram-mirror.py` | 15 s, async | external |
| SessionStart | `startup\|compact\|clear` | `scripts/context.sh start` | 10 s | restore handoff and goal, health line |
| PreCompact | `manual\|auto` | `scripts/context.sh precompact` | 10 s | compaction instructions and mechanical handoff |
| SessionEnd | all | `scripts/context.sh end` | 5 s | remove the detective marker |
| PreToolUse | `Bash` | `hooks/guard-processes.sh` | 5 s | no endless waits, no foreign kills |
| PreToolUse | `Bash` | `hooks/detective-guard.sh` | 5 s | read-only while detective mode is on |
| PreToolUse | `Edit\|Write\|NotebookEdit` | `hooks/detective-guard.sh` | 5 s | same |
| PreToolUse | `Agent` | `hooks/agent-model-guard.sh` | 5 s | cost guard on subagent models |
| PreToolUse | `AskUserQuestion` | `hooks/telegram-mirror.py` | default | external |
| UserPromptSubmit | all | `hooks/telegram-mirror.py` | default | external |
| SubagentStop | all | `hooks/handback-length.sh` | 10 s | cap subagent report length |
| SubagentStop, SubagentStart | all | `hooks/telegram-mirror.py` | default | external |

Other `settings.json` entries that behave like hooks: `statusLine` (a guarded one-liner, below) and `permissions.allow`, which pre-approves the routine scripts so they never prompt.

## The hook scripts

### hooks/guard-processes.sh (PreToolUse, Bash)
Stops habits that waste time or hurt other work on a shared machine. It strips heredoc bodies (`hooks/lib/strip-heredoc.awk`, they are data), splits the command on `; & |` and newlines, and looks at the command word of each segment (skipping env assignments, `sudo`, `env`, `nohup`, `time`, `nice`, shell keywords; a `timeout DURATION` prefix is remembered). It denies:

| Rule id (counter) | What is denied | Reason shown |
|---|---|---|
| `kill-by-name` | `pkill`, `killall` | For your own jobs use TaskStop; for a port use `free-port.sh <port>`; notifications wake you by themselves. |
| `long-sleep` | `sleep` totalling 300 s or more (or `inf`), anything under `timeout` of 300 s or more around `sleep`, `tail -f`, or a bare `cat`/`read`; `tail -f /dev/null` | same text |
| `unbounded-loop` | a polling loop (`until`/`while` plus `sleep`) not run under `timeout <duration> bash -c '...'` | Bound every wait loop, with a recipe |
| `bg-wait-loop` | a subagent (`agent_id` set) starting a polling loop with `run_in_background` | Subagents wait in the foreground with a bounded loop; TaskStop your own jobs before reporting |
| `foreign-pid` | `kill <pid>` where the pid exists and is not a descendant of this session's `claude` process | That process belongs to another chat or the user; a busy heavy queue is waited for, hand the work back saying it is queued |

Allowed: `kill -l`, job specs (`%1`), unresolvable `$VAR`/`$!` targets, nonexistent pids, and any case where no `claude` ancestor is found (hook run outside Claude). `GUARD_SESSION_PID` overrides the session root (tests). Known limit (in a code comment): `; & |` inside quotes still split a command, so a quoted `"a; sleep 999"` is denied.

### hooks/detective-guard.sh (PreToolUse, Bash and Edit|Write|NotebookEdit)
A read-only guard for the `detective` skill. It does nothing unless `scripts/detective-mode.sh on` created the marker `/tmp/claude-<uid>/detective/<session_id>` (`DETECTIVE_MARK_DIR` overrides); a marker idle longer than `DETECTIVE_MAX_AGE_MIN` (default 120 minutes, refreshed by every judged call) or dated in the future is ignored. Subagents share the parent's session id, so they are covered.

While armed it denies:
- `Edit`, `Write`, `NotebookEdit` anywhere except under `DETECTIVE_NOTES_DIR` (default `~/.claude/detective`).
- Bash segments whose command word changes state: `rm mv cp tee dd chmod chown ln kill sudo eval touch mkdir reboot ...`; mutating verbs of `git` (commit, push, checkout, reset, add, stash except list/show, worktree add/remove, config writes, ...), `systemctl`, `apt`/`dpkg`/`snap`/`flatpak`, `pip`/`npm`/`pnpm`/`yarn` installs, `docker`/`podman` actions, `find -delete/-exec`, `sed -i`, `perl -i`, `crontab` edits, `curl`/`wget` writing to files, `tar` create/extract, `journalctl` vacuum; a bare `sh`/`bash` that reads stdin; `sh -c '...'` bodies are scanned recursively.
- Any output redirection (`>`, `>>`, `&>`, `>(...)`) to anything but `/dev/null`, stdout/stderr or the notes dir.

Allowed on purpose: `git fetch`, `detective-mode.sh off`, `command -v`. Reason shown: detective is read-only while investigating; propose the command to the user as `! <command>`; the guard ends with `detective-mode.sh off`. Rule id `read-only`. It stops accidents by a cooperative model; it is not a sandbox. Known gaps (in the header comment): `$(...)` and backticks are not scanned, `python -c`/`node -e` writing files is not detected, MCP tools and `ssh`/`adb` remote commands are not guarded.

### hooks/agent-model-guard.sh (PreToolUse, Agent)
Cost guard on subagent launches; rules and rule ids (`opus-implementer`, `no-model`, `inherits-opus`) are in [agents.md](agents.md#the-model-guard-rule). `CLAUDE_DIR` overrides `~/.claude` where it looks up agent definitions.

### hooks/handback-length.sh (SubagentStop)
Blocks a subagent's stop once when its final report is longer than 40 lines, asking for 25 or fewer. The report is `last_assistant_message`, replaced by the last `SubagentHandback` message or text block in the agent transcript when available. It allows the stop on the second attempt (`stop_hook_active`), an empty report, 40 lines or fewer, or any error. Message: "Your final report has N lines. Resend it in at most 25 lines; put details in a file under your report path or the scratchpad and cite the path." No counter.

### hooks/lib/strip-heredoc.awk
Shared helper of the two Bash guards: removes heredoc bodies so their text is not mistaken for commands. Not a hook itself; `install.sh` links the `hooks/lib` directory, so after adding it run `./install.sh` once or the guards fail open without it.

## Script-based hooks

### scripts/pilot-stop.sh (Stop)
While the session's autonomous goal (see [scripts.md](scripts.md#pilotsh)) is `IN_PROGRESS`, it refuses the stop with `decision: block` and a reason containing the retry count, the goal file, the first unfinished plan step and the allowed ways out. It lets the session stop when: the project ships its own `.claude/hooks/pilot-stop.sh`; no goal is bound; the goal is `DONE`, `BLOCKED`, `CANCELLED` or `PAUSED`; background jobs are running (the completion notice will wake the model); or the goal's `## Questions` section holds an open item (the session is waiting for you). Safety cap: 5 retries in a row with no change to the goal file, or 30 in total (`PILOT_MAX_IN_ROW`, `PILOT_MAX_TOTAL`); then it sets the goal to `PAUSED`, appends a log line and prints a `systemMessage`. Retry counters live in `<state dir>/.sessions/<id>.n`. Disable for one goal: `pilot.sh close PAUSED "<reason>"`; for good: remove the Stop entry.

### scripts/context.sh (PostToolUse, SessionStart, PreCompact, SessionEnd)
Keeps long sessions recoverable; subcommands and variables are in [scripts.md](scripts.md#contextsh). In short: near the compaction window it asks the model to write a handoff (to the goal's `Resume` section, the kickoff state file, or `handoff/<session>.md`); `PreCompact` prints what the summary must keep and writes a mechanical handoff; `SessionStart` re-injects the handoff, open goal or kickoff, the language instruction and the `health.sh` line. `PreCompact` never blocks. Handoffs live under `<state dir>/handoff/` (directory mode 700); mechanical ones older than 7 days are pruned.

## External hooks (not in this repo)

`hooks/telegram-mirror.py` and the status line `tgrouter-statusline.py` belong to a separate project (a Telegram router for Claude Code). `settings.json` references them, but `install.sh` does not link them and this repo does not contain them. Without them:

- the `telegram-mirror.py` entries error out without blocking (the command is missing; `health.sh` warns "hook not found");
- the `statusLine` command is guarded (`[ -x "$f" ] && exec "$f"; exit 0`), so a missing script yields an empty status line.

If you do not use that router, delete the `telegram-mirror.py` entries and the `statusLine` block from your `settings.json`, or point them at your own scripts. The `~/projects/telegram-router` path in the shipped file is a placeholder from the export.

## Counters and logs

| What | Where | Written by |
|---|---|---|
| Deny counter: one line `date<TAB>hook<TAB>rule` per denial, no command text | `~/.claude/state/guard-denies.tsv` (`GUARD_DENY_FILE` or `CLAUDE_DIR` override) | `deny-count.sh`, sourced by `guard-processes.sh`, `detective-guard.sh`, `agent-model-guard.sh` |
| Read it | `guard-denies.sh [--days N]` | |
| Pilot retry counters | `<state dir>/.sessions/<id>.n` | `pilot-stop.sh` |
| Context warning marker | `<state dir>/handoff/.warned-<sid>` | `context.sh post` |
| Handoffs | `<state dir>/handoff/<sid>.md`, `<sid>.mechanical.md` | the model, `context.sh precompact` |
| Detective marker | `/tmp/claude-<uid>/detective/<sid>` | `detective-mode.sh` |

`<state dir>` is `~/.claude/pilot/<repo>-<hash>/` (see `lib.sh` in [scripts.md](scripts.md)).

## Disabling or changing a hook

1. Edit `claude/settings.json` (remove the entry, or change the matcher or timeout) and run `./install.sh settings push` to copy it live, or edit `~/.claude/settings.json` and `./install.sh settings pull`. `/hooks` inside Claude Code shows what is registered.
2. Detective guard: simply leave detective mode off (the default), or `detective-mode.sh off`.
3. A hook script is live as soon as the file changes (it is linked). Test changes with the matching `*-test.sh` (`guard-test.sh`, `agent-guard-test.sh`, `detective-guard-test.sh`): see [maintaining.md](maintaining.md).
4. To write a new guard, copy the pattern: read stdin with `jq`, `exit 0` on any doubt, emit the `permissionDecision: "deny"` JSON with an actionable reason, call `deny_count <hook> <rule>`, and add a fail-open test case (no `HOME`, no `CLAUDE_DIR`) next to the deny cases.
