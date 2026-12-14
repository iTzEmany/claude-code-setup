#!/usr/bin/env bash
# Run a command with a throwaway HOME/XDG/TMPDIR and no access to the user's desktop.
# Usage: isolate.sh [--xvfb] -- <command> [args...]
# Toolchain caches stay on their real paths (computed before HOME changes); the temp dir is removed on exit.
set -uo pipefail

xvfb=0
[ "${1:-}" = --xvfb ] && { xvfb=1; shift; }
[ "${1:-}" = -- ] && shift || { echo "usage: isolate.sh [--xvfb] -- <command> [args...]" >&2; exit 2; }
[ $# -gt 0 ] || { echo "isolate: no command" >&2; exit 2; }

real=$HOME
mkdir -p "/tmp/claude-$UID" && tmp=$(mktemp -d "/tmp/claude-$UID/isolate.XXXX") || exit 1
trap 'rm -rf --one-file-system -- "$tmp"' EXIT

export PUB_CACHE=${PUB_CACHE:-$real/.pub-cache}
export GRADLE_USER_HOME=${GRADLE_USER_HOME:-$real/.gradle}
export CARGO_HOME=${CARGO_HOME:-$real/.cargo}
export RUSTUP_HOME=${RUSTUP_HOME:-$real/.rustup}
export npm_config_cache=${npm_config_cache:-$real/.npm}
export ANDROID_HOME=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$real/Android/Sdk}}
export ANDROID_SDK_ROOT=$ANDROID_HOME
export PLAYWRIGHT_BROWSERS_PATH=${PLAYWRIGHT_BROWSERS_PATH:-$real/.cache/ms-playwright}
# XDG_CACHE_HOME deliberately stays real (shared caches).
# shortcut: Godot export templates not linked (they live in ~/.local/share/godot, now under the fake HOME); symlink them if a test needs export.

export HOME=$tmp XDG_CONFIG_HOME=$tmp/.config XDG_DATA_HOME=$tmp/.local/share XDG_STATE_HOME=$tmp/.local/state TMPDIR=$tmp
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$tmp/run"
chmod 700 "$tmp/run"
export XDG_RUNTIME_DIR=$tmp/run GSETTINGS_BACKEND=memory # no real wayland/pipewire/dbus sockets

run=(env -u WAYLAND_DISPLAY -u DISPLAY -u DBUS_SESSION_BUS_ADDRESS)
[ $xvfb -eq 1 ] && run+=(xvfb-run -a)
"${run[@]}" "$@"
exit $?
