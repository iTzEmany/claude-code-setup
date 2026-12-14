#!/bin/bash
# Self-test for install.sh in a fake ~/.claude.
set -uo pipefail
REPO=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d "${TMPDIR:-/tmp}/install-test.XXXXXX"); trap 'rm -rf "$T"' EXIT
export CLAUDE_DIR=$T/claude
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

exit $fail
