#!/usr/bin/env python3
"""Share of bare IDs (no title/gloss within 40 chars) in assistant text of recent transcripts. Prints counts only."""
import argparse, glob, json, os, re, sys, tempfile
from datetime import datetime, timedelta, timezone

CLASSES = [
    ("record IDs", re.compile(r"\b(?:D|R|K|I|F|FE)-\d+\b|\b[BGN]\d+\b")),
    ("step/phase", re.compile(r"\b(?:fase|step|phase)\s+\d+[a-z]?(?:\.\d+)*\b", re.I)),
    ("PR", re.compile(r"PR\s*#\d+")),
]
GLOSS = ("(", ":", "—", "=", " è ", " sono ")

def scan(root, days, since_date=None):
    since = datetime.now(timezone.utc) - timedelta(days=days)
    if since_date:
        since = max(since, since_date)
    blocks, tot, bare = 0, [0] * 3, [0] * 3
    for path in glob.glob(os.path.join(root, "*", "*.jsonl")):
        try:
            with open(path, encoding="utf-8", errors="replace") as f:
                lines = f.read().splitlines()
        except OSError:
            continue
        for ln in lines:
            try:
                r = json.loads(ln)
                if r.get("type") != "assistant":
                    continue
                if datetime.fromisoformat(r["timestamp"].replace("Z", "+00:00")) < since:
                    continue
                texts = [c["text"] for c in r["message"]["content"] if c.get("type") == "text"]
            except (ValueError, KeyError, TypeError, AttributeError):
                continue
            for t in texts:
                blocks += 1
                for i, (_, rx) in enumerate(CLASSES):
                    seen = set()
                    for m in rx.finditer(t):
                        key = re.sub(r"\s+", "", m.group()).lower()  # the rule wants a title at the first mention only
                        if key in seen:
                            continue
                        seen.add(key)
                        tot[i] += 1
                        bare[i] += not any(g in t[m.end():m.end() + 40] for g in GLOSS)
    return blocks, tot, bare

def report(res):
    blocks, tot, bare = res
    return [f"blocks: {blocks}"] + [
        f"{n}: {bare[i]}/{tot[i]} bare ({round(100 * bare[i] / tot[i]) if tot[i] else 0}%)"
        for i, (n, _) in enumerate(CLASSES)]

def self_check():
    now = datetime.now(timezone.utc)
    def rec(text, age=0, typ="assistant"):
        return json.dumps({"type": typ, "timestamp": (now - timedelta(days=age)).isoformat(),
                           "message": {"content": [{"type": "text", "text": text}, {"type": "tool_use", "text": "D-99"}]}})
    pad = " " + "." * 45 + " "
    with tempfile.TemporaryDirectory() as d:
        os.mkdir(os.path.join(d, "p"))
        with open(os.path.join(d, "p", "s.jsonl"), "w") as f:
            f.write("\n".join([
                rec(pad.join(["D-1 (Setup)", "D-2", "G3 =x", "fase 2 è", "step 3b", "PR #5 — t", "PR #6", "D-1", "PR #6", "PR#6", "Step 3B"])),
                rec("D-66", age=25),
                rec("D-77 and PR #9 and step 1", age=40),
                rec("D-88 PR #8", typ="user"),
                "not json", '{"type":"assistant"}']))
        got = report(scan(d, 30))
        got2 = report(scan(d, 30, now - timedelta(days=10)))  # --since excludes the age-25 record
    want = ["blocks: 2", "record IDs: 2/4 bare (50%)", "step/phase: 1/2 bare (50%)", "PR: 1/2 bare (50%)"]
    want2 = ["blocks: 1", "record IDs: 1/3 bare (33%)", "step/phase: 1/2 bare (50%)", "PR: 1/2 bare (50%)"]
    if got != want or got2 != want2:
        print("FAIL\n" + "\n".join(got + got2)); return 1
    print("bare-ids self-check: OK"); return 0

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--days", type=int, default=30)
    ap.add_argument("--since", help="YYYY-MM-DD (UTC, inclusive); the later of --days and --since wins")
    ap.add_argument("--root", default=os.path.expanduser("~/.claude/projects"))
    ap.add_argument("--self-check", action="store_true")
    a = ap.parse_args()
    if a.self_check:
        sys.exit(self_check())
    sd = None
    if a.since:
        try:
            sd = datetime.strptime(a.since, "%Y-%m-%d").replace(tzinfo=timezone.utc)
        except ValueError:
            ap.error("--since must be YYYY-MM-DD")
    print("\n".join(report(scan(a.root, a.days, sd))))
