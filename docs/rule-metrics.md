# Rule metrics
Ledger of measured rules (R-56, D-91). `python3 -I bin/remeasure.py` runs the rows that are due and records Last run / Last value in `~/.claude/state/rule-metrics.json` (never in this file); the new decisions row is proposed, never written. Lower is better for every value; a target that is not a number is shown as `n/a`.

| Rule | Metric | Command | Baseline | Target | Interval days |
|---|---|---|---|---|---|
| D-79 | bare record IDs, % of first mentions (30 days) | `python3 -I bin/measures.py bare` | 56 | ≤ 13 | 14 |
| D-14 | main-chat share of spend, % (14 days) | `python3 -I bin/measures.py main-share` | 43.5 | ≤ 43.5 | 14 |
| D-17 | agent reports over 40 lines, % (30 days) | `python3 -I bin/measures.py report-length` | 13.0 (2026-12-15) | ≤ 13.0 | 14 |
| D-20 | rows in docs/flaky.md | `python3 -I bin/measures.py flaky` | 0 (2026-12-15) | 0 | 14 |
