#!/usr/bin/env python3
"""Behaviour evals (R-41..R-43): run each case of claude/evals/*.json through `claude -p` and judge which Skill/Agent it called.
Run: python3 -I evals.py [--case NAME] [--runs 3] [--min-pass 2] [--budget 2.0] [--run-cap 0.30] [--timeout 180]
                          [--claude PATH] [--out FILE] [--self-check]
Exit: 0 all cases pass, 1 a case failed, 2 usage/config error. Real runs cost money: see docs/handoff.md."""
import argparse, datetime, json, math, os, re, shutil, signal, subprocess, sys, tempfile, threading

HERE = os.path.dirname(os.path.realpath(__file__))
CASES = os.path.join(HERE, "..", "evals")


def parse_line(rec, line):
    """Fold one stream-json line into rec (True on a top-level Skill/Agent call, unused by the runner)."""
    try:
        o = json.loads(line)
    except ValueError:
        return False
    if not isinstance(o, dict):
        return False
    t = o.get("type")
    if t == "result":
        rec["result"] = o
    elif t == "assistant" and o.get("parent_tool_use_id") is None:
        msg = o.get("message")
        content = msg.get("content") if isinstance(msg, dict) else None
        for c in content if isinstance(content, list) else []:
            if not isinstance(c, dict):
                continue
            if c.get("type") == "text" and isinstance(c.get("text"), str):
                rec["text"] += c["text"]
            elif c.get("type") == "tool_use":
                inp = c.get("input") if isinstance(c.get("input"), dict) else {}
                rec["calls"].append({"name": c.get("name"), "input": inp})
                if c.get("name") in ("Skill", "Agent"):
                    return True
    return False


def run_cost(rec, cap):
    """Real cost when the result line has a finite number >= 0, else the per-run cap (timeout, garbage)."""
    v = (rec["result"] or {}).get("total_cost_usd")
    if isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v) and v >= 0:
        return float(v)
    return cap


def new_rec():
    return {"calls": [], "text": "", "result": None, "timeout": False}


def skill_name(call):
    return str(call["input"].get("skill", "")).split(":")[-1]


def matches(spec, call):
    """spec: {"skill": n} or {"agent": {field: value}} against one tool call."""
    if "skill" in spec:
        return call["name"] == "Skill" and skill_name(call) == spec["skill"].split(":")[-1]
    if "agent" in spec:
        return call["name"] == "Agent" and all(call["input"].get(k) == v for k, v in spec["agent"].items())
    return False


def judge(case, rec):
    """Return (ok, reason)."""
    res = rec["result"] or {}
    if rec["timeout"]:
        return False, "timeout"
    if res.get("subtype") == "error_max_budget_usd":
        return False, "capped by budget"
    for f in case.get("forbid", []):
        if any(matches(f, c) for c in rec["calls"]):
            return False, "forbidden call " + json.dumps(f)
    first = next((c for c in rec["calls"] if c["name"] in ("Skill", "Agent")), None)
    exp = case["expect"]
    if exp.get("none"):
        if first:
            return False, "unexpected %s call" % first["name"]
        rx = exp.get("reply_regex")
        if rx and not re.search(rx, rec["text"]):
            return False, "reply lacks " + rx
        return True, "ok"
    if first is None:
        return False, "no Skill/Agent call"
    if not matches(exp, first):
        return False, "first call was %s %s" % (first["name"], json.dumps(first["input"].get("skill") or first["input"].get("subagent_type")))
    return True, "ok"


class NoClaude(Exception):
    pass


def killpg(p, sig):
    try:
        os.killpg(p.pid, sig)
    except (ProcessLookupError, PermissionError):
        pass


def run_once(case, claude, cap, timeout, grace):
    rec = new_rec()
    cmd = [claude, "-p", case["prompt"], "--output-format", "stream-json", "--verbose", "--no-session-persistence",
           "--max-budget-usd", "%.2f" % cap, "--max-turns", "1", "--permission-mode", "default"]
    if case.get("model"):
        cmd += ["--model", case["model"]]
    with tempfile.TemporaryDirectory() as cwd:
        try:  # own session: the whole process group can be killed, grandchildren holding the pipe included
            p = subprocess.Popen(cmd, cwd=cwd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                 text=True, errors="replace", start_new_session=True)
        except OSError as e:
            raise NoClaude("cannot run %s: %s" % (claude, e))
        hard = threading.Timer(0, lambda: None)

        def kill():  # timer thread: TERM now, KILL after the grace, so a blocked read loop always ends
            nonlocal hard
            rec["timeout"] = True
            killpg(p, signal.SIGTERM)
            hard = threading.Timer(grace, killpg, (p, signal.SIGKILL))
            hard.start()
        timer = threading.Timer(timeout, kill)
        timer.start()
        try:
            for line in p.stdout:
                parse_line(rec, line)  # --max-turns 1 ends the run by itself after the first tool call
        finally:
            timer.cancel()
            hard.cancel()
            killpg(p, signal.SIGKILL)  # leftovers of the group (no-op when it is gone)
            p.wait()
            p.stdout.close()
    ok, why = judge(case, rec)
    return {"ok": ok, "reason": why, "cost_usd": cap if rec["timeout"] else run_cost(rec, cap)}


def spec_error(x, what):
    if not isinstance(x, dict):
        return what + " must be an object"
    if isinstance(x.get("skill"), str) and len(x) == 1:
        return None
    if isinstance(x.get("agent"), dict) and len(x) == 1:
        return None
    return what + ' must be {"skill": name} or {"agent": {...}}'


def case_error(c):
    if not isinstance(c, dict):
        return "not an object"
    if not isinstance(c.get("prompt"), str) or not c["prompt"]:
        return "prompt must be a non-empty string"
    e = c.get("expect")
    if not isinstance(e, dict):
        return "expect must be an object"
    if e.get("none") is True:
        rx = e.get("reply_regex")
        if rx is not None:
            try:
                re.compile(rx)
            except (re.error, TypeError):
                return "reply_regex is not a valid regex"
    elif spec_error(e, "expect"):
        return spec_error(e, "expect") + ' or {"none": true}'
    if not isinstance(c.get("forbid", []), list):
        return "forbid must be a list"
    for f in c.get("forbid", []):
        if spec_error(f, "forbid item"):
            return spec_error(f, "forbid item")
    if c.get("model") is not None and not isinstance(c["model"], str):
        return "model must be a string"
    return None


def load_cases(only):
    cases = []
    try:
        for f in sorted(os.listdir(CASES)):
            if f.endswith(".json") and (only is None or f[:-5] == only):
                c = json.load(open(os.path.join(CASES, f)))
                err = case_error(c)
                if err:
                    raise ValueError("%s: %s" % (f, err))
                c["name"] = f[:-5]
                cases.append(c)
    except (OSError, ValueError) as e:
        print("evals: bad cases: %s" % e, file=sys.stderr)
        sys.exit(2)
    if not cases:
        print("evals: no case found" + (" named " + only if only else ""), file=sys.stderr)
        sys.exit(2)
    return cases


def write_report(path, report):
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(report, f, indent=1)
    os.replace(tmp, path)


def self_check():
    def ev(*lines):
        r = new_rec()
        for l in lines:
            parse_line(r, json.dumps(l))
        return r

    def tu(name, inp, parent=None):
        return {"type": "assistant", "parent_tool_use_id": parent, "message": {"content": [{"type": "tool_use", "name": name, "input": inp}]}}

    def tx(s):
        return {"type": "assistant", "parent_tool_use_id": None, "message": {"content": [{"type": "text", "text": s}]}}
    sk = {"expect": {"skill": "diagnosing-bugs-plus"}, "forbid": [{"skill": "detective"}]}
    ag = {"expect": {"agent": {"subagent_type": "Explore", "model": "haiku"}}}
    no = {"expect": {"none": True, "reply_regex": "/detective"}, "forbid": [{"skill": "detective"}]}
    tests = [
        (sk, ev(tu("Skill", {"skill": "diagnosing-bugs-plus"})), True),
        (sk, ev(tu("Skill", {"skill": "plug:diagnosing-bugs-plus"})), True),
        (sk, ev(tu("Skill", {"skill": "diagnosing-bugs"})), False),
        (sk, ev(tu("Skill", {"skill": "diagnosing-bugs-plus"}, "x")), False),  # subagent call does not count
        (sk, ev(tu("Bash", {})), False),
        (ag, ev(tu("Agent", {"subagent_type": "Explore", "model": "haiku"})), True),
        (ag, ev(tu("Agent", {"subagent_type": "Explore", "model": "opus"})), False),
        (no, ev(tx("prova /detective")), True),
        (no, ev(tx("prova")), False),
        (no, ev(tx("/detective"), tu("Skill", {"skill": "detective"})), False),
        (sk, ev(tu("Skill", {"skill": "diagnosing-bugs-plus"}), {"type": "result", "subtype": "error_max_budget_usd"}), False),
    ]
    bad = [i for i, (c, r, want) in enumerate(tests) if judge(c, r)[0] != want]
    if bad:
        print("self-check FAIL:", bad)
        return 1
    print("self-check ok (%d fixtures)" % len(tests))
    return 0


def main():
    a = argparse.ArgumentParser(prog="evals.py")
    a.add_argument("--case")
    a.add_argument("--runs", type=int, default=3)
    a.add_argument("--min-pass", type=int, default=2)
    a.add_argument("--budget", type=float, default=2.0)
    a.add_argument("--run-cap", type=float, default=0.30)
    a.add_argument("--timeout", type=float, default=180)
    a.add_argument("--grace", type=float, default=5, help="seconds between TERM and KILL on a timeout")
    a.add_argument("--claude", default="claude")
    a.add_argument("--out", default=os.path.join(os.environ.get("CLAUDE_DIR") or os.path.expanduser("~/.claude"), "state/evals/last.json"))
    a.add_argument("--self-check", action="store_true")
    o = a.parse_args()
    if o.self_check:
        return self_check()
    if o.runs < 1 or not 1 <= o.min_pass <= o.runs:
        print("evals: need 1 <= min-pass <= runs", file=sys.stderr)
        return 2
    cases = load_cases(o.case)  # config errors exit 2 before any money is spent
    date = datetime.datetime.now().isoformat(timespec="seconds")
    if not shutil.which(o.claude):
        msg = "claude not found: " + o.claude
        print("evals: " + msg, file=sys.stderr)
        write_report(o.out, {"date": date, "error": msg, "cases": [], "spent_usd": 0})
        return 1
    spent, report, failed = 0.0, [], 0
    try:
        for case in cases:
            runs, p, f, skipped = [], 0, 0, False
            while p < o.min_pass and f <= o.runs - o.min_pass:
                if spent + o.run_cap > o.budget + 1e-9:
                    skipped = True
                    break
                try:
                    r = run_once(case, o.claude, o.run_cap, o.timeout, o.grace)
                except NoClaude as e:
                    raise
                except Exception as e:  # one broken run must not lose the report
                    r = {"ok": False, "reason": "error: %s" % e, "cost_usd": o.run_cap}
                spent += r["cost_usd"]
                runs.append(r)
                p, f = (p + 1, f) if r["ok"] else (p, f + 1)
            passed = p >= o.min_pass
            why = next((r["reason"] for r in runs if not r["ok"]), "ok")
            if skipped:
                print("SKIP %s (%d/%d) skipped (budget)" % (case["name"], p, len(runs)))
                report.append({"name": case["name"], "passed": False, "skipped": True, "reason": "skipped (budget)", "runs": runs})
                continue
            failed += not passed
            print("%s %s (%d/%d) %s" % ("PASS" if passed else "FAIL", case["name"], p, len(runs), why if not passed else ""))
            report.append({"name": case["name"], "passed": passed, "reason": why if not passed else "ok", "runs": runs})
        print("spent %.3f USD of %.2f" % (spent, o.budget))
        write_report(o.out, {"date": date, "cases": report, "spent_usd": round(spent, 4)})
    except NoClaude as e:
        print("evals: %s" % e, file=sys.stderr)
        write_report(o.out, {"date": date, "error": str(e), "cases": report, "spent_usd": round(spent, 4)})
        return 1
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
