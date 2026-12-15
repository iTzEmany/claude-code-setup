#!/usr/bin/env python3
"""Re-measure the due rows of docs/rule-metrics.md (R-57). Runs each due Command (cwd = repo root, 120 s timeout), parses
`value=<number>`, prints it against baseline and target plus a proposed decisions row. Last run / Last value live in runtime
state (${CLAUDE_DIR:-~/.claude}/state/rule-metrics.json, rule id -> {last_run, last_value}); the repo is never written.
Usage: remeasure.py [--now YYYY-MM-DD] [--all] [--ledger PATH] [--state PATH] [--due-count]   (--due-count: print the number of due rows)"""
import argparse, json, os, re, subprocess, sys
from datetime import date, datetime

HERE = os.path.dirname(os.path.realpath(__file__))

bad = []

def rows(lines):
    for i, ln in enumerate(lines):
        c = [x.strip() for x in ln.strip().strip("|").split("|")]
        if ln.startswith("| D-"):
            if len(c) == 6:
                yield i, c
            else:
                bad.append(c[0]); print(f"warning: {c[0]}: {len(c)} cells, want 6 (a pipe in a Command?), row skipped", file=sys.stderr)

def due(c, now, st):
    try:
        return (now - date.fromisoformat(st[c[0]]["last_run"])).days >= int(c[5])
    except (KeyError, TypeError, ValueError):
        return True  # never run

def num(s):
    m = re.search(r"-?\d+(?:\.\d+)?", s)
    return float(m.group()) if m else None

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--now", help="YYYY-MM-DD (default today)")
    ap.add_argument("--all", action="store_true", help="run every row, due or not")
    ap.add_argument("--ledger", default=os.path.join(HERE, "..", "docs", "rule-metrics.md"))
    ap.add_argument("--state", default=os.path.join(os.environ.get("CLAUDE_DIR") or os.path.expanduser("~/.claude"), "state", "rule-metrics.json"))
    ap.add_argument("--due-count", action="store_true")
    a = ap.parse_args()
    now = date.fromisoformat(a.now) if a.now else datetime.now().date()
    with open(a.ledger, encoding="utf-8") as f:
        lines = f.read().split("\n")
    try:
        with open(a.state, encoding="utf-8") as f:
            st = json.load(f)
        if not isinstance(st, dict):
            st = {}
    except (OSError, ValueError):
        st = {}  # no state yet: every row is due
    todo = [(i, c) for i, c in rows(lines) if a.all or due(c, now, st)]
    if a.due_count:
        print(len(todo)); return 2 if bad else 0
    root = os.path.dirname(os.path.dirname(os.path.realpath(a.ledger)))
    done = []
    for i, c in todo:
        try:
            p = subprocess.run(c[2].strip("`"), shell=True, cwd=root, capture_output=True, text=True, timeout=120)
            m = re.findall(r"^value=(-?\d+(?:\.\d+)?)\s*$", p.stdout, re.M)
        except subprocess.TimeoutExpired as e:
            m, p = [], e
        if not m and not isinstance(p, subprocess.TimeoutExpired) and p.returncode == 3:
            print(f"{c[0]}: no data (row stays due)"); continue
        if not m:
            print(f"{c[0]}: measure failed (no value=), state unchanged"); continue
        v = float(m[-1]); b, t = num(c[3]), num(c[4])
        verdict = "n/a" if t is None else "met" if v <= t else "missed"
        print(f"{c[0]}: {m[-1]} (baseline {c[3]}, target {c[4]}) {verdict}")
        done.append(f"{c[0]} {m[-1]} (baseline {c[3]}, target {c[4]}, {verdict})")
        st[c[0]] = {"last_run": str(now), "last_value": m[-1]}
    if done:
        print(f"| D-? | {now} | Rules: re-measure {', '.join(x.split()[0] for x in done)} | " + "; ".join(done) + " | - | - | agent |")
        sp = os.path.abspath(a.state)
        os.makedirs(os.path.dirname(sp), exist_ok=True)
        with open(sp + ".tmp", "w", encoding="utf-8") as f:
            json.dump(st, f, indent=1)
        os.replace(sp + ".tmp", sp)
    return 2 if bad else 0

if __name__ == "__main__":
    sys.exit(main())
