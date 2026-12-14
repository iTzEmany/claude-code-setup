#!/usr/bin/env bash
# Risk map of a change: which changed executable lines the tests run and which they do not.
# Uncovered lines go to the reviewer (read in depth); covered lines go to the breaker (mutate them to test the tests).
# Usage: risk-map.sh <lcov file> <git range or sha>   (run inside the repo; e.g. risk-map.sh coverage/lcov.info origin/main..HEAD)
# lcov comes from the project's targeted coverage command (profile row "coverage"): vitest/jest --coverage,
# flutter test --coverage, pytest --cov-report=lcov, cargo llvm-cov --lcov, …
# Last output line: «Opus review: yes (<paths>)|no».
# shortcut: heuristic, case-insensitive regex on changed paths and added/removed lines (auth, crypto, secrets, tokens, migrations,
# backup/restore, export, db); false positives are cheap, tune the pattern in OPUS_RE below if it is too noisy or misses.
set -uo pipefail
[ $# -eq 2 ] || { sed -n '4,6p' "$0" >&2; exit 2; }
[ -f "$1" ] || { echo "risk-map: no lcov file $1" >&2; exit 2; }
root=$(git rev-parse --show-toplevel) || exit 2
range=$2
[[ $range == *..* ]] || range="$range^!" # a single sha: that commit only
git diff -U0 --no-color "$range" >/dev/null || exit 2
export OPUS_DIFF_RE='(^|[^a-z0-9_])(password|passphrase|cipher|encrypt|decrypt|keystore|secret|migration)([^a-z0-9_]|$)' # strong terms only, word-bounded
export OPUS_RE='auth|login|passw|crypt|cipher|key ?store|keystore|secret|token|migrat|schema|backup|restore|export|database|(^|[^a-z])db([^a-z]|$)'
opus_files=$(git diff --name-only "$range" | grep -iE "$OPUS_RE")
# a diff line (not the file headers) that matches: the paths of those files too
opus_diff=$(git diff -U0 --no-color "$range" | awk '/^diff --git/{f=$4; sub(/^b\//,"",f)} /^[+-][^+-]/ && tolower($0) ~ ENVIRON["OPUS_DIFF_RE"] {print f}' | sort -u)
git diff -U0 --no-color "$range" | python3 -I -c '
import sys, os, re
lcov, root = sys.argv[1], sys.argv[2]
hits, cur = {}, None
for line in open(lcov, errors="ignore"):
    line = line.strip()
    if line.startswith("SF:"):
        p = line[3:]
        p = os.path.relpath(p, root) if os.path.isabs(p) else os.path.normpath(p)
        cur = hits.setdefault(p, {})
    elif line.startswith("DA:") and cur is not None:
        n, h = line[3:].split(",")[:2]
        cur[int(n)] = cur.get(int(n), 0) + int(h)
changed, f = {}, None
for line in sys.stdin:
    if line.startswith("+++ "):
        f = None if line.strip() == "+++ /dev/null" else line[6:].rstrip("\n")
        if f: changed.setdefault(f, [])
    elif line.startswith("@@") and f:
        m = re.match(r"@@ -\S+ \+(\d+)(?:,(\d+))? @@", line)
        start, cnt = int(m.group(1)), int(m.group(2) or 1)
        changed[f].extend(range(start, start + cnt))
def spans(ns):
    out, ns = [], sorted(ns)
    for n in ns:
        if out and n == out[-1][1] + 1: out[-1][1] = n
        else: out.append([n, n])
    return ", ".join(f"{a}-{b}" if a != b else f"{a}" for a, b in out)
unc, cov, nodata = [], [], []
for f, ns in sorted(changed.items()):
    if not ns: continue
    if f not in hits: nodata.append(f); continue
    u = [n for n in ns if hits[f].get(n) == 0]
    c = [n for n in ns if hits[f].get(n, 0) > 0]
    if u: unc.append(f"{f}: {spans(u)}")
    if c: cov.append(f"{f}: {spans(c)}")
print("UNCOVERED changed lines (no test runs them: reviewer reads these in depth; test-strategist missed a test?):")
print("\n".join(unc) or "none")
print("COVERED changed lines (tests run them: breaker mutates these to check the tests notice):")
print("\n".join(cov) or "none")
print("NO DATA (changed files missing from the coverage report: non-code, or code no test loads):")
print(", ".join(nodata) or "none")
' "$1" "$root"
opus=$(printf '%s\n%s\n' "$opus_files" "$opus_diff" | grep . | sort -u | paste -sd, -)
echo "Opus review: $([ -n "$opus" ] && echo "yes ($opus)" || echo no)"
