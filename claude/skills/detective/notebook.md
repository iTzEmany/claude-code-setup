# Case notebook template

Copy to `~/.claude/detective/<YYYY-MM-DD>-<slug>.md` with the Write tool. English. Redact secrets as `<REDACTED>`. Update `updated` and `status` on every change of state.

```markdown
---
status: open            # open | solved | abandoned
case: <one-line title>
types: <pc|program|repo|service, several allowed>
opened: <YYYY-MM-DD>
updated: <YYYY-MM-DD>
---

## Intake
Symptom: · Since when: · Last time it worked: · What changed (user's words):

## IS / IS NOT
| | IS | IS NOT |
|---|---|---|
| What | | |
| Where | | |
| When | | |
| Extent | | |

## Timeline
| Date | Change | Source |
|---|---|---|

## Symptom command
Command: `...`
Output (trimmed, date):
Or: "cannot reproduce read-only" + what was tried.

## Sweep summary
(≤ 15 lines: facts and versions, no hypotheses)

## Known bugs
| Source | Date | Versions | Matches? |
|---|---|---|---|

## Hypotheses — round 1
| id | hypothesis | prediction (if X, then...) | test (read-only) | expected if true | observed | verdict |
|---|---|---|---|---|---|---|
(fill every column but observed and verdict BEFORE running the test; verdict = confirmed | refuted | inconclusive)

## Hypotheses — round 2
(only if every round-1 hypothesis was refuted; new evidence first)

## Counterevidence
What was tried to refute the winner, and the result.

## Verdict
Cause:
Confidence: high | medium | low — reason (tests that confirmed it, what is still not excluded)

## Fix
Proposed: · Applied (by whom, when): · Verified (symptom command rerun, confirming test):
```
