# Hooks

Source: `claude/hooks/` (4 scripts) and the `hooks` block of `claude/settings.json`. Two scripts of the Stop/PostToolUse/SessionStart wiring live in `claude/scripts/` ([scripts.md](scripts.md)). All commands are registered as `$HOME/.claude/...` (hook commands run through `sh -c`, so `$HOME` expands; no `/home/` path is committed, R-50). The status line command is guarded: it runs `tgrouter-statusline.py` only if that file is executable, else prints nothing and exits 0.

**Not owned here:** `telegram-mirror.py` and the status line (`tgrouter-statusline.py`) live in the separate repo `~/projects/telegram-router/hooks/` and are only linked from `settings.json` (the `telegram-mirror.py` command path points to `~/.claude/hooks/telegram-mirror.py`, which is not in this repo: `install.sh` does not link it, the telegram-router repo's own install puts it there; `health.sh` `chk_hooks` warns "hook not found: telegram-mirror.py" when the target is absent).

## settings.json hook entries

| Event | Matcher | Command | Timeout | Async | Role |
|---|---|---|---|---|---|
| Stop | - | `scripts/pilot-stop.sh` | 15 s | no | keep the session working while the goal is IN_PROGRESS |
| Stop | - | `hooks/telegram-mirror.py` | 15 s | yes | mirror reply to Telegram (external repo) |
| PostToolUse | - | `scripts/context.sh post` | 10 s | no | context-window handoff warning |
| PostToolUse | - | `hooks/telegram-mirror.py` | 15 s | yes | Telegram mirror (external) |
| SessionStart | `startup\|compact\|clear` | `scripts/context.sh start` | 10 s | no | Italian + Telegram status; restore handoff/goal |
| PreCompact | `manual\|auto` | `scripts/context.sh precompact` | 10 s | no | print compaction instructions; write a mechanical handoff (R-45, D-84) |
| SessionEnd | - | `scripts/context.sh end` | 5 s | no | remove the session's detective marker and its own heavy-queue tickets (R-46, D-97) |
| PreToolUse | `Bash` | `hooks/guard-processes.sh` | 5 s | no | block endless waits and foreign kills |
| PreToolUse | `Bash`, `Edit\|Write\|NotebookEdit` | `hooks/detective-guard.sh` | 5 s | no | read-only guard while detective mode is on |
| PreToolUse | `Agent` | `hooks/agent-model-guard.sh` | 5 s | no | block agent launches that would run on Opus |
| UserPromptSubmit | - | `hooks/telegram-mirror.py` | none set | no | Telegram mirror (external) |
| PreToolUse | AskUserQuestion | `hooks/telegram-mirror.py` | default | no | mirror the question form to Telegram (external, added by telegram-router) |
| SubagentStart | - | `hooks/telegram-mirror.py` | default | no | subagent start notice (external, added by telegram-router) |
| SubagentStop | - | `hooks/telegram-mirror.py` | default | no | subagent end notice (external, added by telegram-router) |
| SubagentStop | - | `hooks/handback-length.sh` | 10 s | no | cap subagent report length |

Related settings: `statusLine` = guarded one-liner that runs `telegram-router/hooks/tgrouter-statusline.py` only if executable (else blank, exit 0); `env.CODEGRAPH_NO_PROMPT_HOOK=1` disables the CodeGraph prompt hook; `permissions.allow` pre-approves the routine scripts (pilot, watch, pr-wait, cleanup, costs, commit-task, on-base, isolate, shot, device, free-port, kickoff) in `~` form only (rules match the typed text literally, D-98), plus `git push` and `mcp__codegraph__*`.

All three owned hooks fail open: any parse/runtime error means exit 0 with no output (allow).

---

## hooks/guard-processes.sh (PreToolUse, Bash)
Heredoc bodies are dropped by `hooks/lib/strip-heredoc.awk` (shared with `detective-guard.sh`; `<<<` here-strings, arithmetic `<<` and heredocs inside `$(...)` handled). A new `hooks/lib` needs `./install.sh` once; until then the lib is missing and the hooks fail open.

Reads `tool_input.command`. Splits the command (heredoc bodies dropped; split on `; & |` newline), looks at the first real word of each segment (skipping env assignments, `sudo`/`env`/`nohup`/`time`/`nice`/`exec`/`command`/`xargs`/shell keywords; `timeout DURATION` remembered).

**Denies** (permissionDecision `deny`):
- `pkill`, `killall`.
- `sleep N` with total >= 300 s (units s/m/h/d, `inf`), or any `sleep` under `timeout >= 300`.
- `tail -f`/`-F`/`--follow` on `/dev/null`, or under `timeout >= 300`; `cat`/`read` with no file argument under `timeout >= 300` (pure stdin wait).
- Reason shown: "For your own jobs use TaskStop; for a port use ~/.claude/scripts/free-port.sh <port>; notifications wake you up by themselves."
- A polling loop (`until`/`while` keyword plus a `sleep` word, heredoc bodies ignored) not run under `timeout <duration> bash|sh -c '...'`. Reason: bound every wait loop (example recipe). The bounded check is textual: any such `timeout ... bash -c` in the command counts for all its loops.
- A subagent call (`agent_id` set) with `run_in_background: true` and a polling loop, bounded or not (it outlives the report). The hook now reads stdin once and takes `.tool_input.command`, `.tool_input.run_in_background`, `.agent_id`.
- `kill <pid>` where the pid exists and does **not** descend from this session's `claude` process (root = nearest `claude` ancestor; `GUARD_SESSION_PID` overrides, tests). Reason: it belongs to another chat or the user; a busy heavy queue (watch.sh) is waited for, hand work back saying "verification queued behind a long command, log: <log>"; own jobs: TaskStop.

**Allows**: everything else; `kill -l/-L`; job specs `%n`; `$VAR`/`$!`/`$(...)` targets (cannot be resolved statically); nonexistent pids; no `claude` ancestor found (hook run outside Claude).
**Why**: a past habit of endless waits/polling loops, and killing other chats' processes (shared machine).
**Known shortcut (code comment):** `; & |` inside quotes still split the command, so a quoted `"a; sleep 999"` is denied.
**Deny counter (D-92):** every deny calls `deny_count guard-processes <rule>` (`scripts/deny-count.sh`, sourced via the hook's real path; no-op if missing) with rule `bg-wait-loop`, `unbounded-loop`, `long-sleep`, `kill-by-name` or `foreign-pid`; never the command text.
**Test:** `scripts/guard-test.sh` (17 deny/allow cases plus counter checks).

## hooks/agent-model-guard.sh (PreToolUse, Agent)

Cost guard: denies an `Agent` launch that would run on the parent's Opus.
- Denies `subagent_type=implementer` with `model: opus` unless the prompt contains `OPUS-OK: <reason>`.
- If `model` is passed: allow.
- If no `model`: denies when the type is empty/`Explore`/`general-purpose`/`Plan`/`claude`, or when the agent definition (`~/.claude/agents/<type>.md`, or for `plugin:agent` types `~/.claude/plugins/cache/*/*/*/agents/<agent>.md`) has `model:` empty, `inherit` or `opus`.
- Deny counter (D-92): `deny_count agent-model-guard` with `opus-implementer`, `no-model` or `inherits-opus`.
- `CLAUDE_DIR` overrides `~/.claude` (used by `agent-guard-test.sh`, which builds a fake dir so the test does not depend on the host's plugin cache).
- Unknown type (no definition found), or any parse error: allow.
- Hint text: pass `model` explicitly: haiku for no-judgement work, sonnet otherwise, opus only for architecture/auth/crypto/persisted-data migrations.
- Mirrors the CLAUDE.md model policy; the pilot skill also mentions the guard.
- **Test:** `scripts/agent-guard-test.sh`.

## hooks/handback-length.sh (SubagentStop)

Blocks the subagent's stop **once** if its final report exceeds 40 lines (asks for <= 25, details in a file and cite the path).
- Report = `last_assistant_message`, overridden by the last `SubagentHandback` `message` or last text block in `agent_transcript_path`.
- Allows when `stop_hook_active` is true (second attempt), message empty, <= 40 lines, or any error.
- Output: `{"decision":"block","reason":"Your final report has N lines. Resend it in at most 25 lines; ..."}`.
- Aligns with the "report <= 15 lines" convention in the agent prompts (inferred: 40 is the enforcement threshold, 25 the request).
- **Test:** `scripts/agent-guard-test.sh`.

---

## scripts/pilot-stop.sh (Stop)

Sends Claude back to work with `{"decision":"block","reason":...}` while the session's autonomous goal is IN_PROGRESS; the reason contains retry count, the goal file, the first `in progress`/`todo` plan row, and the allowed exits (background job, `Questions` section, `pilot.sh close DONE|BLOCKED`).
Allows the stop when: project has its own `.claude/hooks/pilot-stop.sh` (or legacy `obiettivo-stop.sh`); no goal bound; goal DONE/BLOCKED/CANCELLED (links cleaned) or PAUSED; `background_tasks` non-empty; `## Questions` has an open item; cap reached (5 consecutive retries without goal-file change or 30 total: goal set PAUSED and a `systemMessage` shown). Overrides: `PILOT_MAX_IN_ROW`, `PILOT_MAX_TOTAL`. Details and test in [scripts.md](scripts.md#pilot-stopsh).

## scripts/context.sh (PostToolUse, SessionStart, PreCompact, SessionEnd)

- PostToolUse: injects `additionalContext` asking for a written handoff (goal Resume, kickoff/refactor state, or `handoff/<sid>.md`) when context reaches window-50k, then every +50k; main chat only.
- SessionStart (`startup|compact|clear`): injects "Reply to the user in Italian", the Telegram status line, and after `compact`/`clear` the handoff and IN_PROGRESS goal/kickoff hints.
- SessionStart first runs `health.sh` (before any jq code) and appends its one-line warning, if any, to the message. Without jq (R-49) the hooks that need it fail open (`context.sh` exits 0 and does nothing): then the health line `jq missing` is printed as plain stdout (added as context) so the failure is not silent.
- PreCompact (K-18): always exit 0, never exit 2 or a `decision` block. Stdout (exit 0) is the compaction instructions (about 400 chars, cap 10,000), printed before anything can fail. It then writes `handoff/<sid>.mechanical.md` (dir mode 700, file 600; never the model's `<sid>.md`, whatever its age): header `# Mechanical handoff (PreCompact <trigger>, <time>)`, open goal/kickoff file, branch, `git status --short` head 20 (`GIT_OPTIONAL_LOCKS=0 timeout 3`), last typed user message (string or `text` items; task-notification/command lines skipped; last 2 MB of the transcript, 1,500 chars), 4,000 chars in all. `start` with source `compact` injects the model file if present plus the mechanical one.
- Every subcommand ignores a `session_id` that is not `[A-Za-z0-9_-]+` (it builds file paths).
- SessionEnd: only for `reason` logout, prompt_input_exit or other (on clear/resume the process lives on: nothing is touched). Removes `$DETECTIVE_MARK_DIR/<sid>` and the `claude-heavy.queue` tickets whose watch.sh pid descends (ppid chain in `$PILOT_PROC`) from the ending claude process; if that process is not found, tickets are skipped (health.sh drops dead ones at next start). Never touches device locks; no network or git. Needs jq (without it, it does nothing).
- Hook JSON in, `hookSpecificOutput` out; never blocks. Details in [scripts.md](scripts.md#contextsh).

## External hook: telegram-mirror.py

Wired on Stop (async), PostToolUse (async) and UserPromptSubmit. Per CLAUDE.md it mirrors terminal text to Telegram when the channel is active (so agents must not duplicate it with `reply`). Implementation, tests (`test_mirror.py`) and the status line (`tgrouter-statusline.py`) belong to the telegram-router repo; this repo only links them.

## Observations

- Only `UserPromptSubmit` has no `timeout`.
- `context.sh` reads the window from the hardcoded `$HOME/.claude/settings.json`, so a copy of this repo only affects behaviour once installed there.
- `scripts/guard-test.sh` and `scripts/agent-guard-test.sh` test the files in `hooks/` by relative path (`../hooks`).

## hooks/detective-guard.sh (PreToolUse, Bash and Edit|Write|NotebookEdit)

Read-only guard for `/detective`. Armed per session by `scripts/detective-mode.sh on` (marker `$DETECTIVE_MARK_DIR/<session_id>`, default `/tmp/claude-<uid>/detective`); subagents share the parent's `session_id`, so they are covered. No marker, other session, marker idle for more than 120 min (`DETECTIVE_MAX_AGE_MIN`; every judged call while armed touches the marker, so it is an idle timeout), no session id or any parse error: exit 0 silently.
- **Edit/Write/NotebookEdit**: allowed only under `$DETECTIVE_NOTES_DIR` (default `~/.claude/detective`, realpath-normalized); else deny.
- **Bash**: heredoc bodies dropped by `hooks/lib/strip-heredoc.awk` (shared with `guard-processes.sh`, found via `readlink -f` of the hook; not `<<<` here-strings, arithmetic `<<`, or `<<` inside quotes); split on `; & | newline`; the command word of each segment judged after normalizing `\`, quotes, path, env assignments (also `A="a b"`) and wrappers (`env nohup time nice exec command builtin xargs timeout setsid stdbuf ionice`, and `watch.sh [opts] --` from any path, after which the command is judged; `if while until then do !`, with their option arguments); `command -v` is a lookup (allowed); `eval` and a bare `sh`/`bash` (pipe-to-shell) are denied; `sh -c '...'` bodies (options before `-c` allowed) scanned recursively. Denies rm, mv, cp, tee, dd, chmod, kill (not `-0`/`-l`), sudo, touch, mkdir, install, reboot/shutdown/poweroff, `sed -i`, `perl -i`, `find -delete/-exec`, `journalctl --vacuum/--rotate`, `curl -o/-O`, `wget` (except `-O -`/`--spider`), `tar` create/extract, and the mutating verbs of git (add, commit, config set, stash push, tag/branch create or delete, ...; `git fetch` stays allowed), systemctl (verb anywhere in the args), service, apt (not `-s`), dpkg, snap, flatpak, pip (also `python -m pip`), npm/pnpm/yarn, docker/podman (also `system|image|volume|container prune|rm`), crontab (not `-l`), gsettings, dconf, kwriteconfig*; plus any `>`, `>>`, `>|`, `&>`, `>&file`, `>(...)` to a target other than `/dev/null` or the notes dir (`2>&1`, `>&2` fine). `detective-mode.sh` is not a denied word: `detective-mode.sh off` always passes (a redirection after it is still judged). Goal: stop accidents by a cooperative model, not a sandbox.
- Reason shown: propose the command to the user as `! <command>`; the guard ends with `detective-mode.sh off`.
**Known shortcuts (code comment):** quoted `; & |` split segments; `$(...)`/backticks not scanned; `python -c`/`node -e`/`awk system()` writing files not detected; `source x.sh` allowed; MCP tools and ssh/adb remote commands are not guarded (skill rules cover them). The marker is per session, shared with subagents: one case per chat (K-09). A marker dated in the future counts as stale; without HOME and `DETECTIVE_NOTES_DIR` every Edit/Write is denied.
**Deny counter (D-92):** every deny writes `detective-guard` / `read-only` via `deny_count`.
**Test:** `scripts/detective-guard-test.sh`.
