#!/usr/bin/env bash
# Token spend of ALL sessions in the last N days, by model and by agent type, priced at API rates (a yardstick to
# compare items and before/after a routine change; a subscription is billed differently). Used by /retro.
# Usage: usage.sh [--days N] [--top N]      (default 14 days, 25 rows)
# Reads ~/.claude/projects/*/<sid>.jsonl (main chats) and */<sid>/subagents/agent-*.jsonl + .meta.json (agents).
# USAGE_PROJECTS overrides the projects dir (tests).
set -uo pipefail
days=14 top=25
while [ $# -gt 0 ]; do
  case $1 in
  --days) days=$2; shift 2 ;;
  --top) top=$2; shift 2 ;;
  *) sed -n '2,6p' "$0" >&2; exit 2 ;;
  esac
done
[[ $days =~ ^[0-9]+$ && $top =~ ^[0-9]+$ ]] || { echo "usage: --days and --top take numbers" >&2; exit 2; }
python3 -I - "${USAGE_PROJECTS:-$HOME/.claude/projects}" "$days" "$top" <<'EOF'
import json, glob, os, sys, time, re, statistics as st, collections
P, days, top = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
cut = time.time() - days * 86400
# $ per 1M tokens: input, cache write (1.25x input), cache read, output. Source: claude-api skill table cached 2026-11-03;
# update when prices change.
W = {'opus': (4, 5, .2, 20), 'sonnet': (2, 2.5, .1, 10), 'haiku': (.1, .125, .01, .5)}
agg = collections.defaultdict(lambda: [0.0, 0])      # (model, agent) -> cost, calls
entry = collections.defaultdict(list)                # model -> first-call context of each agent
mainctx = []
def fam(m): return next((k for k in W if k in (m or '')), None)
def read(f):
    seen, out = set(), []
    for line in open(f, errors='ignore'):
        if '"usage"' not in line: continue
        try: m = json.loads(line).get('message') or {}
        except ValueError: continue
        u, mid = m.get('usage'), m.get('id')
        if not u or mid in seen or not fam(m.get('model')): continue
        seen.add(mid)  # one API response is split over several lines with the same id
        v = [u.get(k, 0) or 0 for k in ('input_tokens', 'cache_creation_input_tokens', 'cache_read_input_tokens', 'output_tokens')]
        out.append((fam(m.get('model')), v))
    return out
def cost(f, v): return sum(x * w for x, w in zip(v, W[f])) / 1e6
for f in glob.glob(P + '/*/*.jsonl'):
    if os.path.getmtime(f) < cut: continue
    for fm, v in read(f):
        a = agg[(fm, 'MAIN chat')]; a[0] += cost(fm, v); a[1] += 1
        if fm == 'opus': mainctx.append(sum(v[:3]))
for f in glob.glob(P + '/*/*/subagents/agent-*.jsonl'):
    if os.path.getmtime(f) < cut: continue
    try: meta = json.load(open(f[:-6] + '.meta.json'))
    except (OSError, ValueError): meta = {}
    t = meta.get('agentType', '?')
    if re.search(r'review|revis', meta.get('description', '').lower()) and 'review' not in t: t += ' [review]'
    rows = read(f)
    if rows: entry[rows[0][0]].append(sum(rows[0][1][:3]))
    for fm, v in rows:
        a = agg[(fm, t)]; a[0] += cost(fm, v); a[1] += 1
tot = sum(a[0] for a in agg.values())
if not tot: print(f"no usage in the last {days} days"); sys.exit(0)
print(f"Last {days} days, at API prices: total ${tot:,.0f}")
bym = collections.Counter()
for (fm, _), a in agg.items(): bym[fm] += a[0]
print("by model: " + " · ".join(f"{m} {100 * c / tot:.1f}%" for m, c in bym.most_common()))
rev = sum(a[0] for (_, t), a in agg.items() if 'review' in t)
print(f"main chats {100 * sum(a[0] for (_, t), a in agg.items() if t == 'MAIN chat') / tot:.1f}% · reviews {100 * rev / tot:.1f}%")
if mainctx: print(f"main chat (opus): {len(mainctx)} calls, context per call avg {sum(mainctx) / len(mainctx) / 1000:.0f}k, max {max(mainctx) / 1000:.0f}k")
for fm, e in entry.items(): print(f"agent entry context ({fm}): median {st.median(e) / 1000:.0f}k over {len(e)} agents")
print(f"\n{'model':7} {'agent':40} {'calls':>6} {'$':>8} {'%':>6}")
for (fm, t), a in sorted(agg.items(), key=lambda x: -x[1][0])[:top]:
    print(f"{fm:7} {t[:40]:40} {a[1]:6} {a[0]:8.1f} {100 * a[0] / tot:6.1f}")
EOF
