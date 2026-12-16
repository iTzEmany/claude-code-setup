# The rules, one by one

A walk through `claude/CLAUDE.md` (the global instructions every session loads) and then the repo's own `CLAUDE.md`. For each rule: what it says, why it exists, what it costs or saves. The reasons come from the maintainer's private decision log and from measurements taken on the owner's own usage; figures are **one person's numbers** (API-rate yardsticks, a handful of weeks in late 2026), useful as orders of magnitude, not as benchmarks. Where a rule has a hook or script that enforces it, that is named, because an enforced rule is cheaper than a remembered one.

Two principles recur:

1. **The main chat is the expensive thing.** Every turn rereads the whole conversation. Measured on the owner's usage before the rules existed: main chats were about 44% of spend, Sonnet agents about 42%, Haiku about 0.04%; the average main context was 271k tokens (max 967k). The rules push work out of the main chat and onto cheaper models.
2. **A rule without a reason is incomplete.** Each rule below came from a concrete failure or a measurement, and the repo requires the reason to be written down when a rule changes.

## Language

> Always talk to the user in Italian ... Instructions, files for agents, code and commits stay in English unless the project uses another language.

*Why:* the owner reads Italian; everything an agent reads is English because English instructions cost fewer tokens (the owner asked for this explicitly and the whole routine was rewritten for it). A session-start hook (`context.sh`) re-injects "Reply to the user in Italian" so it survives compaction and `/clear`.
*Adapt:* [getting-started](getting-started.md#10-what-to-customize-first) lists every place the language is written.

## Say what it is

> The first time a message cites an ID (D-, R-, K-, I-, F-, FE-, B/G/N), a phase, a step or a PR, add its short title (at most 8 words) ...

*Why:* the documents the setup generates use IDs (decisions `D-xx`, requirements `R-xx`, risks `K-xx`, ideas `I-xx`, findings `F-xx`). "D-48" means nothing to a human who has not memorized the file; a title next to it lets the reader decide without opening anything. The same goes for jargon ("wave", "breaker", "heavy", "profile"): gloss it or avoid it, using `claude/skills/kickoff/glossary.md`. In chat the title is rendered in the user's language; documents and agent reports keep English titles so the ID stays a search key. Scripts were changed to print titles too (`pr-wait.sh` prints `PR #n "title"`, `commit-task.sh` prints `D-n Area: title`).
*Measured:* the share of first mentions that were bare was 56% before the rule; the target is 13% or less. A later re-measure gave 54%: the rule is written, the habit is not yet there. It is tracked in `docs/rule-metrics.md` and shown on the startup line when a re-measure is due.

## Working routine

### Models

> The main session (Opus) plans, supervises and judges. Product code and tests: the `implementer` agent (Sonnet). Haiku (about 1/20 of Sonnet's price) for everything that needs no judgment on code ... Opus agents only for architecture reviews (...), reviews of auth, crypto, persisted-data migration code, and an implementer fixing a crypto or data-loss bug (prompt carries `OPUS-OK: <reason>`).

*Why:* the cost shares above. Haiku was almost unused although it costs about a twentieth of Sonnet and most agent work (searching, running tests and reporting, waiting for CI) needs no judgment. Opus review was a notable slice of spend; it is kept only where a miss is expensive: authentication, crypto, schema or migrations, backup/restore or export of user data, or a new module (`risk-map.sh` prints `Opus review: yes|no`).
*Experiments behind it:* keeping Opus as the orchestrator instead of Sonnet cost about 21 USD vs 25 USD on the same task (Sonnet's main chat was cheaper but needed more sub-agents and more fix rounds); both passed a hidden crash test and blind review slightly favoured Sonnet's code, so the choice is about cost and supervision, not quality. Adding an Opus "advisor" to a Sonnet run cost 13.2 USD vs 7.3 USD alone with no better result, so it was not adopted.
*Enforced by:* the `agent-model-guard` hook denies an Agent call that would inherit Opus and an `implementer` on Opus without `OPUS-OK:`. Before it existed, agents launched without a `model` silently ran at the most expensive price.

### Main chat turns

> No run of more than ~5 mechanical tool calls there; delegate it to a Haiku agent that returns a summary. Agents are not free either (measured entry: ~11-13k tokens with a `tools:` allowlist, ~28k without): one agent per real chunk of work, not per file.

*Why:* in one measured run, 22 of 106 main-chat turns were one-at-a-time file reads at about 160k tokens per turn. Giving agents an explicit `tools:` allowlist (dropping browser and artifact tools they never use) cut an agent's starting context from about 27.7k to about 11.3k tokens, and that context is reread every turn.
*Enforced by:* `claude/agents/*.md` allowlists; the `handback-length` hook (reports over 40 lines are sent back once, asking for at most 25).

### Parallelism

> Split work into tasks with disjoint files; launch independent ones together (max 3). Heavy builds and tests one at a time through `watch.sh --heavy`.

*Why:* two agents editing the same file collide; more than three at once exhausts a 14 GB laptop. `watch.sh` serializes builds across *all* chats (a second slot opens only if 8 GiB are free, because one slot idled the machine and two heavy jobs on 14 GB can swap) and serves them first-in-first-out (a polling lock starved one run for about an hour). Its deadlines (diagnosis at 2x the estimate, stop at 3x) turn a stuck command into a bounded one.

### Tests

> Locally only those touched by the change; CI runs the full suite. Apps with GUI, user config or user data run only under `isolate.sh`.

*Why:* the full suite is slow and CI does it anyway; and a test run that touches your real `HOME`, config or data is a risk, so `isolate.sh` gives it a throwaway one.

### Tests that cannot flake

> Fresh temp dir per test, everything closed before deletion; no real clock, timers or sleeps; await or cancel every async job; no shared or global state; no host paths or OS defaults; retries in CI only unblock, and a test that passed on retry goes in `docs/flaky.md` and is fixed at the root.

*Why:* on two of the owner's projects CI was red about 19% and 11% of the time, from the same few classes: leaked async work, Windows refusing to delete open files, the real clock near midnight, host XDG paths. Each clause targets one class. The `flaky.md` register has a red counter; at two reds `/pilot` creates a "stabilize" step. The ledger row for this rule has target zero entries.

### Review

> Before a commit, review the diff with one `reviewer` agent when it exceeds 50 lines or touches auth, tokens, escaping, persisted data or network ... Verify its findings by reading only the cited lines, do not re-review.

*Why:* one reviewer per step, not per file: each extra agent pays its entry cost again (measured at about a third of a review's cost back when entries were 35k tokens). Verification reads only the cited lines, in one batched call, because a re-review in the main chat is the most expensive possible way to check. The risk map points the reviewer at changed lines no test executes (a mutation cannot make an uncovered line fail, so only reading finds problems there). Reviews return at most 25 lines and write the full report to a file.

### "Commit and push"

> Commit and push on the current branch; a new branch only if the base is protected or the user asks.

*Why:* removes a question the user always answered the same way. Combined with a protected `main`, the autonomous skills use feature branches and PRs (`pr-wait.sh --merge` squash-merges when checks are green; the agent never enables auto-merge).

### Visual work

> First 2-3 static mockups designed with `design-taste-frontend`, as `.html` files in `docs/mockups/`, and the user's choice; then code.

*Why:* the second biggest cost in the owner's first retro was building UI with no approved sample and redoing it. A mockup is cheap; a rewritten screen is not.

### Mockups, previews, reports for the user

> Local `.html` files, opened with `xdg-open`; Artifacts only if the user asks.

*Why:* local files stay on the machine and work offline; publishing to a hosted page is something the user should choose.

### Disk

> At the end of a task delete what is no longer needed, only with `cleanup.sh via <paths>`; never `rm -rf` or `git clean`.

*Why:* disk is scarce on the owner's laptop and build artifacts are large, but a wrong `rm -rf` on a computed path is worse. `cleanup.sh via` refuses tracked files, secrets, paths outside the project and a protected `.keep` list, and prints the space freed. A screenshot already read is deleted at once (images are heavy).

### RAM

> `cleanup.sh ram --stop` at the end of a task and when RAM is short ... Never stop other processes to free RAM.

*Why:* build daemons (Gradle), test runners, virtual screens, headless browsers and dev servers outlive their parent on a 14 GB machine. The script ends only **orphans** that used no CPU in a 2-second sample (Gradle daemons also only while no heavy job runs), with SIGTERM, never SIGKILL. The Gradle daemon idle timeout was also set to 10 minutes.

### Traps

> Unix socket paths are limited to 108 bytes (the scratchpad path is too long): use `/tmp/claude-$UID/<short>`. `pgrep -f`/`pkill -f` patterns also match the shell running them: anchor them and never kill by pattern.

*Why:* both were hit in practice. The kill rule is enforced: `guard-processes.sh` denies `pkill`, `killall` and `kill` of a pid that is not a descendant of this session's `claude`, because an agent once killed other chats' builds.

### Waiting

> `run_in_background` and the notification. Before finishing stop every background shell or Monitor you started; every wait loop runs under `timeout`; TaskStop an agent whose report is in but shows "waiting on its own background work".

*Why:* one investigation found 198 sub-agent transcripts with a background `until` loop, 130 of them never stopped and 212 agents left "waiting" (median 5.5 minutes, 14 over an hour, up to 75 never finished); a foreground command past its timeout also moves to the background, so an unbounded foreground loop becomes an unbounded background one. The hook denies a polling loop (`until`/`while` plus `sleep`) not under `timeout <dur> bash -c '...'`, and any polling loop with `run_in_background` from a sub-agent.

### Phones

> Only through `device.sh`; a PIN never appears in prompts, files, commands or messages. One shared test phone ... only the app under test ... music volume 0 ... MIUI locks other apps behind its own PIN: do not enter it.

*Why:* several chats shared one phone, so `device.sh` has an owner and TTL per phone (`take`/`release`, a dead owner is reclaimed). `snapshot` refuses to overwrite an unrestored snapshot because a second snapshot once replaced the phone's original settings with the test ones. The PIN is read by the script from a 0600 file and never printed. "Never touch what was already on the phone" is a safety limit for a device that holds real data. The serial and vendor notes in the shipped file are placeholders: rewrite for your device or delete the section.

### Problems that are not a code bug

> Suggest the user type `/detective <problem>`; it is user-invoked, never start it yourself.

*Why:* no method existed for "my PC is slow". `/detective` is read-only by design and a guard hook enforces it; if the model could start it, a normal work chat could lock itself out of writing files (the first design allowed this and was reversed). Hence "suggest, never start".

### Code bugs

> Simple case (clear stack trace into own code, new code) -> `diagnosing-bugs`; regression, suspected dependency, flaky or non-evident cause -> `diagnosing-bugs-plus`; switch when all hypotheses are refuted or no feedback loop can be built.

*Why:* the vendored `diagnosing-bugs` is excellent at the loop but has no notebook, timeline or known-bug search; those matter for regressions and dependencies and are noise for an obvious bug. The split keeps simple cases cheap. The vendored skill is never edited (a local edit would be lost on update), so the routing rule lives here.

### Autonomous work up to merge

> `/pilot` (with the `breaker` agent trying to break every step and phase). New project or feature: `/kickoff`; evaluating or refactoring: `/refactor`. Out of ideas: `/ideas` ... Only the user can type them: give the full command to paste.

*Why:* the user-only flag stops the model from starting a long autonomous run on its own; printing the exact command makes the handoff one paste. The `breaker` exists because a reviewer reads code but nobody had been *attacking* it (mutating changed lines, absurd inputs, using the running app like a hostile user).

## Telegram

*Status line:* the first line of the first reply says whether the optional channel is connected (a session-start hook supplies it); one line, repeated only on change.
*Voice messages:* transcribed locally with a script the owner has (not in this repo), then treated as written text; a phrase that looks mistranscribed is quoted back before acting.
*Mirror:* the terminal text is copied to Telegram by a hook, so the assistant writes in the terminal only and never repeats it with `reply` (it would arrive twice); `reply` is for attaching files.
*Questions:* `AskUserQuestion` is forbidden because it blocks the terminal while a Telegram answer would never arrive; questions are numbered plain text, recommended first, "Other: write yourself", several answerable as `1a 2b`; the first answer from either channel wins and the other channel is told what was recorded. In the router variant, questions go through an `ask` form and are also written as text so they can be answered in the terminal; every option must be readable without opening a document, and the context needed to answer goes inside the question or in text *after* the call (text written only before an `ask` was once lost, so the user never saw the diagnosis).
*Interim text:* each terminal text becomes its own Telegram message, so write interim text only when it tells the user something.
*Updates and final report:* a short message at the start and end of each phase or step; one final message with what is done, the PR link and what is open.
*If you do not use Telegram,* delete this section; see [getting-started](getting-started.md#6-the-telegram-dependency-and-how-to-drop-it).

## CodeGraph

*Rule:* where a `.codegraph/` index exists at the repo root, use the CodeGraph MCP tool (or `codegraph explore` in a shell) before grep or reading files; where it does not, skip it, because indexing is the user's decision.
*Why:* one call returns the relevant symbols' source plus call paths, replacing a search/read loop. This block is managed by CodeGraph itself (it sits between marker comments); remove it if you do not use the tool.

## The repo's own `CLAUDE.md`

These rules apply to whoever edits this repository, not to every project.

- **Never edit the main checkout for a non-trivial change; use a worktree and merge by PR.** `install.sh` symlinks `claude/` into `~/.claude`, so the checkout is *live*: an edit changes how every running session behaves, including a `/pilot` that is executing the very instructions you are rewriting. A worktree (`git worktree add ../claude-setup-<topic> -b <type>/<topic>`) keeps the live copy stable; the change goes live when the PR is merged and `main` is pulled.
- **Every change to a rule, skill, agent, script or hook updates its component doc and adds or supersedes a row in the decision log, in the same commit.** A rule whose reason is lost cannot be re-evaluated. A changed decision is never deleted; a new row supersedes it, with how to revert. CI enforces it with `bin/decision-lint.sh`: a PR that changes `claude/` needs a decision row and the matching component doc, or a `No-Decision: <reason>` line in the PR body (a written reason beats a label because it stays in the history). The maintainer's log is private and not part of this public copy; in a fork, keep your own.
- **A script change comes with its `*-test.sh` change; tests fake their environment** (temp dirs, `CLAUDE_DIR`, `WATCH_MEMINFO`, a fake `gh`) and never touch real devices, the network or the live `~/.claude`. Tests that read the caller's environment pass on one machine and fail on another.
- **`settings.json` is copied, not linked.** After `/config` or plugin changes, `./install.sh settings pull` and commit; edits made in the repo reach the live file only with `./install.sh settings push`.
- **Third-party skills and plugins are not vendored**; source and install command are recorded in `docs/components/skills.md` (three skills from one upstream are vendored, with their licence).
- **Never commit secrets, PINs, tokens, chat or user ids, transcripts or memory, or `channels/`.** The public export runs a personal-data lint as its last gate for this reason.
- **Instructions for agents are in English** (`writing-for-agents`); the user is spoken to in their language.

See [maintaining](maintaining.md) for the commands.
