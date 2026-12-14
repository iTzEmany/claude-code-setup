#!/usr/bin/env bash
# Self-test for isolate.sh.
set -u
d=$(dirname "$(readlink -f "$0")"); fail=0
chk() { [ "$1" = "$2" ] || { echo "FAIL: $3 (got '$1', want '$2')"; fail=1; }; }
real=$(mktemp -d /tmp/claude-$UID/rt.XXXX 2>/dev/null || { mkdir -p /tmp/claude-$UID; mktemp -d /tmp/claude-$UID/rt.XXXX; })
# the real ~/.config must not change; use a unique marker name
m=isolate-test-$$
"$d/isolate.sh" -- bash -c "mkdir -p ~/.config/$m && echo x > ~/.config/$m/f && echo \$XDG_CONFIG_HOME/$m > $real/path"
[ -e "$HOME/.config/$m" ] && { echo "FAIL: real ~/.config touched"; rm -rf "$HOME/.config/$m"; fail=1; }
[ -e "$(cat $real/path)" ] && { echo "FAIL: temp dir not removed"; fail=1; }
"$d/isolate.sh" -- bash -c 'exit 7'; chk $? 7 "exit code"
"$d/isolate.sh" -- true; chk $? 0 "exit 0"
chk "$("$d/isolate.sh" -- bash -c 'echo ${DISPLAY:-none}')" none "DISPLAY unset"
chk "$("$d/isolate.sh" -- bash -c 'echo $PUB_CACHE')" "$HOME/.pub-cache" "PUB_CACHE real"
chk "$(DBUS_SESSION_BUS_ADDRESS=x "$d/isolate.sh" -- bash -c 'echo ${DBUS_SESSION_BUS_ADDRESS:-none}')" none "DBUS unset"
r=$("$d/isolate.sh" -- bash -c 'echo $XDG_RUNTIME_DIR; ls $XDG_RUNTIME_DIR | wc -l')
chk "$(head -1 <<<"$r")" "$(head -1 <<<"$r" | grep -v "^${XDG_RUNTIME_DIR:-/nonexistent}$")" "XDG_RUNTIME_DIR is not the real one"
chk "$(tail -1 <<<"$r")" 0 "fake runtime dir has no wayland-0"
rm -rf "$real"
[ $fail -eq 0 ] && echo "isolate-test: OK"; exit $fail
