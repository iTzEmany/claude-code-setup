#!/usr/bin/env bash
# Tests: goal <-> Stop hook link after a /clear, pilot.sh lifecycle (resume selection, log -, step, status), context.sh.
set -uo pipefail
here=$(dirname "$(readlink -f "$0")")
T=$(mktemp -d) && trap 'rm -rf "$T"' EXIT
unset PILOT_MAX_IN_ROW PILOT_MAX_TOTAL CLAUDE_CODE_SESSION_ID CLAUDE_CODE_AUTO_COMPACT_WINDOW CONTEXT_WARN CONTEXT_STEP
export PILOT_DIR=$T/ob CLAUDE_PROJECT_DIR=$T
cp "$(command -v bash)" "$T/claude" # a process named «claude», like the real one
in_claude() { "$T/claude" -c "$1"; } # every call is a new claude process: one call per process
hook='echo "{\"session_id\":\"B\",\"cwd\":\"$CLAUDE_PROJECT_DIR\"}" | '"$here"'/pilot-stop.sh'
fail() { echo "FAILED: $*"; exit 1; }

# --- full lifecycle: runs inside a single fake claude process
inside() {
  local pass=0 nfail=0 f r out g
  stop_out() { jq -nc --arg s "$1" --argjson bg "${2:-[]}" '{session_id: $s, hook_event_name: "Stop", stop_hook_active: false, background_tasks: $bg}' | "$here/pilot-stop.sh"; }
  expect() { if eval "$2"; then pass=$((pass + 1)); else nfail=$((nfail + 1)); echo "FAILED: $1"; fi; }
  P() { CLAUDE_CODE_SESSION_ID=sess-a "$here/pilot.sh" "$@"; }
  export PILOT_DIR=$T/cycle
  out=$(stop_out sess-none)
  expect "Stop with no goal: lets it stop" '[ -z "$out" ]'
  out=$(CLAUDE_CODE_SESSION_ID=sess-x "$here/pilot.sh" log "orphan" 2>&1); r=$?
  expect "log with no goal bound: warning, exit 0" '[ $r -eq 0 ] && grep -qi "no goal" <<<"$out"'
  f=$(P new "Test: a fake goal")
  expect "new creates the file" '[ -f "$f" ] && grep -q "^status: IN_PROGRESS" "$f"'
  expect "new refuses a second goal in the same session" '! P new "other" 2>/dev/null'
  printf '| 1 | write the test | | 5m | in progress | | |\n| 2 | second | 1 | 5m | todo | | |\n' >>"$f"
  sed -i 's/^| 1 | write.*//; s/^| 2 | second.*//' "$f" # rows go in the Plan section, not at the end of the file
  sed -i '/^|---|---|---|---|---|---|---|$/a | 1 | write the test | | 5m | in progress | | |\n| 2 | second | 1 | 5m | todo | | |' "$f"
  out=$(stop_out sess-a)
  expect "IN_PROGRESS: blocks" '[ "$(jq -r .decision <<<"$out")" = block ]'
  expect "the reason cites the file and the next step" 'jq -r .reason <<<"$out" | grep -qF "$f" && jq -r .reason <<<"$out" | grep -q "write the test"'
  expect "reason pins the in-progress row as printed" 'jq -r .reason <<<"$out" | grep -qF "restart from step 1 write the test and update" && ! jq -r .reason <<<"$out" | grep -qF "| 5m |"'
  P section "Your turn" "- [ ] check device" >/dev/null
  out=$(stop_out sess-a)
  expect "Your turn non-empty: still blocks" '[ "$(jq -r .decision <<<"$out")" = block ]'
  P section "Your turn" "" >/dev/null
  P section Questions "- [ ] answer Q1" >/dev/null
  out=$(stop_out sess-a)
  expect "Questions non-empty: lets it stop" '[ -z "$out" ]'
  P section Questions "" >/dev/null
  touch -d "1 minute ago" "$f" # mtime change resets the no-progress count
  out=$(stop_out sess-a '[{"id": "b1", "command": "just check"}]')
  expect "background jobs: lets it stop" '[ -z "$out" ]'
  out=$("$T/claude" -c "here=$here; $(declare -f stop_out); stop_out sess-other")
  expect "another session in another process is untouched" '[ -z "$out" ]'
  for _ in 1 2 3 4 5; do stop_out sess-a >/dev/null; done
  out=$(stop_out sess-a)
  expect "6th retry in a row with no progress: PAUSED and message" 'jq -e .systemMessage <<<"$out" >/dev/null && grep -q "^status: PAUSED" "$f"'
  out=$(stop_out sess-a)
  expect "PAUSED lets it stop" '[ -z "$out" ]'
  r=$(P resume)
  expect "resume sets the same file IN_PROGRESS" '[ "$r" = "$f" ] && grep -q "^status: IN_PROGRESS" "$f"'
  out=$(stop_out sess-a)
  expect "after resume blocks again" '[ "$(jq -r .decision <<<"$out")" = block ]'
  sed -i 's/^status: .*/status: CANCELLED/' "$f"; out=$(stop_out sess-a)
  expect "CANCELLED lets it stop" '[ -z "$out" ]'
  P resume >/dev/null

  # log: argument, stdin with quotes and specials
  P log "step 1 done: PR #70" >/dev/null
  expect "log adds the line" 'grep -q "step 1 done: PR #70" "$f"'
  P log - <<<"it's \"quoted\" & \$HOME \`x\`" >/dev/null
  expect "log - reads stdin without quoting trouble" 'grep -qF "it'"'"'s \"quoted\" & \$HOME \`x\`" "$f"'

  # step
  # section / decision / step ids
  P section Resume "where: step 1
next: step 2" >/dev/null
  expect "section replaces the body" 'grep -q "^next: step 2" "$f" && ! grep -q "the handoff: keep" "$f" && grep -q "^## Log" "$f"'
  P decision "chose X over Y" >/dev/null
  expect "decision appends to its section" 'sed -n "/^## Decisions/,/^## /p" "$f" | grep -q "^- chose X over Y"'
  expect "section on a missing name fails" '! P section Nope x 2>/dev/null'
  sed -i '/^| 2 | second/a | 3b | lettered | | 5m | todo | | |\n| 1.9.1 | dotted | | 5m | todo | | |' "$f"
  P step 3b done >/dev/null; P step 1.9.1 done >/dev/null
  expect "step accepts 3b and 1.9.1" 'grep -qE "^\| 3b \| lettered \| \| 5m \| done" "$f" && grep -qE "^\| 1.9.1 \| dotted \| \| 5m \| done" "$f"'
  expect "step 1 does not hit 1.9.1" 'grep -q "^| 1.9.1 | dotted | | 5m | done" "$f" && grep -q "| in progress |" "$f"'
  expect "step prints the title for 3b and 1.9.1" '[ "$(P step 3b done)" = "step 3b lettered: done" ] && [ "$(P step 1.9.1 done)" = "step 1.9.1 dotted: done" ]'
  expect "step prints PR #70 for a bare 70" '[ "$(P step 3b done 70)" = "step 3b lettered: done (PR #70)" ]'
  expect "step PR forms: PR 70, PR#9, URL" '[ "$(P step 3b done "PR 70")" = "step 3b lettered: done (PR #70)" ] && [ "$(P step 3b done PR#9)" = "step 3b lettered: done (PR #9)" ] && [ "$(P step 3b done https://github.com/o/r/pull/9)" = "step 3b lettered: done (PR #9)" ]'
  printf '\n## Elsewhere\n| 4z | outside | | 5m | todo | | |\n' >>"$f"
  expect "step ignores a row outside the Plan" '! P step 4z done 2>/dev/null && grep -q "^| 4z | outside | | 5m | todo" "$f"'
  sed -i '/^| 4z /d;/^## Elsewhere$/d' "$f"
  sed -i '/^| 3b /d; /^| 1.9.1 /d' "$f"
  sed -i '/^| 2 | second/a |8.10| ten | | 5m | todo | | |\n| 8.1 | one | | 5m | todo | | |' "$f"
  P step 8.1 done >/dev/null
  expect "step 8.1 does not hit 8.10 (string compare)" 'grep -q "^|8.10| ten | | 5m | todo" "$f" && grep -q "^| 8.1 | one | | 5m | done" "$f"'
  sed -i '/^|8.10| /d; /^| 8.1 /d' "$f"
  out=$(P step 1 done "#70")
  expect "step prints its line" '[ "$out" = "step 1 write the test: done (PR #70)" ]'
  expect "step updates state and PR of row 1" 'grep -qE "^\| 1 \| write the test \| \| 5m \| done \| #70 \|" "$f"'
  expect "step leaves row 2 alone" 'grep -qE "^\| 2 \| second \| 1 \| 5m \| todo \| \| \|" "$f"'
  expect "step on a missing row fails" '! P step 9 done 2>/dev/null'
  P step 2 done >/dev/null; out=$(stop_out sess-a); P step 2 todo >/dev/null
  expect "all steps done: fallback text" 'jq -r .reason <<<"$out" | grep -qF "restart from the first step not done and"'
  out=$(P status)
  expect "status shows the timing line" 'grep -qE "^Start .* elapsed .*avg .* min/step · 1 steps left · ETA .* · tokens " <<<"$out"'

  # resume selection: with no file picks only IN_PROGRESS/PAUSED, newest, never an arbitrary .md
  P close PAUSED "break" >/dev/null
  export PILOT_DIR=$T/sel; mkdir -p "$PILOT_DIR"
  printf 'status: DONE — x\n' >"$PILOT_DIR/2026-01-03-done.md"
  printf 'notes: not a goal\n' >"$PILOT_DIR/zz-pr-50.md"
  printf 'status: PAUSED — old\nsession: s\n' >"$PILOT_DIR/2026-01-01-old.md"
  printf 'status: PAUSED — newer\nsession: s\n' >"$PILOT_DIR/2026-01-02-new.md"
  r=$(CLAUDE_CODE_SESSION_ID=sess-b "$here/pilot.sh" resume)
  expect "resume with no file: newest PAUSED, not pr-50.md nor DONE" '[ "$r" = "$PILOT_DIR/2026-01-02-new.md" ] && grep -q "^status: IN_PROGRESS" "$r" && ! grep -q "^status" "$PILOT_DIR/zz-pr-50.md"'
  rm "$PILOT_DIR"/2026-01-0[12]*.md
  expect "resume with only DONE and junk: fails" '! CLAUDE_CODE_SESSION_ID=sess-c "$here/pilot.sh" resume 2>/dev/null'

  P close DONE "all green & merged in a/b" >/dev/null 2>&1
  export PILOT_DIR=$T/cycle
  P close DONE "all green & merged in a/b" >/dev/null
  expect "close DONE writes special characters" 'grep -qF "status: DONE — all green & merged in a/b" "$f"'
  out=$(stop_out sess-a)
  expect "DONE: lets it stop and drops the link" '[ -z "$out" ] && [ ! -e "$PILOT_DIR/.sessions/sess-a" ]'
  expect "status --all lists the goals" 'CLAUDE_CODE_SESSION_ID= "$here/pilot.sh" status --all | grep -q "DONE"'

  # close any goal / status filter: fresh dir, fake /proc
  export PILOT_DIR=$T/anyclose PILOT_PROC=$T/fp
  mkdir -p "$PILOT_DIR/.sessions" "$T/fp/4242" "$T/fp/4343"
  printf '4242 (claude) S 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 777 19\n' >"$T/fp/4242/stat"
  echo claude >"$T/fp/4242/comm"
  g1=$PILOT_DIR/g-live.md g2=$PILOT_DIR/g-dead.md g3=$PILOT_DIR/g-old.md g4=$PILOT_DIR/g-blk.md
  for g in "$g1" "$g2"; do printf 'status: IN_PROGRESS\nupdated: x\n\n## Log\n- start\n' >"$g"; done
  printf 'status: DONE — a\n' >"$g3"; printf 'status: BLOCKED — b\n' >"$g4"
  echo "$g1" >"$PILOT_DIR/.sessions/proc-4242-777"
  echo "$g2" >"$PILOT_DIR/.sessions/proc-9999-1"
  out=$(P close g-live.md DONE "r" 2>&1); r=$?
  expect "live owner: refused, exit 1, unchanged" '[ $r -eq 1 ] && grep -q "live session (pid 4242); use --force" <<<"$out" && grep -q "^status: IN_PROGRESS" "$g1"'
  P close "$g2" DONE "gone" >/dev/null
  expect "dead owner: closed in one command, link dropped" 'grep -q "^status: DONE — gone" "$g2" && [ ! -e "$PILOT_DIR/.sessions/proc-9999-1" ]'
  echo "$g2" >"$PILOT_DIR/.sessions/proc-4242-778" # same pid, other start time
  printf 'status: IN_PROGRESS\n' >"$g2"; rm "$PILOT_DIR/.sessions/proc-4242-777"; echo "$g2" >"$PILOT_DIR/.sessions/proc-4242-1"
  P close g-dead.md BLOCKED "stale" >/dev/null 2>&1
  expect "same pid, different start: treated as dead" 'grep -q "^status: BLOCKED — stale" "$g2"'
  echo "$g1" >"$PILOT_DIR/.sessions/proc-4242-777"
  P close g-live.md PAUSED "forced" --force >/dev/null
  expect "--force closes a live owner's goal" 'grep -q "^status: PAUSED — forced" "$g1"'
  printf 'status: IN_PROGRESS\n' >"$g2"
  out=$(P status); n=$(grep -c . <<<"$out")
  expect "status default: only open goals (2 of 4)" '[ "$n" -eq 2 ] && grep -q g-live <<<"$out" && grep -q g-dead <<<"$out"'
  out=$(P status --all); n=$(grep -c . <<<"$out")
  expect "status --all: every goal (4)" '[ "$n" -eq 4 ]'
  # explicit close of another goal keeps this session's own binding
  gx=$PILOT_DIR/g-x.md; gy=$PILOT_DIR/g-y.md
  printf 'status: IN_PROGRESS\n' >"$gx"; printf 'status: IN_PROGRESS\n' >"$gy"
  echo "$gx" >"$PILOT_DIR/.sessions/sess-a"; echo "$gy" >"$PILOT_DIR/.sessions/sess-y"
  P close g-y.md DONE "other" >/dev/null
  expect "explicit close of another goal keeps own links, drops the target's" '[ -f "$PILOT_DIR/.sessions/sess-a" ] && [ ! -e "$PILOT_DIR/.sessions/sess-y" ]'
  out=$(P close 2>&1); r=$?
  expect "close with no args: usage error" '[ $r -ne 0 ] && grep -q "^pilot: usage: pilot.sh close" <<<"$out"'
  unset PILOT_PROC
  export PILOT_DIR=$T/cycle

  # worktree from HEAD of the current branch + profile setup
  g=$T/repo; mkdir -p "$g/.claude" && git -C "$g" init -q -b main && git -C "$g" -c user.email=a@b -c user.name=t commit -q --allow-empty -m i
  echo base >"$g/f" && git -C "$g" add f && git -C "$g" -c user.email=a@b -c user.name=t commit -q -m c
  printf -- '- Worktree setup: touch setup-ran\n' >"$g/.claude/pilot.md"
  r=$(cd "$g" && CLAUDE_PROJECT_DIR=$g "$here/pilot.sh" worktree wt1 2>/dev/null)
  expect "worktree created from HEAD, with the setup line run" '[ -f "$r/f" ] && [ -f "$r/setup-ran" ] && [ "$(git -C "$r" rev-parse HEAD)" = "$(git -C "$g" rev-parse HEAD)" ]'

  # setup line cleanup (backticks, trailing comment, placeholder) and an explicit ref
  git -C "$g" tag v1 HEAD && echo two >"$g/f" && git -C "$g" -c user.email=a@b -c user.name=t commit -qam two
  printf -- '- Worktree setup: `touch setup2` (once per worktree) # note\n' >"$g/.claude/pilot.md"
  r=$(cd "$g" && CLAUDE_PROJECT_DIR=$g "$here/pilot.sh" worktree wt2 v1 2>/dev/null)
  expect "worktree at the given ref, setup stripped of backticks and comments" '[ "$(cat "$r/f")" = base ] && [ -f "$r/setup2" ]'
  printf -- '- Worktree setup: <command>\n' >"$g/.claude/pilot.md"
  r=$(cd "$g" && CLAUDE_PROJECT_DIR=$g "$here/pilot.sh" worktree wt3 2>&1)
  expect "placeholder setup is skipped" '! grep -q "^setup:" <<<"$r"'

  echo "cycle: $pass passed, $nfail failed"
  [ "$nfail" -eq 0 ]
}
if [ "${1:-}" = --inside ]; then
  inside
  exit
fi

# --- context.sh: per-model window and re-warn
ctx() { # ctx <post|start> <json>: runs context.sh with HOME=$T/h
  HOME=$T/h "$here/context.sh" "$1" <<<"$2"
}
mkdir -p "$T/h/.claude"
cat >"$T/h/.claude/settings.json" <<'E'
{"autoCompactWindow": 250000, "modelSettings": {"claude-opus-5-5": {"autoCompactWindow": 1000000}, "claude-x": {"autoCompactWindow": 200000}}}
E
tr_() { # tr_ <model> <tokens> -> transcript path
  printf '{"type":"assistant","message":{"model":"%s","usage":{"input_tokens":1,"cache_read_input_tokens":%s}}}\n' "$1" "$(($2 - 1))" >"$T/t.jsonl"
  echo "$T/t.jsonl"
}
pj() { jq -nc --arg t "$1" --arg s "$2" '{session_id: $s, transcript_path: $t, cwd: env.CLAUDE_PROJECT_DIR}'; }
out=$(ctx post "$(pj "$(tr_ claude-opus-5-5 600000)" c1)")
[ -z "$out" ] || fail "opus window 1M: 600k must not warn ($out)"
out=$(ctx post "$(pj "$(tr_ claude-opus-5-5 960000)" c1)")
grep -q 'Context at 960k' <<<"$out" || fail "opus window 1M: warn at 950k ($out)"
warn() { ctx post "$(pj "$(tr_ "$2" "$3")" "$1")"; } # warn <session> <model> <tokens>
out=$(warn c2 claude-x 140000); [ -z "$out" ] || fail "window 200k: 140k is below 150k ($out)"
out=$(warn c2 claude-x 155000); grep -q 'Context at 155k' <<<"$out" || fail "window 200k: first warning at 150k ($out)"
out=$(warn c2 claude-x 170000); [ -z "$out" ] || fail "same level: no repeat ($out)"
out=$(warn c2 claude-x 205000); grep -q 'Context at 205k' <<<"$out" || fail "re-warn after +50k ($out)"
out=$(warn c3 claude-unknown 190000); [ -z "$out" ] || fail "no model entry: top-level 250k, 190k silent ($out)"
out=$(warn c3 claude-unknown 210000); grep -q 'Context at 210k' <<<"$out" || fail "no model entry: warns at 200k ($out)"
out=$(warn c3 claude-unknown 210000 | jq -r '.hookSpecificOutput.additionalContext'); : # marker already at this level
echo '{}' >"$T/h/.claude/settings.json"
out=$(warn c4 claude-unknown 340000); [ -z "$out" ] || fail "default window 400k: 340k silent ($out)"
out=$(warn c4 claude-unknown 360000); grep -q 'Handoff written: type /clear' <<<"$out" || fail "no goal: one-sentence handoff text ($out)"

# start: Italian + Telegram status always, even with no goal
for src in startup compact clear; do
  out=$(ctx start "$(jq -nc --arg s c9 --arg src $src '{session_id: $s, source: $src, cwd: env.CLAUDE_PROJECT_DIR}')" | jq -r '.hookSpecificOutput.additionalContext')
  grep -q 'Reply to the user in Italian.' <<<"$out" && grep -qE 'Telegram: (attivo|non collegato)' <<<"$out" || fail "start/$src: Italian + Telegram line ($out)"
done
out=$(in_claude "bash -c 'true'; exec -a 'x --channels y' $(command -v bash) -c '$here/context.sh start <<<\"{\\\"session_id\\\":\\\"c9\\\",\\\"source\\\":\\\"startup\\\"}\"'" 2>&1 | jq -r '.hookSpecificOutput.additionalContext' 2>/dev/null)
grep -q 'Telegram: attivo' <<<"$out" || fail "start: --channels in an ancestor cmdline -> attivo ($out)"
ctx start "$(jq -nc '{session_id: "c4", source: "compact", cwd: env.CLAUDE_PROJECT_DIR}')" >/dev/null
[ ! -e "$PILOT_DIR/handoff/.warned-c4" ] || fail "start must reset the warned marker"

# --- pilot-stop link across /clear: pilot.sh sees one session id, the hook another, same claude process
out=$(in_claude "CLAUDE_CODE_SESSION_ID=A $here/pilot.sh new test >/dev/null && $hook")
grep -q '"decision":"block"' <<<"$out" || fail "same process, different session id: the hook does not block ($out)"
out=$(in_claude "$hook")
[ -z "$out" ] || fail "different process: the hook must not see the goal ($out)"
out=$(in_claude "CLAUDE_CODE_SESSION_ID=A2 $here/pilot.sh new bis >/dev/null && CLAUDE_CODE_SESSION_ID=A3 $here/pilot.sh close DONE end >/dev/null && $hook")
[ -z "$out" ] || fail "DONE goal: the hook must let it stop ($out)"
out=$(in_claude "CLAUDE_CODE_SESSION_ID=C $here/pilot.sh new first >/dev/null && $here/pilot.sh close PAUSED x >/dev/null &&
  CLAUDE_CODE_SESSION_ID=D $here/pilot.sh new second >/dev/null && $hook")
grep -q 'second' <<<"$out" || fail "/clear with a PAUSED goal: new must start and the hook follow the new one ($out)"
"$T/claude" "$0" --inside | grep -v '^cycle: .* 0 failed$'; [ "${PIPESTATUS[0]}" -eq 0 ] || fail "lifecycle"
echo ok
