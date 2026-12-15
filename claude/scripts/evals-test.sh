#!/usr/bin/env bash
# Self-test for evals.py: fake `claude` replaying stream-json by a per-run sequence (counter file); temp dirs, faked HOME, no clock.
set -u
d=$(dirname "$(readlink -f "$0")"); fail=0
chk() { [ "$1" = "$2" ] || { echo "FAIL: $3 (got '$1', want '$2')"; fail=1; }; }
T=$(mktemp -d) && trap 'rm -rf "$T"' EXIT
export HOME=$T/home; mkdir -p "$HOME"
# a copy of the script with its own cases dir (cases resolve next to the real path)
mkdir -p "$T/claude/scripts" "$T/claude/evals"; cp "$d/evals.py" "$T/claude/scripts/"
E=$T/claude/scripts/evals.py
cat >"$T/fakeclaude" <<'PY'
#!/usr/bin/env python3
# Like claude 2.1.347 with --max-turns 1: exit 1, subtype error_max_turns, real cost 0.1. Fake claude: run N (counter file) replays EVALS_SEQ[N]: skill:<n> | agent:<type>:<model> | text:<s> | capped:<skill> | hang:<skill>
import json, os, signal, sys
if os.environ.get("EVALS_ARGV"):
    open(os.environ["EVALS_ARGV"], "a").write(json.dumps({"argv": sys.argv[1:], "cwd": os.getcwd(), "ls": os.listdir(".")}) + "\n")
c = os.environ["EVALS_COUNT"]
n = int(open(c).read()) if os.path.exists(c) else 0
open(c, "w").write(str(n + 1))
kind, _, arg = os.environ["EVALS_SEQ"].split()[n].partition(":")
def out(o): print(json.dumps(o), flush=True)
def asst(*items, parent=None): out({"type": "assistant", "parent_tool_use_id": parent, "message": {"content": list(items)}})
out({"type": "system", "subtype": "hook_started"})
out({"type": "system", "subtype": "init"})
tool = lambda name, inp: {"type": "tool_use", "name": name, "input": inp}
if kind == "garbage":
    print("[1]"); print('"str"'); out({"type": "assistant", "parent_tool_use_id": None, "message": {"content": ["x", 3, tool("Skill", {"skill": arg})]}})
    kind = "skill"
if kind == "cost":  # skill call + a result line with a bad total_cost_usd (arg: nan | neg | str | none)
    asst(tool("Skill", {"skill": "diagnosing-bugs-plus"}))
    r = {"type": "result", "subtype": "error_max_turns"}
    if arg != "none": r["total_cost_usd"] = {"nan": float("nan"), "neg": -1, "str": "0.1"}[arg]
    print(json.dumps(r), flush=True); sys.exit(1)
if kind in ("skill", "hang", "trap", "child"):
    asst(tool("Skill", {"skill": arg}))
elif kind == "agent":
    t, m = arg.split(":"); asst(tool("Agent", {"subagent_type": t, "model": m}))
elif kind == "text":
    asst({"type": "text", "text": arg})
if kind == "child":  # grandchild keeps the stdout pipe open, then the parent hangs
    import subprocess; open(os.environ["EVALS_CHILD"], "a").write(str(subprocess.Popen(["sleep", "300"]).pid) + "\n")
    signal.pause()
if kind == "trap":  # ignores TERM: only KILL ends it
    signal.signal(signal.SIGTERM, lambda *_: open(os.environ["EVALS_TERM"], "a").write("t\n")); 
    while True: signal.pause()
if kind == "hang":
    def term(*_): open(os.environ["EVALS_TERM"], "a").write("t\n"); sys.exit(0)
    signal.signal(signal.SIGTERM, term); signal.pause()
out({"type": "result", "subtype": "error_max_budget_usd" if kind == "capped" else "error_max_turns", "total_cost_usd": 0.1}); sys.exit(1)
PY
chmod +x "$T/fakeclaude"
case_() { printf '%s\n' "$2" >"$T/claude/evals/$1.json"; }
run() { # run <seq> [args]: prints stdout; sets rc
  local seq=$1; shift; rm -f "$T/count"
  out=$(EVALS_SEQ=$seq EVALS_COUNT=$T/count EVALS_TERM=$T/term EVALS_CHILD=$T/child EVALS_ARGV=$T/argv timeout 60 python3 -I "$E" --claude "$T/fakeclaude" --out "$T/out.json" "$@" 2>&1); rc=$?
}
has() { grep -qF -- "$2" <<<"$1" || { echo "FAIL: $3 (got '$1')"; fail=1; }; }
case_ sk '{"prompt":"p","expect":{"skill":"diagnosing-bugs-plus"},"forbid":[{"skill":"detective"}]}'

run "skill:diagnosing-bugs-plus skill:diagnosing-bugs-plus"; chk $rc 0 "right skill exit"; has "$out" "PASS sk (2/2)" "decided at 2 passes"
chk "$(cat "$T/count")" 2 "only 2 runs"
run "skill:plug:diagnosing-bugs-plus skill:diagnosing-bugs-plus"; chk $rc 0 "plugin prefix stripped"
run "skill:diagnosing-bugs skill:diagnosing-bugs"; chk $rc 1 "wrong skill exit"; has "$out" "FAIL sk (0/2)" "wrong skill fails early"
run "skill:diagnosing-bugs-plus skill:x skill:x"; chk $rc 1 "1/3 exit"; has "$out" "FAIL sk (1/3)" "1/3 fails"
run "skill:diagnosing-bugs-plus skill:x skill:diagnosing-bugs-plus"; chk $rc 0 "2/3 exit"; has "$out" "PASS sk (2/3)" "2/3 passes"
run "skill:detective skill:detective"; has "$out" "FAIL" "forbidden call"; has "$(cat "$T/out.json")" "forbidden" "forbidden reason in json"
run "capped:diagnosing-bugs-plus capped:diagnosing-bugs-plus capped:diagnosing-bugs-plus"; chk $rc 1 "capped fails"; has "$out" "capped by budget" "capped reason"
run "skill:diagnosing-bugs-plus skill:diagnosing-bugs-plus" --budget 0.35; chk $rc 0 "budget: exit 0 (skipped is not failed)"; has "$out" "SKIP sk (1/1) skipped (budget)" "budget exhausted marks skipped"
has "$out" "spent 0.100 USD of 0.35" "total printed"
python3 -c "import json;d=json.load(open('$T/out.json'));assert d['cases'][0]['skipped'] is True and 'date' in d and d['spent_usd']==0.1" || { echo "FAIL: out json"; fail=1; }

# none case with / without the regex
rm "$T/claude/evals/sk.json"
case_ pc '{"prompt":"p","expect":{"none":true,"reply_regex":"/detective"},"forbid":[{"skill":"detective"}]}'
run "text:prova_/detective text:/detective"; chk $rc 0 "none + regex"; has "$out" "PASS pc" "none passes"
run "text:ciao text:ciao"; chk $rc 1 "none without regex"
run "skill:detective skill:detective"; chk $rc 1 "none with forbidden skill"
# agent case
rm "$T/claude/evals/pc.json"
case_ ex '{"prompt":"p","expect":{"agent":{"subagent_type":"Explore","model":"haiku"}}}'
run "agent:Explore:haiku agent:Explore:haiku"; chk $rc 0 "agent ok"
run "agent:Explore:opus agent:Explore:opus"; chk $rc 1 "agent wrong model"

# timeout fallback: the hung process is terminated, the run fails and is charged the cap
rm -f "$T/term"
run "hang:diagnosing-bugs-plus hang:diagnosing-bugs-plus" --timeout 3; chk $rc 1 "hang: timeout fails"; has "$out" "timeout" "timeout reason"
chk "$(wc -l <"$T/term")" 2 "both hung runs were terminated"; has "$out" "spent 0.600 USD" "timeout charged the cap"
run "x" --case nope; chk $rc 2 "unknown case: exit 2"
python3 -I "$E" --runs 3 --min-pass 5 >/dev/null 2>&1; chk $? 2 "usage error exit 2"

rm -f "$T/claude/evals/"*.json; case_ sk '{"prompt":"p","expect":{"skill":"diagnosing-bugs-plus"}}'
# argv and cwd of a run
rm -f "$T/argv"; run "skill:diagnosing-bugs-plus skill:diagnosing-bugs-plus"
python3 - "$T/argv" <<'PY' || { echo "FAIL: argv/cwd"; fail=1; }
import json, sys
r = [json.loads(l) for l in open(sys.argv[1])][0]; a = r["argv"]
assert a[0] == "-p" and "--no-session-persistence" in a and "--verbose" in a
assert a[a.index("--max-turns") + 1] == "1" and a[a.index("--max-budget-usd") + 1] == "0.30", a
assert a[a.index("--output-format") + 1] == "stream-json" and a[a.index("--permission-mode") + 1] == "default"
assert r["ls"] == [] and "claude" not in r["cwd"].split("/")[-1], r
PY
# bad cost values never crash: the run is charged the cap (0.30 per run)
for v in nan neg str none; do run "cost:$v cost:$v"; chk $rc 0 "cost $v: no crash"; has "$out" "spent 0.600 USD" "cost $v charges the cap"; done
# non-object lines and string content items are skipped
run "garbage:diagnosing-bugs-plus garbage:diagnosing-bugs-plus"; chk $rc 0 "garbage stream tolerated"
# TERM-ignoring process and a grandchild holding the pipe: both end, killed through the process group
rm -f "$T/term" "$T/child"
run "trap:x trap:x" --timeout 1 --grace 1; chk $rc 1 "trap: fails"; has "$out" "timeout" "trap: timeout reason"; chk "$(wc -l <"$T/term")" 2 "trap: TERM was sent to both runs"
run "child:x child:x" --timeout 1 --grace 1; chk $rc 1 "child: fails"; has "$out" "timeout" "child: timeout reason"
for pid in $(cat "$T/child"); do kill -0 "$pid" 2>/dev/null && { echo "FAIL: grandchild $pid survived"; kill -9 "$pid"; fail=1; }; done
# config errors exit 2 before any run (the fake would count it)
for bad in '[]' '{"prompt":"p"}' '{"prompt":"p","expect":{"none":true,"reply_regex":"("}}' '{"prompt":"p","expect":{"skill":"a"},"forbid":"x"}' '{"prompt":1,"expect":{"skill":"a"}}' '{"prompt":"p","expect":{"skill":3}}'; do
  rm -f "$T/claude/evals/"*.json "$T/count"; case_ bad "$bad"; run "skill:a skill:a"; chk $rc 2 "bad case $bad: exit 2"; [ -e "$T/count" ] && { echo "FAIL: bad case ran"; fail=1; }
done
rm -f "$T/claude/evals/"*.json; case_ sk '{"prompt":"p","expect":{"skill":"diagnosing-bugs-plus"}}'
# claude missing: error result in last.json
rm -f "$T/out.json"; python3 -I "$E" --claude "$T/nonexistent" --out "$T/out.json" >/dev/null 2>&1; chk $? 1 "claude missing: exit 1"
python3 -c "import json;d=json.load(open('$T/out.json'));assert 'claude not found' in d['error']" || { echo "FAIL: missing claude result"; fail=1; }
[ -e "$T/out.json.tmp" ] && { echo "FAIL: tmp left"; fail=1; }
python3 -I "$d/evals.py" --self-check >/dev/null; chk $? 0 "self-check"
exit $fail
