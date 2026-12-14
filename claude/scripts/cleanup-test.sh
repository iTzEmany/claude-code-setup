#!/usr/bin/env bash
# Self-test for cleanup.sh (only touches temp dirs it creates).
set -u
d=$(dirname "$(readlink -f "$0")"); fail=0
chk() { [ "$1" = "$2" ] || { echo "FAIL: $3 (got '$1', want '$2')"; fail=1; }; }
mkdir -p "/tmp/claude-$UID"; w=$(mktemp -d "/tmp/claude-$UID/ct.XXXX"); t=$(mktemp -d /tmp/cltest.XXXX)
export PILOT_DIR=$w/state; mkdir -p "$PILOT_DIR"
run() { (cd "$w" && "$d/cleanup.sh" via "$@" 2>&1); }

# trailing slash on a symlink: the link goes, the target stays
mkdir -p "$w/target" && echo x >"$w/target/f" && ln -s "$w/target" "$w/link"
run "$w/link/" >/dev/null
chk "$(cat "$w/target/f" 2>/dev/null)" x "target intact after link/"
[ -L "$w/link" ] && { echo "FAIL: link not removed"; fail=1; }

# plain dir is removed
mkdir -p "$w/plain" && echo x >"$w/plain/f"; run "$w/plain" >/dev/null
[ -e "$w/plain" ] && { echo "FAIL: plain dir not removed"; fail=1; }

# nested git repo and secret are refused in /tmp/<name>, accepted in Claude's temp dir (test fixtures)
mkdir -p "$t/nest/sub/.git" && echo x >"$t/nest/f"
chk "$(run "$t/nest" | grep -c 'nested git repo: sub/.git$')" 1 "nested .git refused"
[ -e "$t/nest/f" ] || { echo "FAIL: nested repo deleted"; fail=1; }
mkdir -p "$t/sec" && echo k >"$t/sec/id_ed25519"
chk "$(run "$t/sec" | grep -c 'possible secret')" 1 "secret refused outside Claude's temp dir"
mkdir -p "$w/fx/repo" && git -C "$w/fx/repo" init -q && echo .env >"$w/fx/repo/.gitignore" && git -C "$w/fx/repo" add .gitignore && git -C "$w/fx/repo" -c user.email=t@t -c user.name=t commit -qm i && echo k >"$w/fx/repo/.env"
run "$w/fx" >/dev/null
[ -e "$w/fx" ] && { echo "FAIL: fixture repo with untracked fake secret not removed from Claude's temp dir"; fail=1; }
mkdir -p "$w/fy/repo" && git -C "$w/fy/repo" init -q && echo k >"$w/fy/repo/.env" && git -C "$w/fy/repo" add .env && git -C "$w/fy/repo" -c user.email=t@t -c user.name=t commit -qm i
run "$w/fy" >/dev/null
[ -e "$w/fy" ] && { echo "FAIL: scratch clone with tracked files not removed from Claude's temp dir"; fail=1; }

# linked worktree: removed via git worktree remove (+prune); main worktree and dirty tracked files are refused
m=$w/main; mkdir -p "$m" && git -C "$m" init -q && git -C "$m" config user.email t@t && git -C "$m" config user.name t
echo a >"$m/f" && git -C "$m" add f && git -C "$m" commit -qm i
echo target >>"$m/.git/info/exclude"; git -C "$m" worktree add -q -b brk "$w/main-brk" && mkdir "$w/main-brk/target" && echo b >"$w/main-brk/target/out"
wrun() { (cd "$m" && "$d/cleanup.sh" via "$@" 2>&1); }
chk "$(wrun "$m" | grep -c 'is a root')" 1 "main worktree refused"
echo dirty >"$w/main-brk/f"
chk "$(wrun "$w/main-brk" | grep -c 'uncommitted or untracked')" 1 "dirty worktree refused"
echo n >"$w/main-brk/newfile.ts"
chk "$(wrun "$w/main-brk" | grep -c 'untracked')" 1 "worktree with a never-added source file refused"
rm "$w/main-brk/newfile.ts"
git -C "$w/main-brk" checkout -q f
git -C "$m" worktree add -q --detach "$w/main-det" && echo z >"$w/main-det/z" && git -C "$w/main-det" add z && git -C "$w/main-det" commit -qm dangling
chk "$(wrun "$w/main-det" | grep -c 'on no branch')" 1 "detached worktree with dangling commit refused"
git -C "$m" worktree remove --force "$w/main-det"
mkdir "$w/main-brk/sub"; echo k >"$w/main-brk/.env.local"
chk "$(wrun "$w/main-brk" | grep -c 'untracked\|possible secret')" 1 "worktree with untracked secret refused"
rm "$w/main-brk/.env.local"
echo .env.ign >>"$m/.git/info/exclude"; echo k >"$w/main-brk/.env.ign"
chk "$(wrun "$w/main-brk" | grep -c 'possible secret (ignored')" 1 "worktree with an ignored secret refused"
rm "$w/main-brk/.env.ign"
# scratch zone: the parent of the cwd repo and a dirty scratch repo are refused
chk "$( (cd "$m" && "$d/cleanup.sh" via "$w" 2>&1) | grep -c 'contains the current repo')" 1 "ancestor of the cwd repo refused"
mkdir -p "$w/zz/r" && git -C "$w/zz/r" init -q && echo s >"$w/zz/r/new"
chk "$(run "$w/zz" | grep -c 'uncommitted or untracked')" 1 "dirty scratch repo refused"
(cd "$m" && "$d/cleanup.sh" via ../main-brk >/dev/null 2>&1) # relative path
[ -e "$w/main-brk" ] && { echo "FAIL: linked worktree not removed"; fail=1; }
chk "$(git -C "$m" worktree list | wc -l)" 1 "worktree pruned"

# /tmp top-level: socket and system-like names are refused; a plain dir is removed
mkdir -p "$t/s"; python3 -c "import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])" "$t/s/sock"
chk "$(run "$t/s" | grep -c 'contains a socket')" 1 "socket refused"
mkdir -p "/tmp/tmux-cltest$$"; chk "$(run "/tmp/tmux-cltest$$" | grep -c 'system temp entry')" 1 "tmux-* refused"
rmdir "/tmp/tmux-cltest$$"
t2=$(mktemp -d /tmp/cltest.XXXX); echo x >"$t2/f"; run "$t2" >/dev/null
[ -e "$t2" ] && { echo "FAIL: plain /tmp subdir not removed"; fail=1; }

rm -rf --one-file-system -- "$w" "$t" "$t2"

# ram: only idle orphans; busy ones, non-orphans and (while a heavy job runs) build daemons are left alone.
# A unique token in the fake names (and a fake Gradle-client pattern, so a real host build cannot spare the daemon) keeps the test away from real processes.
tok=cltok$$; export XDG_RUNTIME_DIR=$(mktemp -d)
setsid -f bash -c "exec -a 'idle-$tok' sleep 60"
setsid -f bash -c "exec -a 'busy-$tok' bash -c 'while :; do :; done'"
setsid -f bash -c "exec -a 'GradleDaemon-$tok' sleep 60"
bash -c "exec -a 'child-$tok' sleep 60" & kid=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [ "$(pgrep -fc -- "-$tok")" -ge 4 ] && break; sleep 0.2; done
ramrun() { CLEANUP_RAM_PATTERN="-$tok" CLEANUP_RAM_CLIENT="client-$tok" "$d/cleanup.sh" ram "$@"; }
flock "$XDG_RUNTIME_DIR/claude-heavy.lock" sleep 15 & lk=$!; sleep 0.3
out=$(ramrun)
chk "$(grep -c "^[0-9]* .*idle-$tok" <<<"$out")" 1 "ram lists the idle orphan"
chk "$(grep -c "busy, left alone.*busy-$tok" <<<"$out")" 1 "ram leaves the busy orphan"
chk "$(grep -c "child-$tok" <<<"$out")" 0 "ram ignores a process whose starter is alive"
chk "$(grep -c "build daemon left alone.*GradleDaemon-$tok" <<<"$out")" 1 "ram spares build daemons during a heavy job"
kill $(pgrep -P "$lk") "$lk"; wait "$lk" 2>/dev/null
flock "$XDG_RUNTIME_DIR/claude-heavy.2.lock" sleep 15 & lk=$!; sleep 0.3
chk "$(ramrun | grep -c "build daemon left alone.*GradleDaemon-$tok")" 1 "ram also honours heavy slot 2"
kill $(pgrep -P "$lk") "$lk"; wait "$lk" 2>/dev/null
ramrun --stop >/dev/null
chk "$(pgrep -fc -- "idle-$tok|GradleDaemon-$tok")" 0 "ram --stop ends idle orphans"
chk "$(pgrep -fc -- "busy-$tok")" 1 "ram --stop spares busy orphans"
for p in $(pgrep -f -- "-$tok"); do kill "$p"; done; wait "$kid" 2>/dev/null
rm -rf --one-file-system -- "$XDG_RUNTIME_DIR"
[ $fail -eq 0 ] && echo "cleanup-test: OK"; exit $fail
