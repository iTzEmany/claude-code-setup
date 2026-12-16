#!/bin/bash
# Self-test for install.sh in a fake ~/.claude.
set -uo pipefail
REPO=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d "${TMPDIR:-/tmp}/install-test.XXXXXX"); trap 'rm -rf "$T"' EXIT
export CLAUDE_DIR=$T/claude SYSTEMD_USER_DIR=$T/units # never the real ~/.config
fail=0; ok() { echo "ok - $1"; }; ko() { echo "FAIL - $1"; fail=1; }

# fresh dir: everything linked, settings copied
mkdir -p "$CLAUDE_DIR"
"$REPO/install.sh" >/dev/null && ok "fresh install" || ko "fresh install"
[ -L "$CLAUDE_DIR/CLAUDE.md" ] && [ -L "$CLAUDE_DIR/skills/pilot" ] && [ -L "$CLAUDE_DIR/scripts" ] && ok "links created" || ko "links created"
"$REPO/install.sh" --check >/dev/null && ok "check clean" || ko "check clean"
"$REPO/install.sh" >/dev/null && ok "idempotent" || ko "idempotent"

# an identical real file is moved to a backup and linked
rm "$CLAUDE_DIR/CLAUDE.md"; cp "$REPO/claude/CLAUDE.md" "$CLAUDE_DIR/CLAUDE.md"
"$REPO/install.sh" >/dev/null && [ -L "$CLAUDE_DIR/CLAUDE.md" ] && ls "$CLAUDE_DIR"/backups/pre-claude-setup-*/CLAUDE.md >/dev/null 2>&1 \
  && ok "identical file backed up and linked" || ko "identical file backed up and linked"

# a differing real file blocks the install and changes nothing
rm "$CLAUDE_DIR/CLAUDE.md"; echo "local edit" > "$CLAUDE_DIR/CLAUDE.md"
if "$REPO/install.sh" >/dev/null 2>&1; then ko "differing file refused"; else ok "differing file refused"; fi
[ "$(cat "$CLAUDE_DIR/CLAUDE.md")" = "local edit" ] && ok "differing file untouched" || ko "differing file untouched"
"$REPO/install.sh" --check >/dev/null && ko "check flags NOT LINK" || ok "check flags NOT LINK"

# settings drift is reported
rm "$CLAUDE_DIR/CLAUDE.md"; "$REPO/install.sh" >/dev/null
echo '{}' > "$CLAUDE_DIR/settings.json"
out=$("$REPO/install.sh" --check); grep -q DRIFT <<<"$out" && ok "settings drift reported" || ko "settings drift reported"

# settings pull/push: diff shown, dated backups, last 5 kept (copy of install.sh in a fake repo)
S=$T/s; mkdir -p "$S/claude"; cp "$REPO/install.sh" "$S/"; I=$S/install.sh
D=$T/live; mkdir -p "$D"; export CLAUDE_DIR=$D
echo '{"a":1}' > "$D/settings.json"; echo '{"a":2}' > "$S/claude/settings.json"
out=$("$I" settings pull); grep -q '^-{"a":2}' <<<"$out" && grep -q '^+{"a":1}' <<<"$out" && ok "pull prints diff" || ko "pull prints diff"
out=$("$I" settings pull); grep -q "already matches" <<<"$out" && ok "pull identical" || ko "pull identical"
echo '{"a":3}' > "$S/claude/settings.json"; echo legacy > "$D/settings.json.bak"
export INSTALL_NOW="2026-01-01 10:00:00" # fixed clock: same-second pushes
"$I" settings push >/dev/null
"$I" settings push >/dev/null # identical now: no backup
[ "$(ls "$D"/settings.json.bak.* | wc -l)" = 1 ] && ok "identical push: no backup" || ko "identical push: no backup"
echo '{"a":4}' > "$S/claude/settings.json"; "$I" settings push >/dev/null
[ "$(ls "$D"/settings.json.bak.* | wc -l)" = 2 ] && grep -qx '{"a":3}' "$D/settings.json.bak.20260101-100000-1" \
  && grep -qx '{"a":1}' "$D/settings.json.bak.20260101-100000" && ok "same-second pushes keep both" || ko "same-second pushes keep both"
for i in 1 2 3 4 5 6 7; do echo "{\"b\":$i}" > "$S/claude/settings.json"; INSTALL_NOW="2026-01-02 10:00:0$i" "$I" settings push >/dev/null; done
[ "$(ls "$D"/settings.json.bak.* | wc -l)" = 5 ] && [ "$(cat "$D/settings.json.bak")" = legacy ] && ok "5 dated backups kept, legacy untouched" || ko "5 dated backups kept"

# many same-second pushes: the newest backup survives, exactly 5 kept
rm -f "$D"/settings.json.bak.*
for i in $(seq 1 14); do echo "{\"c\":$i}" > "$S/claude/settings.json"; last=$("$I" settings push | sed -n 's/.*previous: //p'); done
[ -e "${last%)}" ] && [ "$(ls "$D"/settings.json.bak.* | wc -l)" = 5 ] && [ ! -e "$D/settings.json.bak.20260101-100000" ] && ok "same-second prune keeps newest" || ko "same-second prune keeps newest"

# portable settings (R-50/R-54): no absolute home path, hooks resolve, status line guarded
! grep -q '/home/' "$REPO/claude/settings.json" && ok "settings has no /home/" || ko "settings has no /home/"
H=$T/home; mkdir -p "$H"; CLAUDE_DIR=$H/.claude "$REPO/install.sh" >/dev/null
bad=0
while IFS= read -r c; do
  case $c in *telegram-mirror.py*) continue;; esac # external repo (telegram-router), not linked by install.sh
  w=$(HOME=$H sh -c 'set -- $1; eval echo "$1"' _ "$c")
  [ -x "$w" ] || { echo "unresolved hook: $c"; bad=1; }
done < <(jq -r '.hooks[][].hooks[].command' "$REPO/claude/settings.json")
[ $bad = 0 ] && ok "hook commands resolve" || ko "hook commands resolve"
out=$(HOME=$H sh -c "$(jq -r .statusLine.command "$REPO/claude/settings.json")" </dev/null); rc=$?
[ -z "$out" ] && [ $rc = 0 ] && ok "statusline silent without script" || ko "statusline silent without script"

# R-54: a new hook file not yet linked is flagged by --check
R=$T/r; mkdir -p "$R"; cp -r "$REPO/install.sh" "$REPO/claude" "$R/"
HH=$T/hh; mkdir -p "$HH"; CLAUDE_DIR=$HH "$R/install.sh" >/dev/null
echo '#!/bin/sh' > "$R/claude/hooks/new-guard.sh"
out=$(CLAUDE_DIR=$HH "$R/install.sh" --check); rc=$?
[ $rc = 1 ] && grep -q 'new-guard.sh' <<<"$out" && ok "check flags unlinked new hook" || ko "check flags unlinked new hook"

# hook wiring: exact command strings (telegram-mirror x6: Stop, PostToolUse, UserPromptSubmit, AskUserQuestion, SubagentStart, SubagentStop, args kept)
got=$(jq -r '.hooks[][].hooks[].command' "$REPO/claude/settings.json")
[ "$(grep -cx '\$HOME/.claude/hooks/telegram-mirror.py' <<<"$got")" = 6 ] \
  && grep -qx '\$HOME/.claude/scripts/context.sh post' <<<"$got" && grep -qx '\$HOME/.claude/scripts/context.sh start' <<<"$got" \
  && grep -qx '\$HOME/.claude/scripts/context.sh precompact' <<<"$got" && grep -qx '\$HOME/.claude/scripts/context.sh end' <<<"$got" \
  && ok "hook commands exact" || ko "hook commands exact"

# statusLine: exec keeps stdin
# the path comes from settings.json, which the public export rewrites
SL=$H/$(jq -r .statusLine.command "$REPO/claude/settings.json" | sed -n 's|.*\$HOME/\([^"]*\)/tgrouter-statusline\.py.*|\1|p'); mkdir -p "$SL"
printf '#!/bin/sh\ncat\n' > "$SL/tgrouter-statusline.py"; chmod +x "$SL/tgrouter-statusline.py"
out=$(echo '{"x":1}' | HOME=$H sh -c "$(jq -r .statusLine.command "$REPO/claude/settings.json")")
[ "$out" = '{"x":1}' ] && ok "statusline gets stdin" || ko "statusline gets stdin"

# R-49: jq missing is a --check problem (PATH without jq), --quiet prints problem names only
NJ=$T/nojq; mkdir "$NJ"
for x in bash env dirname readlink cmp cat; do ln -s "$(command -v $x)" "$NJ/$x"; done
out=$(PATH=$NJ "$REPO/install.sh" --check); rc=$?
[ $rc = 1 ] && grep -q 'MISSING  jq' <<<"$out" && ok "check names missing jq" || ko "check names missing jq"
export CLAUDE_DIR=$T/claude2; mkdir -p "$CLAUDE_DIR"; "$REPO/install.sh" >/dev/null
[ -z "$("$REPO/install.sh" --check --quiet)" ] && ok "quiet healthy: no output" || ko "quiet healthy: no output"
rm "$CLAUDE_DIR/agents"; echo '{}' >"$CLAUDE_DIR/settings.json"
out=$("$REPO/install.sh" --check --quiet); rc=$?
[ $rc = 1 ] && [ "$out" = "$(printf 'missing agents\nsettings')" ] && ok "quiet lists problems only" || ko "quiet lists problems only"

# R-44: timer units linked next to the managed paths, systemctl optional
export CLAUDE_DIR=$T/claude3; mkdir -p "$CLAUDE_DIR"; rm -rf "$T/units"
NS=$T/nosys; mkdir "$NS"; for x in bash env dirname readlink cmp cat date mkdir ln mv diff jq cp; do ln -s "$(command -v $x)" "$NS/$x"; done
PATH=$NS "$REPO/install.sh" >/dev/null; rc=$?
[ $rc = 0 ] && [ -L "$T/units/claude-evals.timer" ] && [ -L "$T/units/claude-evals.service" ] && ok "units linked, no systemctl: no error" || ko "units linked, no systemctl: no error"
"$REPO/install.sh" --check >/dev/null && ok "check clean with units" || ko "check clean with units"
rm "$T/units/claude-evals.timer"; out=$("$REPO/install.sh" --check --quiet)
grep -qx 'missing systemd/claude-evals.timer' <<<"$out" && ok "check names missing unit link" || ko "check names missing unit link"
FS=$T/fakesys; mkdir "$FS"; printf '#!/bin/sh\necho "$@" >> "%s/calls"\n' "$T" >"$FS/systemctl"; chmod +x "$FS/systemctl"
SYSTEMCTL=$FS/systemctl "$REPO/install.sh" >/dev/null
grep -qx -- '--user daemon-reload' "$T/calls" && grep -qx -- '--user enable --now claude-evals.timer' "$T/calls" && ok "systemctl reload and enable" || ko "systemctl reload and enable"
rm "$T/calls"; SYSTEMCTL=$FS/systemctl "$REPO/install.sh" >/dev/null
grep -qx -- '--user daemon-reload' "$T/calls" && ! grep -q enable "$T/calls" && ok "re-install: daemon-reload, timer not re-enabled (user disable survives)" || ko "re-install: daemon-reload, timer not re-enabled"

exit $fail
