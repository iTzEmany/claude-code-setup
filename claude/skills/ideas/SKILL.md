---
name: ideas
description: "When the user is out of ideas for a project: analyzes vision, requirements, decisions and the real code, then proposes missing baseline features for the app's genre, gaps in existing features, and new ideas; writes docs/ideas.md; chosen ideas go on with /kickoff feature I-xx. Typed by the user as /ideas [focus]."
argument-hint: "[focus: area, screen or theme]"
disable-model-invocation: true
---

# Ideas

Focus: `$ARGUMENTS` (empty = whole app; otherwise it narrows every step below).
Talk to the user in Italian; everything you write for agents and files is English (user-facing text of the product excepted). Subagents return compact tables, never whole pages or files into the main chat. Pass `model` to every `Explore` and general-purpose agent (as written in each step).
Document names: use whichever the project already has (`00-vision.md` / `00-visione.md`, `decisions.md` / `decisioni.md`); template for `docs/ideas.md`: `~/.claude/skills/kickoff/templates.md`, section "docs/ideas.md".

## 1. Understand the project
Read the vision (including "What it is not" / "Cosa non è"), the requirements (including out of scope), the decisions, the action plan, the handoff and any existing `docs/ideas.md`. Discarded ideas are never proposed again; in-progress ones are mentioned. No vision document: derive a 5-line summary from the README and the code and say it is inferred. Done when you hold: summary, "What it is not", out-of-scope list, decision ids, existing idea ids.

## 2. Feature map of the real code
`Explore` (haiku; codegraph when `.codegraph/` exists), ≤ 60 lines: every user-facing feature with its entry points (screens, menus, commands, context menus, shortcuts) and the actions each supports. The code is the truth, the docs are not.

## 3. Three analyses
Launch up to 3 general-purpose subagents in one message: a. on haiku (research), b. and c. on sonnet (judgment). Each gets the summary, "What it is not", the decisions list and the feature map; each returns a table of ≤ 12 rows.
- **a. Missing baseline.** Classify the app's genre; web research on 3–5 comparable apps (name them, cite sources and dates); features users of that genre expect and the project lacks.
- **b. Incomplete features.** Every existing feature goes through this use-case checklist; each concrete gap is one row: feature · missing case · where (file or screen) · user impact.
  1. Single vs bulk: one item vs several selected (e.g. add one song to several playlists at once, or several songs at once).
  2. Reach: available from every entry point and for every item kind where it makes sense (local vs online items, every list, screen and context menu).
  3. Lifecycle: create, view, edit, rename, reorder, remove, move.
  4. Destructive actions: undo or confirmation.
  5. States: empty, loading, error, offline.
  6. Lists that grow: search, sort, filter.
  7. Consistency: the same action behaves the same on every screen.
  8. Feedback on success.
  9. Accessibility (keyboard, screen reader, target size) and platform conventions.
  10. Limits and large data.
- **c. New ideas.** Features that extend the vision (not generic trends), each tied to a vision line or a user need; they respect "What it is not" and the decisions.

## 4. Rank and ask
Merge the tables; drop duplicates and anything already in the plan, requirements or discarded. Show the user, in Italian, three numbered lists with ids **B1…** (Manca di base), **G1…** (Feature incomplete), **N1…** (Idee nuove): max 8 items each, best first, each one line: `B2 · title — why` · value (alto/medio/basso) · effort (S/M/L) · conflict with a decision or out-of-scope (cite D-xx / R-xx). Say what was cut.
Put the legend in the first line of the question (B = Manca di base, G = Feature incomplete, N = Idee nuove). Then ask, as text (numbered, «Altro: scrivi tu», replies like «B2 N1»): which to keep and which to discard. AskUserQuestion only when Telegram is not active. Close the turn and wait.

## 5. Write `docs/ideas.md`
Create it from the template, or Edit it when it exists (ids I-01… never reused). Chosen → status `chosen` plus a card, and print `B2 → I-03 (title)` for each; discarded → `discarded` with the reason in a few words; the rest → `proposed`. Commit only if the user asks, via `~/.claude/scripts/commit-task.sh -m "<msg>" -- docs/ideas.md`, in the project's commit language.

## 6. Close
Message in Italian: the chosen ideas with their ids and the commands to paste, one per idea or grouped:
`/kickoff feature I-03` + its title (`# <title>`). A gap that is tiny (one place, no new screen or decision) goes straight to `/pilot "<one line>"`: say which.
