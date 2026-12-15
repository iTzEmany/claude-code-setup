#!/usr/bin/env python3
"""Rule measures (R-58), counts only, never message text. Each subcommand prints a human line and `value=<number>`.
  bare          D-79: % of first-mention record IDs that are bare (bin/bare-ids.py scan)
  main-share    D-14: main-chat share of API-priced spend, parsed from claude/scripts/usage.sh
  report-length D-17: % of Agent tool_result reports longer than 40 lines
  flaky         D-20: rows in docs/flaky.md (Reds total in the human line)
Common: --days N (30; main-share 14), --since YYYY-MM-DD, --now YYYY-MM-DD (window end, report-length), --root, --self-check."""
import argparse, glob, importlib.util, json, os, re, subprocess, sys, tempfile
from datetime import datetime, timedelta, timezone

HERE = os.path.dirname(os.path.realpath(__file__))
LIMIT = 40

def ts(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00"))

def bare(root, days, since, now):
    spec = importlib.util.spec_from_file_location("bare_ids", os.path.join(HERE, "bare-ids.py"))
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
    _, tot, b = m.scan(root, days, since)  # shortcut: bare-ids windows on the real clock, --now is ignored
    return f"D-79 record IDs bare: {b[0]}/{tot[0]}", round(100 * b[0] / tot[0], 1) if tot[0] else None

def main_share(root, days, since, now):
    env = dict(os.environ, USAGE_PROJECTS=root)  # shortcut: usage.sh windows by file mtime, --since/--now are ignored
    out = subprocess.run(["bash", os.path.join(HERE, "..", "claude", "scripts", "usage.sh"), "--days", str(days), "--top", "0"],
                         capture_output=True, text=True, env=env, timeout=300).stdout
    m = re.search(r"^main chats ([\d.]+)%", out, re.M)
    return f"D-14 main chats share of spend over {days} days", float(m.group(1)) if m else None

def report_length(root, days, since, now):
    start = now - timedelta(days=days)
    if since:
        start = max(start, since)
    sync = hand = over = 0
    for path in glob.glob(os.path.join(root, "*", "*.jsonl")):
        agent_ids = set()
        try:
            f = open(path, encoding="utf-8", errors="replace")
        except OSError:
            continue
        with f:
            for ln in f:
                try:
                    r = json.loads(ln)
                    content = r["message"]["content"]
                    items = [{"type": "text", "text": content}] if isinstance(content, str) else content
                    for c in items:
                        if r["type"] == "assistant" and c.get("type") == "tool_use" and c.get("name") in ("Agent", "Task"):
                            agent_ids.add(c["id"])
                        elif r["type"] != "user" or not start <= ts(r["timestamp"]) <= now:
                            continue
                        elif c.get("type") == "tool_result" and c.get("tool_use_id") in agent_ids:
                            t = c.get("content")
                            if isinstance(t, list):
                                t = "\n".join(x.get("text", "") for x in t if isinstance(x, dict))
                            t = str(t)
                            if t.startswith("Async agent launched"):
                                continue
                            sync += 1
                            over += len(t.splitlines()) > LIMIT
                        elif c.get("type") == "text" and "[Subagent hand-back]" in c.get("text", "") and "The report follows:" in c["text"]:
                            for part in c["text"].split("</agent-message>"):
                                if "[Subagent hand-back]" in part and "The report follows:" in part:
                                    hand += 1
                                    over += len(part.split("The report follows:", 1)[1].splitlines()[1:]) > LIMIT
                except (ValueError, KeyError, TypeError, AttributeError):
                    continue
    n = sync + hand
    return f"D-17 agent reports over {LIMIT} lines: {over}/{n} (sync {sync}, hand-back {hand})", round(100 * over / n, 1) if n else None

def flaky(path):
    rows = reds = 0
    for ln in open(path, encoding="utf-8"):
        c = [x.strip() for x in ln.strip().strip("|").split("|")]
        if ln.startswith("|") and len(c) >= 5 and c[0] != "Name" and not set(c[0]) <= set("-: "):
            rows += 1
            reds += int(c[3]) if c[3].isdigit() else 0
    return f"D-20 flaky rows: {rows}, Reds total {reds}", rows

def self_check():
    now = datetime.now(timezone.utc)
    def rec(typ, content, age=0):
        return json.dumps({"type": typ, "timestamp": (now - timedelta(days=age)).isoformat(), "message": {"content": content}})
    def call(i): return rec("assistant", [{"type": "tool_use", "name": "Agent", "id": i}])
    def res(i, n, age=0): return rec("user", [{"type": "tool_result", "tool_use_id": i, "content": "\n".join(["x"] * n)}], age)
    def asst(model, out, mid):
        return json.dumps({"type": "assistant", "message": {"id": mid, "model": model, "usage": {"output_tokens": out}}})
    ok = True
    def check(name, got, want):
        nonlocal ok
        if got != want:
            print(f"FAIL {name}: got {got}, want {want}"); ok = False
    with tempfile.TemporaryDirectory() as d:
        os.makedirs(os.path.join(d, "p", "s1", "subagents"))
        with open(os.path.join(d, "p", "s1.jsonl"), "w") as f:
            f.write("\n".join([call("a"), res("a", 41), call("b"), res("b", 40), call("c"), res("c", 99, age=40),
                               rec("user", [{"type": "tool_result", "tool_use_id": "zz", "content": "\n" * 90}]),
                               asst("claude-opus-4", 1000000, "m1"), "not json"]))  # opus 1M out = $20
        with open(os.path.join(d, "p", "s1", "subagents", "agent-1.jsonl"), "w") as f:
            f.write(asst("claude-sonnet-4", 1000000, "m2"))  # $10
        check("report-length", report_length(d, 30, None, now)[1], 50.0)
        hb = lambda n, **k: "Another Claude session sent a message:\n<agent-message from=\"x\">\n[Subagent hand-back] intro\nThe report follows:\n" + "\n".join(["  y"] * n) + "\n</agent-message>"
        os.makedirs(os.path.join(d, "h", "p"))
        with open(os.path.join(d, "h", "p", "s.jsonl"), "w") as f:
            f.write("\n".join([call("a"), rec("user", [{"type": "tool_result", "tool_use_id": "a", "content": "Async agent launched, id 1"}]),
                               rec("user", hb(45)), rec("user", [{"type": "text", "text": hb(10)}]),
                               json.dumps({"type": "user", "isMeta": True, "timestamp": now.isoformat(), "message": {"content": [{"type": "text", "text": hb(45)}]}})]))
        check("hand-back", report_length(os.path.join(d, "h"), 30, None, now), ("D-17 agent reports over 40 lines: 2/3 (sync 0, hand-back 3)", 66.7))
        os.makedirs(os.path.join(d, "h2", "p"))
        with open(os.path.join(d, "h2", "p", "s.jsonl"), "w") as f:  # two hand-backs in one text count twice; a marker without "The report follows:" none
            f.write("\n".join([rec("user", hb(45) + "\n" + hb(5)), rec("user", "[Subagent hand-back] no report line")]))
        check("hand-back multi", report_length(os.path.join(d, "h2"), 30, None, now)[0], "D-17 agent reports over 40 lines: 1/2 (sync 0, hand-back 2)")
        check("main-share", main_share(d, 14, None, now)[1], 66.7)
        os.makedirs(os.path.join(d, "empty"))
        check("main-share no data", main_share(os.path.join(d, "empty"), 14, None, now)[1], None)
        check("report-length no data", report_length(os.path.join(d, "empty"), 30, None, now)[1], None)
        check("bare no data", bare(os.path.join(d, "empty"), 30, None, now)[1], None)
        fl = os.path.join(d, "flaky.md")
        with open(fl, "w") as f:
            f.write("# F\n\n| Name | Symptom | Since | Reds | Last |\n|---|---|---|---|---|\n| t1 | x | d | 2 | d |\n| t2 | y | d | 1 | d |\n")
        check("flaky", flaky(fl), ("D-20 flaky rows: 2, Reds total 3", 2))
    if ok:
        print("measures self-check: OK")
    return 0 if ok else 1

if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd", nargs="?", choices=["bare", "main-share", "report-length", "flaky"])
    ap.add_argument("--days", type=int)
    ap.add_argument("--since", help="YYYY-MM-DD (UTC, inclusive)")
    ap.add_argument("--now", help="YYYY-MM-DD window end (UTC, end of day)")
    ap.add_argument("--root", default=os.path.expanduser("~/.claude/projects"))
    ap.add_argument("--file", default=os.path.join(HERE, "..", "docs", "flaky.md"))
    ap.add_argument("--self-check", action="store_true")
    a = ap.parse_args()
    if a.self_check:
        sys.exit(self_check())
    if not a.cmd:
        ap.error("subcommand required")
    try:
        day = lambda s: datetime.strptime(s, "%Y-%m-%d").replace(tzinfo=timezone.utc) if s else None
        since, now = day(a.since), day(a.now)
    except ValueError:
        ap.error("dates must be YYYY-MM-DD")
    now = now + timedelta(days=1, seconds=-1) if now else datetime.now(timezone.utc)
    days = a.days or (14 if a.cmd == "main-share" else 30)
    human, val = flaky(a.file) if a.cmd == "flaky" else {"bare": bare, "main-share": main_share, "report-length": report_length}[a.cmd](a.root, days, since, now)
    print(human)
    if val is None:  # no denominator: never report a number (remeasure would store 0 and reset the due date)
        print("no data"); sys.exit(3)
    print(f"value={val}")
