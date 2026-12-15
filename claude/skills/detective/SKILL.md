---
name: detective
description: "Investigate a problem with the PC, a program, a repo or a service: intake, timeline, read-only sweep, known-bug search, falsifiable hypotheses, evidence-based report in Italian. Read-only until the report; fixes only on request."
argument-hint: "[problem description] (empty = resume an open case)"
disable-model-invocation: true
allowed-tools: Bash(~/.claude/scripts/detective-mode.sh *)
---

# Detective

Problem: `$ARGUMENTS`
Talk to the user in Italian; notebook, agent prompts and commands are English. Works from any folder: read no project docs. Code bug in the open repo with a clear symptom: say that a code-bug skill fits better (`diagnosing-bugs` for a simple case, `diagnosing-bugs-plus` otherwise, as `claude/CLAUDE.md` splits them) and ask whether to switch or go on here.
`DM` = `~/.claude/scripts/detective-mode.sh` · sweep commands and timeline sources: `${CLAUDE_SKILL_DIR}/sweep.md` · notebook template: `${CLAUDE_SKILL_DIR}/notebook.md`.
Questions: the global CLAUDE.md format (numbered options in text, no AskUserQuestion). At the start and end of each phase 1–6 send the short Telegram update described there (when the channel is active).

## Rules
1. **Read-only during phases 1–5.** The guard (`DM on`) denies state-changing commands and writes outside `~/.claude/detective/`; a deny means: propose the command to the user as `! <command>` with what it does and changes, and go on with other tests. sudo is always proposed this way. One case at a time per chat: the guard is shared by the chat and its subagents, so a second case or `DM off` from a parallel run disarms it for all. `DM off` runs as soon as the report is delivered, or the user abandons or suspends the case (set status `abandoned`, or leave `open`).
2. **Redaction.** Tokens, passwords, emails, user/chat ids, PINs, hostnames of private machines become `<REDACTED>` in the notebook, the report, agent prompts and web queries. Excerpts, never whole config files.
3. **Cost.** The main chat never reads whole logs: logs and sweeps go to haiku agents; heavy or long commands through `~/.claude/scripts/watch.sh --heavy <estimate> <log> -- <cmd>`.
4. **Scope.** This PC, and services reachable read-only (curl, dig, ping, ss). The phone only through `~/.claude/scripts/device.sh` and the rules in CLAUDE.md. No ssh to other machines. Never read `~/.claude/channels/` or `~/.config/pilot/pin/`. Claude session transcripts (`~/.claude/projects/`) only when the user explicitly allows it for this case: `grep` for the lines that matter, short redacted excerpts; grepping the current session's own transcript also matches your own grep commands. A case may span repos (own setup, a router, a tool): each proposed fix names the repo it belongs to.
5. **Evidence over inference.** Every claim in the notebook has a command and trimmed output, or a source with date. One log line is never the only evidence.
6. **Scratch files.** The guard denies writes outside `~/.claude/detective/`: prefer pipes and `python3 -I -c` reading only; a temporary file goes next to the notebook.

## Phase 0 — no arguments
`grep -l '^status: open' ~/.claude/detective/*.md` (directory missing = no cases: say so, ask for the problem). List cases with their `case:` line, ask which to resume. Resume: reread only that notebook, `DM on`, continue from the first empty section. A new description with open cases listed: ask whether it is a new case.

## Phase 1 — Intake
Ask only what the description lacks: symptom (what exactly, what is expected), since when, last time it worked, what changed (installs, updates, config, hardware). Classify the case type: `pc`, `program`, `repo`, `service` (several allowed). Create the notebook from `notebook.md` (drop the template's comments) at `~/.claude/detective/<YYYY-MM-DD>-<slug>.md` (slug: `[a-z0-9-]`, at most 40 characters) (Write tool, which creates the folder; do it before `DM on`), status `open`. Update the notebook with Edit as facts arrive. Then `DM on` and tell the user in one line that the investigation is read-only until the report.

## Phase 2 — Explore
Launch together (max 3) Agent calls with `model: haiku`: `general-purpose` for (b) (it needs web tools), `Explore` or `general-purpose` for (a) and (c); each returns ≤ 40 lines, evidence as command + trimmed output, secrets redacted. Their prompt carries: the read-only rule, the cap, the commands to run, no personal data.
- (a) **Sweep + timeline**: the sweep of every case type from `sweep.md` plus the timeline sources. Returns versions found, anomalies, dated changes.
- (b) **Known bugs**: web search for the exact versions from (a) (run after (a) when versions are unknown; versions come from the sweep, never from memory). Prompt template:
  > Search the web for known bugs matching: <symptom in generic words>, in <program> <exact version> on <distro/kernel>. Use only these terms; no names, paths, hostnames, emails or ids. Return ≤ 25 lines: per hit the source URL, its date, the affected versions, the stated cause or workaround, and whether it matches our versions. Say "nothing found" when so; do not guess.
- (c) **Logs**: for the specific program or service, read its logs with `tail`/`grep` only, around the time of the symptom. Returns the first error of the episode (not the loudest), its timestamp, and what precedes it.
Record the results in the notebook (Sweep summary, Timeline, Known bugs).

## Phase 3 — Facts
Fill the IS / IS NOT table (what, where, when, extent) and the Timeline from the evidence, marking changes between the last good moment and the first bad one. Define the **symptom command**: a read-only command that shows the symptom; run it and record command, output, date. If none exists, write "cannot reproduce read-only" and what was tried. Reproduce the symptom only when harmless: no state change, and anything that starts a process (a server, a daemon) runs under a short `timeout` and leaves nothing behind. No hypotheses before this phase is written.

## Phase 4 — Hypotheses
3–5, ranked by likelihood, mutually exclusive where possible, each with: prediction ("If X, then <observation>"), a refuting read-only test chosen to discriminate between hypotheses, and the expected outcome if true. Write all three in the notebook **before** running any test. Facts from phases 2–3 that already point at a cause still go through this: the winner gets a refuting test and at least two real alternatives. Show the ranked list to the user in Italian and proceed without waiting; the user may interrupt or re-rank.

## Phase 5 — Verify
Run the tests, best discriminating first; record observed and verdict (confirmed | refuted | inconclusive) per hypothesis. Techniques:
- **Slowness**: baseline measurement first (times, CPU, IO, `vmstat`/`iostat`), then compare.
- **Known-good state**: compare with the last good state: `git log`/`git diff` between commits (bisect by reading), previous package version, another user or a clean profile. A test that needs a change is proposed as `! <command>`, one change at a time.
- **Counterevidence**: before concluding, try to refute the winner: what else predicts the same observation, what is still not excluded. Record it.
All refuted: one second round of 3–5 hypotheses from the new evidence (notebook section Round 2). At most 2 rounds, then the report with what stays open.

## Phase 6 — Report
`DM off` first. Then write in the chat, Italian, ≤ ~15 lines, the cause first in plain words, technical terms glossed on first use (global "say what it is" rule):
```
Causa: <one or two sentences, plain words>
Prove: <2-4 items: comando -> output ridotto>
Sicurezza: alta|media|bassa — <tests that confirmed it, what is not excluded>
Correzione proposta: <what to change; sudo and changes as `! comando`>
Aperto: <only if unsolved: what is left and the next test>
```
Confidence: high only with a confirming test and a failed refutation; medium without a discriminating test; low from timeline or logs alone. Write the Verdict in the notebook and set status `solved` or `open`.
Branches:
- Cause is a **code bug in a repo**: propose the handoff to `diagnosing-bugs-plus`, wait for a yes, then give it the symptom command, the evidence and the notebook path; it starts from the vendored Phase 1 via its intake.
- Cause is a bug in **third-party software**: propose a workaround only (no upstream report draft).

## Phase 7 — Fix (only on request)
Nothing changes without the user asking and saying yes. Non-sudo changes: apply after the yes, one at a time. sudo changes: the user runs them as `! <command>`. Then rerun the symptom command and the confirming test, record both in the notebook Fix section, set the status. The guard is off by now; keep the changes minimal and listed.
