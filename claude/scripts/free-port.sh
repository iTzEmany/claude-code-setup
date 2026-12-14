#!/usr/bin/env bash
# Free a TCP port: kill the listening process (TERM, then KILL after 5 s). Only your own processes.
# Usage: free-port.sh <port>
set -uo pipefail
port=${1:-}
[[ $port =~ ^[0-9]+$ ]] || { echo "usage: free-port.sh <port>" >&2; exit 2; }
listening() { ss -ltnpH "sport = :$port" 2>/dev/null; }
pids=$(listening | grep -o 'pid=[0-9]*' | cut -d= -f2 | sort -u)
[ -n "$pids" ] || { echo "port $port already free"; exit 0; }
for p in $pids; do
  [ "$(stat -c %u "/proc/$p" 2>/dev/null)" = "$(id -u)" ] || { echo "free-port: pid $p is not yours, not killing" >&2; exit 1; }
done
kill $pids 2>/dev/null
for _ in $(seq 50); do [ -z "$(listening)" ] && break; sleep 0.1; done
[ -n "$(listening)" ] && { kill -KILL $pids 2>/dev/null; sleep 0.5; }
[ -z "$(listening)" ] && echo "port $port freed (pid $pids)" || { echo "free-port: port $port still in use" >&2; exit 1; }
