#!/usr/bin/env bash
# Self-test for free-port.sh. The "not yours" branch needs another user: not tested.
set -u
d=$(dirname "$(readlink -f "$0")"); fail=0
chk() { [ "$1" = "$2" ] || { echo "FAIL: $3 (got '$1', want '$2')"; fail=1; }; }
command -v ss >/dev/null && command -v python3 >/dev/null || { echo "free-port-test: SKIP (ss or python3 missing)"; exit 0; }
t=$(mktemp -d); pid=
trap '[ -n "$pid" ] && kill "$pid" 2>/dev/null; rm -rf "$t"' EXIT

"$d/free-port.sh" abc >/dev/null 2>&1; chk $? 2 "non-numeric port exits 2"
"$d/free-port.sh" >/dev/null 2>&1; chk $? 2 "missing port exits 2"

# a free port chosen by the OS, released before use
port=$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])')
out=$("$d/free-port.sh" "$port"); chk $? 0 "free port exits 0"
chk "$out" "port $port already free" "free port message"

python3 -c '
import socket,time
s=socket.socket(); s.bind(("127.0.0.1",0)); s.listen(1); print("ready",s.getsockname()[1],flush=True); time.sleep(60)' >"$t/ready" &
pid=$!
for _ in $(seq 50); do grep -q ready "$t/ready" && break; sleep 0.1; done
port=$(cut -d' ' -f2 "$t/ready")
out=$("$d/free-port.sh" "$port"); chk $? 0 "held port freed, exit 0"
case $out in "port $port freed"*) ;; *) echo "FAIL: freed message (got '$out')"; fail=1 ;; esac
[ -z "$(ss -ltnH "sport = :$port")" ] || { echo "FAIL: port still listening"; fail=1; }
wait "$pid" 2>/dev/null
pid=
[ $fail -eq 0 ] && echo "free-port-test: OK"; exit $fail
