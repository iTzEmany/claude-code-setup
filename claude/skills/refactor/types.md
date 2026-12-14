# Refactor types

One section per type. Each section adds to the generic rounds of `SKILL.md`: **Map** (round 0, extra items for the Explore map), **Scan** (round 1), **Direction** (round 3), **Net** (round 4). A part missing from a section means the generic round is enough. Every scan reports findings in the format of `SKILL.md` round 1. Scans are general-purpose subagents on sonnet unless the section names another model.

Plan order when several types are chosen (round 5): features → data → deps → structure → platform → build → flows → ui → copy → docs. Removing and merging features first spares work on code about to disappear; docs last, so they describe the final state.

## ui
- **Map**: list of screens and components, style system (tokens, theme, libraries), how to run locally.
- **Scan**: all UI code in the scope, screen by screen.
  - *Design* with `design-taste-frontend`: signs of AI slop (purple gradients, identical cards, emoji as icons, random shadows and radii, flat hierarchy), consistency of spacing, type, color and components; missing or duplicated tokens.
  - *Accessibility* with `accessibility`: contrast, visible focus and order, keyboard-only, labels and accessible names, ARIA roles, targets ≥ 24 px (48 dp on Android), reduced motion, 200% zoom, screen reader.
  - *Performance* with `web-perf`: **baseline measures** on the app running locally (Lighthouse, Core Web Vitals, bundle size, images, fonts, render-blocking, useless rerenders); Android cold start and jank, desktop startup and memory, CLI startup time. Use tools already present or `npx` without installing in the project; a new MCP only with a yes.
- **Direction**:
  1. **Aesthetic direction**: with `design-taste-frontend` propose 3 different directions justified by the product and its users (not fashion); ask which, or which mix.
  2. **Tokens**: colors (contrast verified), type scale, spacing, radii, shadows, motion, dark theme if needed.
  3. **Mockups** (2–3 variants, per rule 4 of `SKILL.md`): for the 2–3 key screens chosen with the user, one `.html` per screen (before/after side by side, or `<screen>-before.html` / `-after.html`), with realistic product content, at 360 px and desktop width. For Android, desktop and CLI the mockup approximates in HTML (device size, imitated native components; for CLI a terminal with real output). They already respect accessibility and performance (no heavy images, system fonts or one font). If the subject exists (site, repo, model, user document), find it in `~/Documents` or the web first and cite the path.
  4. Show the sheets, give the absolute paths and `xdg-open <file>`; ask what to change until the user approves each mockup. Record the choice in the decisions file. Approved mockups are `/pilot`'s visual spec.
- **Net**: visual snapshots of the screens if the project supports them; metrics: Lighthouse scores, LCP/INP/CLS, bundle size, zero axe violations at level A/AA.

## structure
- **Scan**: `ponytail:ponytail-audit` on the scope; `refactoring-patterns` for the smell catalog (long methods, god classes, duplication, feature envy, nested conditionals, data clumps, primitive obsession); dead code (exports never imported, unreachable files, always-true flags: codegraph or grep on symbols, plus the language's tool if already there: knip, vulture, `cargo udeps`, ts-prune); inconsistencies (two ways of doing the same thing, names that lie, bypassed layers, circular dependencies, drift from the architecture document); `silent-failure-hunter` and `type-design-analyzer` on the logic-heavy parts; the test suite: obsolete tests (behavior no longer in the code), duplicates, mock-only or empty tests, tests skipped or failing for a long time (`docs/flaky.md`, git log), slowest tests.
- **Direction**: target architecture (components, boundaries, allowed dependencies, where things go) in prose and a before → after table; for each big change the small-step path that leaves the code working after each (strangler, extract and move, double-write then clean up). Ask for confirmation. If the documented architecture changes: Edit the architecture document or an ADR. In a large scope the target is drafted by a general-purpose subagent on opus.
- **Net**: metrics: lines removed, dead files and exports removed, maximum complexity or size of files and functions, dependency cycles at zero.

## features
The product as the user sees it, not the code.
- **Map**: where routes or screens, settings keys, background jobs and notifications are declared; analytics present or not.
- **Scan**:
  1. *Inventory* lives in `docs/features.md` and outlives the refactor: its header holds the commit it was taken at. If it exists, one subagent updates it from the diff since that commit (rows added, changed, gone; FE-NN never reused) instead of starting over; otherwise one subagent per area of the app writes it: every user-facing feature (screen, action, setting, automatic behavior, notification, background job) as `FE-NN · name · entry point (screen or file:line) · what it does in one line · origin (D-NN, phase or first commit) · settings that change it`. Done when every screen, settings key and automatic job in the scope maps to an FE row.
  2. *Verdicts* (one subagent on opus over the whole inventory, the decisions file and the action plan), looking for:
     - *overlap*: two features reaching the same result by different paths; settings with near-identical effect;
     - *conflict*: settings or automations that undo each other or a manual choice; a later decision contradicting an earlier one; one concept named or behaving differently on two screens;
     - *dead weight*: the reason behind the feature (its D-NN) no longer holds; superseded by a newer feature; unreachable from the UI; behind a flag that is always off;
     - *fragmentation*: one user goal scattered over several places.
     Each finding's proposal is a verdict: keep | merge into FE-NN | remove | rethink. Without analytics, usage is unknown: a verdict resting on "probably unused" is marked `ask` and goes to the user as a question, never as a conclusion. `analysis.md` cites FE-NN ids; the rows stay in `docs/features.md`.
- **Goals** (round 2, asked before every other type): the verdict of each feature finding (`ask` ones first, at most 4 per question, the proposed verdict recommended); for each merge, which feature survives and under which name. Findings of other types inside features chosen for removal are dropped.
- **Direction**: the product map before → after (a table of FE rows with their verdict); for each merge or removal: what happens to its saved data and settings (migrated, kept readable, dropped with an explicit yes), where the user now finds the replacement, and whether the change needs a note to users (changelog, first-run message). If a merge changes a screen, its mockup follows the ui Direction.
- **Net**: characterization tests of each surviving feature in a merge; tests that the saved data of merged or removed features migrates as decided.
- **Closing**: `docs/features.md` rows get the chosen verdicts, header at the current commit, and go in the commit.

## data
Saved data: the user's loss is the harm that weighs most. The scan runs on opus.
- **Map**: storage used (database, files, preferences, cache, cloud sync), schema and migration files, current schema version, backup or export features.
- **Scan**:
  - *Schema*: tables or keys no code reads or writes; duplicated data that can drift apart; missing constraints and indexes on hot queries; types that lose information (dates as text, money as float).
  - *Migrations*: every version reachable from every older one (gaps, destructive fallback such as `fallbackToDestructiveMigration`), migrations without a test, data rewritten without a copy.
  - *Loss paths*: what a crash, kill or power loss during a write leaves (transactions, atomic file writes); what an app update, reinstall, device change or OS backup restores; caches mixed with user data.
  - *Growth*: data that grows without bound (history, logs, cache, orphan rows after a delete), with the size measured on a realistic dataset if one exists.
  - *Exit*: whether the user can back up, export and restore their data, and whether the export round-trips.
- **Direction**: for each change to the schema or stored format, the migration path (version N → N+1, data kept, rollback if the update is abandoned) and what happens on an older install that skips versions.
- **Net**: a migration test from each released schema version to the target, with realistic data; a round-trip test of export and import. In the plan, every phase touching persisted data carries the note: reviewer on opus.

## deps
- **Map**: package manager and lock files, dependency-update tooling already configured (Renovate, Dependabot, Gradle versions plugin).
- **Scan**: with the tools already present or the ecosystem's own commands (`npm outdated`, `npm audit`, `./gradlew dependencyUpdates` if the plugin is there, `pip list --outdated`, `cargo outdated`; `osv-scanner` if installed; installing anything needs a yes):
  - known vulnerabilities, with whether the vulnerable code path is reachable;
  - outdated by a major version, deprecated, or abandoned (no release in 2 years, archived repo);
  - two libraries doing the same job; a heavy library used for one function the standard library or the platform already offers;
  - declared and unused, used and undeclared (transitive only);
  - licenses incompatible with how the product is distributed.
- **Direction**: for each upgrade across a major version, the breaking changes that touch this code (read from the changelog, cited) and the order of upgrades when they depend on each other.
- **Net**: build, full test suite and a smoke run of the app on the upgraded set; metrics: known vulnerabilities at zero, dependency count, build artifact size.

## docs
The documents agents and people trust: decisions file, architecture, ADRs, `CLAUDE.md`, `AGENTS.md`, README, action plan, profile.
- **Scan**: every concrete claim (a file, a module, a command, a rule, a flow) checked against the code with codegraph or grep:
  - claims no longer true (paths, commands, names, behaviors);
  - decisions superseded by a later one or by the code, not marked as such;
  - plan phases marked done whose code is absent, or open whose work is already in the code;
  - rules for agents that contradict each other or the code's conventions;
  - sediment: long documents whose live part is small; the same fact in several documents.
  Proof is the claim (document:line) next to the code that contradicts it (file:line).
- **Direction**: for each document, edit, mark superseded, merge into another, or delete; `CLAUDE.md` and `AGENTS.md` edits follow `writing-for-agents`.
- **Net**: none beyond the review of the doc diff.

## flows
The paths between screens for the tasks users do most.
- **Map**: navigation graph (routes, nav graphs, activities, deep links), the 5–10 most frequent tasks (from the product docs or `docs/features.md`; confirmed with the user in the round 1 question).
- **Scan**: for each task, the path from app start, from the code's navigation (the running app via the `run` skill only if the run command is known, at most 10 screenshots, each deleted once read):
  - steps and taps to finish; dead ends; back behavior that loses work;
  - missing states: empty, loading, error, offline, no permission, first run;
  - confirmations missing before destructive actions, or present on harmless ones;
  - the same task done differently in two places (cross-reference with `features`).
- **Direction**: the task flows before → after (steps per task); screen changes get mockups per the ui Direction.
- **Net**: one end-to-end or UI test per kept task flow if the project has a UI test setup; metric: steps per task.

## platform
Behavior the operating system imposes: lifecycle, background, power, permissions.
- **Map**: platforms targeted and minimum versions; background work (services, workers, alarms, service workers); permissions declared.
- **Scan** (per platform present):
  - *Android*: foreground service type and notification; media session and audio focus for playback; work surviving Doze, app standby and process death (state restored); wakelocks held too long; exact alarms; permissions declared but unused or requested without a reason shown; Android lint warnings in these areas; battery and memory measured on a device only through `~/.claude/scripts/device.sh`.
  - *Desktop*: tray and startup behavior, sleep and resume, multiple instances, file associations.
  - *Web*: service worker updates and offline behavior, storage eviction, tab suspension.
  - *CLI and servers*: signals and graceful shutdown, exit codes, long-running memory.
- **Net**: tests for state restore after process death or restart where the platform tooling allows; metrics: lint warnings in these areas at zero, permissions count.

## build
- **Map**: build system, CI workflows, release process (signing, store upload, versioning), artifact outputs.
- **Scan**:
  - clean and incremental build time, measured once with `~/.claude/scripts/watch.sh --heavy`;
  - CI duration and failure rate over the last 30 runs (`gh run list`), the slowest jobs, caching missing;
  - flaky tests (`docs/flaky.md`, reruns in CI history);
  - artifact size (APK/AAB, bundle, binary) and what makes it up;
  - manual release steps, versioning done by hand, secrets or signing config in the repo.
- **Net**: metrics: build time, CI duration, artifact size, flaky tests at zero.

## copy
User-facing text.
- **Map**: where strings live (resource files, i18n catalogs, hardcoded), languages shipped.
- **Scan**: hardcoded strings outside the catalogs; keys missing in some languages, unused keys; the same thing named two ways (glossary of product terms built from the strings); error messages that do not say what to do; tone and person inconsistent across screens.
- **Direction**: the glossary of product terms, one name per concept, confirmed with the user.
- **Net**: a check that every key exists in every shipped language, if the tooling allows; metric: hardcoded strings at zero.
