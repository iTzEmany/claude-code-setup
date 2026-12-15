#!/usr/bin/env bash
# Self-test for hooks/guard-processes.sh.
set -u
g=$(dirname "$(readlink -f "$0")")/../hooks/guard-processes.sh; fail=0
dd=$(mktemp -d); export GUARD_DENY_FILE=$dd/state/d.tsv; mkdir -p "$dd/state"; : >"$GUARD_DENY_FILE"
chk() { # chk <rule|none> <token> ; reads $GUARD_DENY_FILE then empties it
  local n; n=$(wc -l <"$GUARD_DENY_FILE" 2>/dev/null || echo 0)
  if [ "$1" = none ]; then [ "$n" -eq 0 ] || { echo "FAIL: allowed call counted ($1)"; fail=1; }
  else [ "$n" -eq 1 ] && [ "$(awk -F'\t' 'NF==3 && $1 ~ /^[0-9-]+$/ {print $3}' "$GUARD_DENY_FILE")" = "$1" ] || { echo "FAIL: counter for $1: $(cat "$GUARD_DENY_FILE")"; fail=1; }
    ! grep -q "$2" "$GUARD_DENY_FILE" || { echo "FAIL: command text in counter file"; fail=1; }; fi
  : >"$GUARD_DENY_FILE"
}
t() { # t deny|ok <command>
  out=$(jq -n --arg c "$2" '{tool_input:{command:$c}}' | "$g")
  if [ "$1" = deny ]; then [ -n "$out" ] || { echo "FAIL (should deny): $2"; fail=1; }
  else [ -z "$out" ] || { echo "FAIL (should allow): $2"; fail=1; }; fi
}
t deny 'pkill foo'; t deny 'ls && killall x'; t deny 'sudo -u x pkill foo'; t deny 'sudo pkill foo'
t deny 'sleep 300'; t deny 'sleep 5m'; t deny 'sleep 1h'; t deny 'sleep 200 300'; t deny 'sleep 1m 4m'; t deny 'sleep infinity'
t deny '(sleep 1200'; t deny '( sleep 1200 )'; t deny '(sleep 1200)'; t deny 'if true; then sleep 999; fi'; t deny 'while x; do sleep 900; done'
t deny '! sleep 600'; t deny 'true && { sleep 600; }'; t deny 'nohup sleep 600 &'
t deny 'timeout 720 tail -f /dev/null'; t deny 'tail -f /dev/null'; t deny 'tail -F /dev/null'; t deny 'tail --follow /dev/null'; t deny 'tail -n0 -f /dev/null'
t deny 'timeout 300 sleep 400'; t deny 'timeout -s KILL 600 cat'; t deny 'timeout 10m tail -f x.log'; t deny 'x && timeout 900 sleep 1000'
t ok 'tail -f x 2> /dev/null'; t ok 'tail -f x 2>/dev/null'; t ok 'timeout 600 cat file.txt'; t deny 'timeout 600 cat'; t deny 'timeout 600 cat -u'
t ok 'timeout 60 tail -f x.log'; t ok 'timeout 900 npm test'; t ok 'tail -n 5 /dev/null'; t ok 'tail -f x.log'; t ok 'timeout 299 sleep 5'
t ok 'sleep 5'; t ok 'sleep 1m 30'; t ok 'sleep 299'; t ok 'echo pkill'; t ok 'grep sleep 999 f'; t ok 'ls | wc -l'
t ok $'cat <<EOF\npkill foo\nsleep 999\nEOF'
t ok $'cat <<-\'EOF\'\n\tkillall x\n\tEOF\necho hi'
t deny $'cat <<EOF\nx\nEOF\npkill foo'
t ok $'git commit -m "$(cat <<\'EOF\'\nfix\nsleep 999\npkill x\nEOF\n)"'; t deny $'git commit -m "$(cat <<\'EOF\'\nfix\nEOF\n)"\nsleep 999'
t deny $'jq . <<<"abc"\nsleep 999'; t deny $'echo $((1<<n))\nsleep 999'; t ok $'cat <<EOF\nsleep 999\nEOF'
# wait loops: bounded by timeout; subagent + background denied
L="until grep -q END x.log; do sleep 5; done"; B="timeout 20m bash -c '$L'"
t deny "$L"; t deny 'while true; do sleep 5; done'; t deny "cd x && $L"; t ok "$B"; t ok "cd x && timeout 5m bash -c '$L'"
t ok "timeout -s KILL 90 sh -c 'while true; do sleep 5; done'"; t ok 'while read l; do echo $l; done < f'; t ok 'for i in 1 2; do sleep 1; done'
t ok $'git commit -m "$(cat <<\'EOF\'\nuntil x; do sleep 5; done\nEOF\n)"'
ta() { # ta deny|ok <agent_id> <bg true|false> <command>
  out=$(jq -n --arg c "$4" --arg a "$2" --argjson b "$3" '{agent_id:$a,tool_input:{command:$c,run_in_background:$b}}' | "$g")
  if [ "$1" = deny ]; then [ -n "$out" ] || { echo "FAIL (should deny): $2 $3 $4"; fail=1; }
  else [ -z "$out" ] || { echo "FAIL (should allow): $2 $3 $4"; fail=1; }; fi
}
ta deny a1 true "$B"; ta ok a1 false "$B"; ta ok "" true "$B"; ta deny a1 false "$L"; ta ok a1 true 'npm test'
lt=$(mktemp -d); ln -s "$g" "$lt/guard-processes.sh"
[ -n "$(jq -n '{tool_input:{command:"sleep 999"}}' | "$lt/guard-processes.sh")" ] || { echo "FAIL: symlinked hook must find lib"; fail=1; }; rm -r "$lt"
# kill: own = child of this shell (session root override), foreign = reparented, in its own session
export GUARD_SESSION_PID=$$
sleep 30 & own=$!
fpid=$(setsid sh -c 'sleep 30 >/dev/null 2>&1 & echo $!'); sleep 0.2
t ok "kill $own"; t ok "kill -9 $own"; t ok "/bin/kill -s TERM $own"; t ok "sudo kill $own"; t ok "env kill $own $own"
t deny "kill $fpid"; t deny "kill -9 $fpid"; t deny "sudo kill -s TERM $fpid"; t deny "echo hi; kill $own $fpid"
t deny "kill -- -$fpid"; t deny "kill -9 -$fpid"; t deny "kill -TERM -$fpid"
t ok 'kill 999999'; t ok 'kill -- -999999'; t ok 'kill %1'; t ok 'kill $!'; t ok 'kill -9 $VAR'; t ok 'kill $(pgrep x)'; t ok 'kill -l'

: >"$GUARD_DENY_FILE"
c() { jq -n --arg c "$1" --arg a "${2:-}" --argjson b "${3:-false}" '{agent_id:$a,tool_input:{command:$c,run_in_background:$b}}' | "$g" >/dev/null; }
c 'pkill SECRETTOKEN'; chk kill-by-name SECRETTOKEN
c 'sleep 999 # SECRETTOKEN'; chk long-sleep SECRETTOKEN
c "$L # SECRETTOKEN"; chk unbounded-loop SECRETTOKEN
c "$B # SECRETTOKEN" a1 true; chk bg-wait-loop SECRETTOKEN
c "kill $fpid # SECRETTOKEN"; chk foreign-pid SECRETTOKEN
c 'echo SECRETTOKEN'; chk none x
kill $own $fpid 2>/dev/null; out=$(jq -n '{tool_input:{command:"pkill x"}}' | env -u HOME -u GUARD_DENY_FILE "$g"); rc=$?; { [ $rc -eq 0 ] && [ -n "$out" ]; } || { echo "FAIL: no HOME must still deny (rc=$rc)"; fail=1; }
# missing helper: the hook still denies; symlinked hook finds the helper
hd=$(mktemp -d); mkdir -p "$hd/hooks/lib" "$hd/scripts"; cp "$g" "$hd/hooks/"; cp "$(dirname "$g")/lib/strip-heredoc.awk" "$hd/hooks/lib/"
out=$(jq -n '{tool_input:{command:"pkill x"}}' | "$hd/hooks/guard-processes.sh"); rc=$?; { [ $rc -eq 0 ] && [ -n "$out" ]; } || { echo "FAIL: missing helper must still deny (rc=$rc)"; fail=1; }
rm -r "$hd"; : >"$GUARD_DENY_FILE"
lt=$(mktemp -d); ln -s "$g" "$lt/guard-processes.sh"; jq -n '{tool_input:{command:"pkill x"}}' | "$lt/guard-processes.sh" >/dev/null; chk kill-by-name x; rm -r "$lt"
rm -r "$dd"
[ $fail -eq 0 ] && echo "guard-test: OK"; exit $fail
