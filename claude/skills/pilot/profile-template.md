# Pilot profile — <project>

> Read by `/pilot` at start. Written by `/kickoff`, or derived by `/pilot` the first time (then hand-corrected).
> Legacy name: `.claude/obiettivo.md` is still read when `.claude/pilot.md` is missing; do not rename it in existing projects.
> Short: point to docs, do not copy them.

## Docs to read at start
- `CLAUDE.md`, `docs/action-plan.md`, the decisions file (`docs/decisions.md` or the project's existing name), `docs/handoff.md`, `docs/gotchas.md` (those that exist)
- On demand, only the part the step touches: `docs/…`

## Mode
- **PR** (GitHub remote with CI: branch → PR → squash merge by `pr-wait.sh --merge` once checks are green) or **local** (checkpoint commits, no push)
- Base branch: `main` · branch names: `<type>/<description>` · commit language: <language>, Conventional Commits
- Required CI checks: `<names>` (CI runs the **full suite**)

## Verification
| Level | Command | Estimate |
|---|---|---|
| fast checks (< 30 s, every commit) | `<e.g. scripts/fast-checks.sh>` | 30s |
| targeted (tests of touched files) | `<e.g. npx vitest related --run <files…>>` | 1m |
| fast static (lint + types) | `<e.g. npm run lint && npx tsc --noEmit>` | 2m |
| full suite (only at phase end in local mode, or if test-strategist asks) | `<e.g. npm test>` | 5m |
| build | `<e.g. npm run build>` | 3m |
| coverage (targeted tests writing lcov, for `risk-map.sh`; omit the row if the stack has none) | `<e.g. npx vitest related --run --coverage --coverage.reporter=lcov <files…>` → `coverage/lcov.info`> | 2m |
| CI wait (estimate passed to `pr-wait.sh`) | — | 10m |

## Parallelism
- Screenshot widths: 360,1440
- Implementation agents at once: 3 (2 if available RAM < 4 GB at start)
- Heavy commands (build, test): always `watch.sh --heavy`, one at a time on the whole PC
- Steps (PRs) in parallel, one worktree each: only with free disk ≥ 20 % (a worktree duplicates build artifacts)
- Worktree setup: `<e.g. ln -s ../repo/.venv .venv; cp -a .godot .>` (run by `pilot.sh worktree`)
- Known flaky tests: docs/flaky.md (name · symptom · since)

## Cleanup (only with `cleanup.sh via`)
| When | What |
|---|---|
| after each merged step | `<e.g. build/app/outputs/ already tested, coverage/, step logs>` |
| end of phase | `<e.g. platform builds the next phase does not touch>` |
| disk ≥ 90 % | `<e.g. incremental caches: target/debug/incremental, .dart_tool/build>` |
| never | `<e.g. dependency caches while disk < 95 %, models/, user data>` |

## Project extra rules
- Risk areas (reviewer effort high; authentication, crypto and persisted-data migrations get an opus reviewer block): `<e.g. DB migrations, authentication, payments>`
- Extra checks when touching X: `<e.g. dependencies → license audit>`
- Never do: `<e.g. read .env, touch models/>`

## Devices and manual checks
- `<e.g. phone via adb: read-only>` · for each, say whether it is **test** (the breaker may do anything, including multi-device runs with the other test devices) or holds the user's real data (never in multi-device runs)
- PIN: only in `~/.config/pilot/pin/<serial>` (via `device.sh`); never in the profile, prompts, commands, goal files or messages.

## Measured estimates
<!-- add each measured time here: command · estimate · measured (date) -->
