#!/usr/bin/env bash
# Self-test for hooks/detective-guard.sh.
set -u
g=$(dirname "$(readlink -f "$0")")/../hooks/detective-guard.sh; fail=0
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export HOME=$tmp/home DETECTIVE_MARK_DIR=$tmp/m DETECTIVE_NOTES_DIR=$tmp/notes
mkdir -p "$HOME" "$DETECTIVE_MARK_DIR" "$DETECTIVE_NOTES_DIR"
unset DETECTIVE_MAX_AGE_MIN
export GUARD_DENY_FILE=$tmp/state/d.tsv; mkdir -p "$tmp/state"
chk() { # chk <rule|none> <token> ; reads $GUARD_DENY_FILE then empties it
  local n; n=$(wc -l <"$GUARD_DENY_FILE" 2>/dev/null || echo 0)
  if [ "$1" = none ]; then [ "$n" -eq 0 ] || { echo "FAIL: allowed call counted ($1)"; fail=1; }
  else [ "$n" -eq 1 ] && [ "$(awk -F'\t' 'NF==3 && $1 ~ /^[0-9-]+$/ {print $3}' "$GUARD_DENY_FILE")" = "$1" ] || { echo "FAIL: counter for $1: $(cat "$GUARD_DENY_FILE")"; fail=1; }
    ! grep -q "$2" "$GUARD_DENY_FILE" || { echo "FAIL: command text in counter file"; fail=1; }; fi
  : >"$GUARD_DENY_FILE"
}
: >"$GUARD_DENY_FILE"
mark=$DETECTIVE_MARK_DIR/sess-1; echo x >"$mark"
run() { # run <session> <tool> <json tool_input>
  jq -n --arg s "$1" --arg t "$2" --argjson i "$3" '{session_id:$s,tool_name:$t,tool_input:$i}' | "$g"
}
t() { # t deny|ok <command>
  out=$(run sess-1 Bash "$(jq -n --arg c "$2" '{command:$c}')")
  if [ "$1" = deny ]; then [ -n "$out" ] || { echo "FAIL (should deny): $2"; fail=1; }
  else [ -z "$out" ] || { echo "FAIL (should allow): $2"; fail=1; }; fi
}
f() { # f deny|ok <tool> <path>
  out=$(run sess-1 "$2" "$(jq -n --arg p "$3" '{file_path:$p}')")
  if [ "$1" = deny ]; then [ -n "$out" ] || { echo "FAIL (should deny): $2 $3"; fail=1; }
  else [ -z "$out" ] || { echo "FAIL (should allow): $2 $3"; fail=1; }; fi
}
t deny 'rm x'; t deny 'ls && rm -rf x'; t deny 'mv a b'; t deny 'cat f | tee out'; t deny 'echo hi > file'; t deny 'echo hi >> file'; t deny 'echo hi &> file'
t deny "sed -i s/a/b/ f"; t deny 'sed -ni p f'; t deny 'systemctl restart foo'; t deny 'systemctl --user stop foo'; t deny 'apt install x'; t deny 'pip install x'
t deny 'git commit -m x'; t deny 'git checkout main'; t deny 'git -C /x push'; t deny 'kill 123'; t deny 'chmod +x f'; t deny 'sudo ls'; t deny 'docker run x'
t deny "bash -c 'rm x'"; t deny 'sh -c "echo a > b"'; t deny 'FOO=1 rm x'; t deny 'nohup rm x'; t deny 'timeout 5 rm x'; t deny 'touch f'; t deny 'mkdir d'
t deny 'git branch -D x'; t deny 'docker compose up'; t deny 'npm install'; t deny 'dpkg -i x.deb'; t deny 'crontab -e'; t deny 'echo a > ../x'
# bypasses found in review
t deny '\rm x'; t deny '"rm" x'; t deny "r''m x"; t deny 'if mv a b; then echo ok; fi'; t deny 'while rm x; do :; done'; t deny 'ls | xargs -I {} rm {}'
t deny 'xargs -P 4 rm'; t deny '/usr/bin/env rm x'; t deny '/usr/bin/time rm x'; t deny 'env -C /tmp rm x'; t deny 'FOO="a b" rm x'; t deny '(rm x)'; t deny 'builtin rm x'
t deny 'eval "rm x"'; t deny 'echo rm x | sh'; t deny 'bash <<< "rm x"'; t deny "bash -x -c 'mv a b'"; t deny 'bash -e -c "rm x"'; t deny 'echo a >| f'; t deny 'ls >&f'; t deny 'ls > >(tee f)'
t deny $'echo $((1<<n))\nrm x'; t deny $'jq . <<<"abc"\nmv a b'; t deny $'echo "see <<EOF docs"\nmv a b'; t deny 'ls |& tee f'
t deny 'find . -delete'; t deny 'find . -exec rm {} \;'; t deny 'journalctl --vacuum-time=1d'; t deny 'docker system prune'; t deny 'podman volume rm v'; t deny 'systemctl try-restart x'
t deny 'systemctl poweroff'; t deny 'systemctl -n 5 stop x'; t deny 'reboot'; t deny 'shutdown now'; t deny 'python3 -m pip install x'; t deny 'curl -o f http://x'; t deny 'curl -sSLO http://x'
t deny 'wget http://x'; t deny 'tar xf a.tar'; t deny 'tar -czf a.tgz d'; t deny 'git add .'; t deny 'git config user.name x'; t deny 'git -C d commit -m x'; t deny 'git --work-tree x commit'
t deny 'git branch --delete x'; t deny 'git branch newb'; t deny 'git stash'; t deny 'git remote add o u'; t deny 'perl -pi -e 1 f'; t deny 'perl -i.bak -e 1 f'; t deny 'apt-get upgrade'
t deny '~/.claude/scripts/watch.sh --heavy 1m l -- rm -rf build'; t deny 'watch.sh --heavy 5m /tmp/x.log -- npm ci'; t deny 'setsid rm x'; t deny 'setsid -f rm x'; t deny 'stdbuf -oL rm x'; t deny 'ionice -c 3 rm x'; t deny 'ionice -n 7 -p 1 rm x'
t deny 'mount /dev/x /mnt'; t deny 'kill -9 1'; t deny 'crontab f'; t deny 'sudo kill 1'
# false denies fixed
t ok 'command -v rm'; t ok 'echo rm'; t ok 'ls -l /bin/rm'; t ok 'grep sudo f'; t ok 'git stash list'; t ok 'git stash show'; t ok 'git tag'; t ok 'git tag -n'; t ok 'git tag --contains HEAD'; t ok 'git tag -l "v*"'
t ok 'git fetch'; t ok 'git config --get user.name'; t ok 'git config --list'; t ok 'git config user.name'; t ok 'git branch -a'; t ok 'git branch --contains abc'; t ok 'git -C d log'; t ok 'mount'; t ok 'mount | grep x'
t ok 'kill -0 123'; t ok 'kill -l'; t ok 'apt-get -s upgrade'; t ok 'crontab -l -u x'; t ok 'perl -MList::Util=sum -e 1'; t ok 'systemctl -n 5 status x'; t ok 'find . -name a'; t ok 'journalctl -u x --since today'
t ok 'wget -qO- http://x'; t ok 'wget -O - http://x'; t ok 'wget --spider http://x'; t ok 'curl -sSL http://x'; t ok 'tar tf a.tar'; t ok 'tar -tzf a.tgz'; t ok 'docker ps -a'; t ok 'docker system df'
t ok $'cat <<EOF\na -> b\nEOF'; t ok $'echo $((1<<2))\nls'; t ok 'jq . <<<"a > b"'; t ok 'ls # > x'; t ok 'echo x > "/dev/null"'; t ok 'bash script.sh'
t ok 'watch.sh --heavy 1m l -- ls'; t ok 'setsid ls'; t ok 'stdbuf -oL ls'; t ok 'ionice -c 3 ls'
t ok '/usr/bin/env ls'; t ok 'FOO="a b" ls'; t ok 'xargs -I {} ls {}'; t ok 'ls; detective-mode.sh off'
# big input: a ~1.2 MB command starting with rm must still be denied (SIGPIPE under pipefail)
{ printf 'rm x\n'; yes 'echo padding padding padding padding' | head -n 30000; } | jq -Rs '{session_id:"sess-1",tool_name:"Bash",tool_input:{command:.}}' | "$g" | grep -q deny || { echo "FAIL: big command starting with rm must deny"; fail=1; }
t ok 'cat f'; t ok 'ls -la'; t ok 'journalctl -b'; t ok 'systemctl status foo'; t ok 'systemctl --user status foo'; t ok 'git log --oneline'; t ok 'git status'
t ok 'git diff'; t ok 'git branch'; t ok 'apt list --installed'; t ok 'ps aux'; t ok 'ss -ltnp'; t ok 'cmd 2>&1 | tail'; t ok 'cmd > /dev/null'; t ok 'cmd 2>/dev/null'
t ok 'echo a >&2'; t ok 'echo "a -> b"'; t ok 'crontab -l'; t ok 'docker ps'; t ok 'pip list'
t ok "echo hi > $DETECTIVE_NOTES_DIR/n.md"; t ok '~/.claude/scripts/detective-mode.sh off'; t ok "bash -c 'ls'"
t ok $'echo "$(cat <<\'EOF\'\nfix\nsleep 999\npkill x\nEOF\n)"'; t deny $'echo "$(cat <<\'EOF\'\nfix\nEOF\n)"\nrm x'
t ok $'cat <<EOF\nrm -rf /\nEOF'
f deny Write /etc/x; f deny Edit "$tmp/other.txt"; f deny NotebookEdit "$tmp/n.ipynb"; f deny Write "$DETECTIVE_NOTES_DIR/../x"
f ok Write "$DETECTIVE_NOTES_DIR/case.md"; f ok Edit "$DETECTIVE_NOTES_DIR/sub/case.md"
f deny Write "$DETECTIVE_NOTES_DIR-evil/x"
out=$(run sess-1 NotebookEdit "$(jq -n --arg p "$tmp/n.ipynb" '{notebook_path:$p}')"); [ -n "$out" ] || { echo "FAIL: notebook_path outside must deny"; fail=1; }
out=$(run sess-1 NotebookEdit "$(jq -n --arg p "$DETECTIVE_NOTES_DIR/n.ipynb" '{notebook_path:$p}')"); [ -z "$out" ] || { echo "FAIL: notebook_path inside must allow"; fail=1; }
out=$(run sess-1 Read '{"file_path":"/etc/x"}'); [ -z "$out" ] || { echo "FAIL: unknown tool must allow"; fail=1; }
run sess-1 Bash '{"command":"rm x"}' >/dev/null; [ $? -eq 0 ] || { echo "FAIL: deny must exit 0"; fail=1; }
out=$(jq -n '{session_id:"sess-1",tool_name:"Write",tool_input:{file_path:"/etc/x"}}' | env -u HOME -u GUARD_DENY_FILE -u DETECTIVE_NOTES_DIR "$g"); [ -n "$out" ] || { echo "FAIL: no HOME must deny writes"; fail=1; }
touch -d 'now + 1 hour' "$mark"; t ok 'rm x'; echo x >"$mark"; touch -d '1 hour ago' "$mark"
# state: other session, stale marker, no marker
out=$(run sess-2 Bash '{"command":"rm x"}'); [ -z "$out" ] || { echo "FAIL: other session must allow"; fail=1; }
touch -d '3 hours ago' "$mark"; t ok 'rm x'; f ok Write /etc/x
touch -d '1 hour ago' "$mark"; t deny 'rm x'
# idle timeout: an armed judged call refreshes the marker (explicit mtimes, no sleeps); a stale one is not revived
touch -d '90 minutes ago' "$mark"; t ok 'ls'; [ $(( $(date +%s) - $(stat -c %Y "$mark") )) -lt 60 ] || { echo 'FAIL: armed call must refresh the marker'; fail=1; }
touch -d '3 hours ago' "$mark"; t ok 'ls'; [ $(( $(date +%s) - $(stat -c %Y "$mark") )) -gt 7000 ] || { echo 'FAIL: stale marker must not be refreshed'; fail=1; }
touch -d '1 hour ago' "$mark"
DETECTIVE_MAX_AGE_MIN=30 t ok 'rm x'
rm "$mark"; t ok 'rm x'
# deny output shape
echo x >"$mark"
out=$(run sess-1 Bash '{"command":"rm x"}')
jq -e '.hookSpecificOutput.permissionDecision=="deny" and (.hookSpecificOutput.permissionDecisionReason|contains("detective-mode.sh off"))' <<<"$out" >/dev/null || { echo "FAIL: deny output shape"; fail=1; }
out=$(echo 'not json' | "$g"); rc=$?; { [ -z "$out" ] && [ $rc -eq 0 ]; } || { echo "FAIL: malformed stdin must allow"; fail=1; }
out=$(echo '{"tool_name":"Bash","tool_input":{"command":"rm x"}}' | "$g"); [ -z "$out" ] || { echo "FAIL: no session id must allow"; fail=1; }
# the shared lib is found through a symlink to the hook (as ~/.claude/hooks/* are)
mkdir -p "$tmp/ln"; ln -s "$g" "$tmp/ln/detective-guard.sh"
out=$(jq -n '{session_id:"sess-1",tool_name:"Bash",tool_input:{command:"cat <<EOF\nrm x\nEOF\nrm y"}}' | "$tmp/ln/detective-guard.sh"); [ -n "$out" ] || { echo 'FAIL: symlinked hook must find lib and deny'; fail=1; }
: >"$GUARD_DENY_FILE"
t deny 'rm SECRETTOKEN'; chk read-only SECRETTOKEN
f deny Write /etc/SECRETTOKEN; chk read-only SECRETTOKEN
t ok 'ls SECRETTOKEN'; chk none x
out=$(jq -n '{session_id:"sess-1",tool_name:"Bash",tool_input:{command:"rm x"}}' | env -u HOME -u GUARD_DENY_FILE DETECTIVE_NOTES_DIR="$tmp/notes" "$g"); rc=$?; { [ $rc -eq 0 ] && [ -n "$out" ]; } || { echo "FAIL: no HOME must still deny (rc=$rc)"; fail=1; }
[ $fail -eq 0 ] && echo "detective-guard-test: OK"; exit $fail
