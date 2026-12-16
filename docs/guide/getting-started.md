# Getting started

This setup is one person's global Claude Code configuration. Installing it replaces how every Claude Code session on your machine behaves, so read this page first and install on purpose, not by reflex.

## 1. Prerequisites

Checked against `install.sh`, `claude/settings.json` and the scripts.

| Tool | Needed for | Required? |
|---|---|---|
| Linux, bash 5, GNU coreutils (`timeout`, `flock` from util-linux) | everything; the scripts use `/proc`, `flock`, GNU `date`/`sed` | yes |
| `git` | worktrees, commits, `on-base.sh`, `commit-task.sh` | yes |
| `jq` | hooks and `context.sh` (without it they fail open and do nothing); `install.sh --check` reports it missing | yes in practice |
| `python3` | `health.sh` checks, `evals.py`, `bin/*.py` | yes |
| Claude Code CLI (`claude`) | the thing being configured; the evals timer expects it at `~/.local/bin/claude` | yes |
| `gh` (logged in: `gh auth status`) | `pr-wait.sh`, `github-ci`, `/pilot` PR flow | for the PR workflow |
| systemd user session | the weekly evals timer; `install.sh` skips it quietly when `systemctl` is absent | optional |
| `adb` | `device.sh` (shared Android test phone) | only with a phone |
| `google-chrome` and ImageMagick `montage` | `shot.sh` screenshot sheets (mockups, visual checks) | only for visual work |
| `xvfb-run` | `isolate.sh --xvfb` (run a GUI app off-screen) | only for GUI apps |
| `ss` (iproute2) | `free-port.sh` | rarely |
| `node` / `npx` | installing third-party skills | for those skills |
| `uv` | installing `markitdown` for `reading-documents` | for that skill |
| `shellcheck` | `shellcheck -S error ...` as in CI | optional, maintainers only |

The setup talks to its owner in **Italian** (see step 6 to change that) and is tuned to a 14 GB laptop with little disk, one shared test phone and an optional Telegram bridge. None of that is required, but expect to edit the numbers.

## 2. Look before you install

```bash
git clone <this repo> ~/projects/claude-setup
cd ~/projects/claude-setup
./install.sh --check
```

`--check` changes nothing. For every managed path it prints `ok`, `MISSING` (will be linked) or `NOT LINK` (a real file or directory is in the way), then `ok`/`DRIFT` for `settings.json`. It exits 1 on any problem, so on a fresh machine "MISSING" lines and exit 1 are normal.

Managed paths (relative to `claude/`): `CLAUDE.md`, the whole `agents/` and `scripts/` directories, each file under `hooks/` (including `hooks/lib`), each folder under `skills/`, and each file under `systemd/` (linked into `~/.config/systemd/user/`, or `$XDG_CONFIG_HOME/systemd/user/`). `settings.json` is handled separately (step 4).

## 3. Install

```bash
./install.sh
```

What it does, in order:

1. **Refuses first, changes nothing**, if any live path that is a real file or directory differs from the repo (`refusing: <path> differs from the repo; copy the change into <repo path> first`). This protects edits you made in `~/.claude`. To adopt this setup over your own: merge your changes into the repo copy (or move your files away) and run again. A live copy identical to the repo's is replaced without complaint.
2. Moves each existing real path to `~/.claude/backups/pre-claude-setup-<timestamp>/` and creates a symlink to the repo. Because `agents/` and `scripts/` are linked as whole directories, you cannot keep private files in them next to the repo's. Hooks, skills and units are linked per file/folder, so your own hooks and skills coexist.
3. Copies `claude/settings.json` to `~/.claude/settings.json` **only if that file does not exist**. An existing one is never touched by the plain install.
4. If `systemctl` is available: `daemon-reload` always, and `enable --now claude-evals.timer` only when that timer link was just created (so a later `systemctl --user disable` sticks). See step 5.
5. Runs `--check` and prints the result.

The repo is now the source of truth: edit files in the clone and the live `~/.claude` changes immediately (they are symlinks). Keep the clone where it is, and read [maintaining](maintaining.md) before changing it.

## 4. `settings.json`

Claude Code rewrites `settings.json` itself (`/config`, plugin installs), which would turn a symlink into a plain file. So it is **copied**, not linked, and kept in sync by hand:

```bash
./install.sh settings diff   # live vs repo (unified diff, repo is the "-" side of "diff -u repo live")
./install.sh settings pull   # live -> repo (after /config or a plugin change; then commit)
./install.sh settings push   # repo -> live (prints the diff first)
```

`pull` and `push` do nothing when the files already match. `push` first saves the live file as `settings.json.bak.<timestamp>` and keeps the 5 newest backups. There is deliberately no confirmation prompt (agents run these without a terminal), so read the diff it prints.

If you already have a `settings.json`, do not `push` blindly: it replaces the whole file. Merge by hand instead, keeping at least the `hooks` block (the guards, the `/pilot` stop hook and `context.sh` live there) and the `permissions.allow` entries for the scripts.

Things in the shipped file you should review before it reaches your machine:

- `permissions.defaultMode` is `"auto"` and `autoMode.environment` describes the owner's trust model (trusted repo, protected `main`, `.env` never read, test devices). Rewrite that text for yourself or remove `autoMode` and set your own mode.
- `permissions.allow` pre-approves `git push:*` and every routine script under `~/.claude/scripts/`. Bash permission rules match the typed command literally, so they use the `~/...` form.
- `model`, `effortLevel`, `modelSettings`, `autoCompactWindow` (400000; `context.sh` reads this value to decide when to ask for a handoff) and `theme` are personal preferences.
- `autoMode.environment` contains `github.com/<your-github-user>`: replace it.
- `enabledPlugins` and `extraKnownMarketplaces`: see step 7.

## 5. Placeholders to replace

The public copy was sanitized. Find what is left:

```bash
grep -rn '<PHONE_SERIAL>\|<your-github-user>' .
grep -rn 'projects/telegram-router' claude/settings.json
```

| Placeholder | Where | What to do |
|---|---|---|
| `<PHONE_SERIAL>` | the **Phones** section of `claude/CLAUDE.md` | put your test phone's `adb devices` serial, or delete the whole Phones section if you have none |
| `<your-github-user>` | `claude/settings.json` (`autoMode.environment`) | your account, or remove that line |
| `~/projects/telegram-router` | `claude/settings.json` (`statusLine`) | see the next section |
| `~/projects/<repo>` | examples in docs | none; examples only |

The phone PIN is never stored in the repo. `device.sh unlock` reads it from `~/.config/pilot/pin/<serial>` (mode 0600, otherwise refused) and never prints it; create that file yourself if you want unlocking.

## 6. The Telegram dependency (and how to drop it)

Telegram is optional and lives in a separate project this repo does not contain (a "telegram-router": a mirror hook, a status line, a chat plugin). The repo only references it:

- `claude/settings.json` registers `$HOME/.claude/hooks/telegram-mirror.py` on `Stop`, `PostToolUse`, `UserPromptSubmit`, `PreToolUse` (matcher `AskUserQuestion`), `SubagentStart` and `SubagentStop`. That file is **not** in this repo and `install.sh` does not create it.
- `statusLine` runs `.../telegram-router/hooks/tgrouter-statusline.py` only if it is executable, otherwise prints nothing.
- `context.sh start` prints a Telegram status line (it asks a `telegram-router` binary if present, else looks for `--channels` in the process ancestry).
- `claude/CLAUDE.md` has a **Telegram** section and the question format ("no `AskUserQuestion`, write numbered options as text") exists for it.
- `health.sh` warns `hook not found: telegram-mirror.py` while the file is missing.

To run without it:

1. In `claude/settings.json` delete every hook entry whose command is `telegram-mirror.py` (six places; if a `hooks` entry becomes empty, remove the entry) and the `statusLine` block. Then `./install.sh settings push`.
2. In `claude/CLAUDE.md` delete the **Telegram** section.
3. Decide how questions reach you. The shipped rule forbids `AskUserQuestion` because it blocks the terminal while a Telegram answer never arrives. Without Telegram that reason is gone: change the **Questions** rule accordingly. The skills already say "AskUserQuestion only when Telegram is not active".
4. The first line of each session's startup message will keep saying Telegram is not connected, which is harmless. To remove it, drop the `telegram_line` call in `claude/scripts/context.sh`.

## 7. Third-party skills and plugins

Not vendored (except three, below). Install what you want; the setup degrades gracefully when one is missing.

| Skill | Source | Used for |
|---|---|---|
| `find-skills` | vercel-labs/skills | discover and install skills (kickoff round 9) |
| `design-taste-frontend` | Leonxlnx/taste-skill | UI mockups before UI code (kickoff round 5, refactor ui, `/pilot` visual goals) |
| `accessibility` | addyosmani/web-quality-skills | WCAG audit in `/refactor ui` |
| `web-perf` | cloudflare/skills | Core Web Vitals in `/refactor ui` and `build` |
| `refactoring-patterns` | wondelai/skills | smell catalog in `/refactor structure` |

One install form for all of them (add `-g` for a global install):

```bash
npx skills add https://github.com/<owner>/<repo> --skill <name> -a claude-code -y --copy -g
```

`reading-documents` needs `markitdown`, which `install.sh` does not install: `uv tool install 'markitdown[docx,pptx,xlsx,xls,pdf,outlook]'` (about 288 MB; document extras only, no image captioning or audio transcription, which would send files to web services).

Vendored from [mattpocock/skills](https://github.com/mattpocock/skills) (MIT, kept in the repo): `diagnosing-bugs`, `writing-for-agents`, `retro`. Do not edit the first two; the guide's [skills](skills.md) page explains how local rules are layered on top.

Plugins in `settings.json` (`enabledPlugins`): `pr-review-toolkit@claude-plugins-official` and `ponytail@ponytail` are on (the second needs the `ponytail` marketplace from `extraKnownMarketplaces`), `cc-plugin-you-should-know@builtin` is on; several others are present but `false`. Read a plugin's hooks before enabling it. `refactor` also calls agents from `pr-review-toolkit` and skills from `ponytail`; without them those scans are skipped or narrower.

## 8. The weekly evals timer

`claude/systemd/claude-evals.{service,timer}` run `evals.py`, which feeds four fixed prompts (`claude/evals/*.json`) to `claude -p` and checks that the model picks the right skill or agent (for example, a regression goes to `diagnosing-bugs-plus`, a "my PC is slow" prompt must suggest `/detective` without starting it). Up to 3 runs per case, pass at 2 of 3, capped at about 2 USD per full run and 0.30 USD per call. **These are real API calls that cost money**, and they run weekly once the timer is enabled. The case prompts are in Italian.

```bash
systemctl --user list-timers claude-evals.timer     # is it on?
systemctl --user disable --now claude-evals.timer   # turn it off; install.sh will not re-enable it
systemctl --user start claude-evals.service         # run once now
python3 -I ~/.claude/scripts/evals.py --self-check  # no cost: tests the runner itself
```

Results go to `~/.claude/state/evals/last.json`; the startup health line mentions a failed or stale result only while the timer link exists. If your `claude` is not at `~/.local/bin/claude`, edit the `ExecStart` in the service file.

## 9. Verify it works

```bash
./install.sh --check                       # all "ok", exit 0
bash claude/scripts/guard-test.sh          # one script's self-test (all of them: bin/test-all.sh)
~/.claude/scripts/watch.sh --heavy 5m /tmp/setup-tests.log -- bin/test-all.sh   # whole suite
```

Then start a **new** Claude Code session. At session start the setup injects "Reply to the user in Italian" plus the Telegram status, and prints one warning line only if something is wrong (jq missing, a link missing, settings drift, a hook command that does not resolve, ...), each with its fix command. A silent start means healthy. Quick behaviour checks: ask Claude to run `pkill foo` (the guard denies it), or to launch an Explore agent without a model (denied until a model is passed).

## 10. What to customize first

1. **Language.** The rule is the first line of `claude/CLAUDE.md`. Also change: the message injected by `claude/scripts/context.sh` ("Reply to the user in Italian"), the "Talk to the user in Italian" lines in the `claude/skills/*/SKILL.md` files, the Italian report blocks of `detective` and `diagnosing-bugs-plus`, the "Say what it is" rule (it renders ID titles in Italian), and the eval prompts. `grep -rli italian claude/` finds them all. Instructions for agents can stay English.
2. **Phones.** Fill in or delete the Phones section (step 5). If you have no phone, `device.sh` is never called.
3. **Model routine.** The **Models** rule and `claude/agents/*.md` (`model:`, `effort:`) encode "Opus plans, Sonnet codes, Haiku for mechanical work". Adjust to the models and budget you have; the `agent-model-guard` hook enforces it, so loosen the rule and the hook together (see [rules](rules.md) and [hooks](hooks.md)).
4. **Disk and RAM.** The **Disk** and **RAM** rules assume little disk and 14 GB RAM; `watch.sh` allows a second heavy job only when 8 GiB are available. Change the numbers to your machine.
5. **Settings** (step 4): `autoMode`, `defaultMode`, `permissions.allow`, model and effort.
6. **Hooks you do not want.** Remove an entry from `settings.json` and push it; every guard fails open and can be dropped independently.

## 11. Uninstall or revert

- **Links:** every managed path is a symlink into the clone. Remove the symlinks you want gone (`ls -l ~/.claude`), then move the originals back from `~/.claude/backups/pre-claude-setup-<timestamp>/` (it mirrors the layout of `~/.claude`). `./install.sh --check` lists which are still links.
- **Settings:** `./install.sh settings push` leaves `~/.claude/settings.json.bak.<timestamp>` (5 newest kept); copy one back to undo.
- **Timer:** `systemctl --user disable --now claude-evals.timer`, then remove the two links in `~/.config/systemd/user/` and run `systemctl --user daemon-reload`.
- **State you may want to delete afterwards:** `~/.claude/pilot/` (goal files), `~/.claude/detective/` and `~/.claude/diagnosis/` (case notebooks), `~/.claude/state/` (deny counters, eval and rule-metric results). The scripts never delete these themselves.
