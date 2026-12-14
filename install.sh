#!/bin/bash
# Links this repo's setup into ~/.claude (the repo is the source of truth).
#   install.sh            link every managed path (real files are moved to a backup first)
#   install.sh --check    report what is linked, missing or drifted; exit 1 on any problem
#   install.sh settings pull|push|diff
#                         settings.json is copied, not linked: Claude Code rewrites it in place
#                         (/config, plugins), which would replace a link with a plain file.
# CLAUDE_DIR overrides ~/.claude (used by install-test.sh).
set -euo pipefail
REPO=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
SRC=$REPO/claude
DST=${CLAUDE_DIR:-$HOME/.claude}

managed() { # paths relative to claude/, one per line
  echo CLAUDE.md
  echo agents
  echo scripts
  for f in "$SRC"/hooks/*; do echo "hooks/${f##*/}"; done
  for d in "$SRC"/skills/*/; do d=${d%/}; echo "skills/${d##*/}"; done
}

check() {
  local bad=0 p
  while read -r p; do
    if [ -L "$DST/$p" ] && [ "$(readlink -f "$DST/$p")" = "$(readlink -f "$SRC/$p")" ]; then
      echo "ok       $p"
    elif [ -e "$DST/$p" ]; then
      echo "NOT LINK $p"; bad=1
    else
      echo "MISSING  $p"; bad=1
    fi
  done < <(managed)
  if ! cmp -s "$SRC/settings.json" "$DST/settings.json"; then
    echo "DRIFT    settings.json (install.sh settings diff)"; bad=1
  else
    echo "ok       settings.json (copy)"
  fi
  return $bad
}

link_all() {
  local stamp backup p
  stamp=$(date +%Y%m%d-%H%M%S)
  backup=$DST/backups/pre-claude-setup-$stamp
  # refuse first, change nothing: a live file that differs from the repo holds edits the repo lacks
  while read -r p; do
    [ -e "$DST/$p" ] && [ ! -L "$DST/$p" ] || continue
    if ! diff -rq -x __pycache__ "$DST/$p" "$SRC/$p" >/dev/null; then
      echo "refusing: $DST/$p differs from the repo; copy the change into $SRC/$p first" >&2
      diff -rq -x __pycache__ "$DST/$p" "$SRC/$p" >&2 || true
      exit 1
    fi
  done < <(managed)
  while read -r p; do
    if [ -L "$DST/$p" ] && [ "$(readlink -f "$DST/$p")" = "$(readlink -f "$SRC/$p")" ]; then continue; fi
    mkdir -p "$(dirname "$DST/$p")"
    if [ -e "$DST/$p" ] || [ -L "$DST/$p" ]; then
      mkdir -p "$backup/$(dirname "$p")"
      mv "$DST/$p" "$backup/$p"
    fi
    ln -s "$SRC/$p" "$DST/$p"
    echo "linked   $p"
  done < <(managed)
  [ -d "$backup" ] && echo "originals moved to $backup"
  [ -e "$DST/settings.json" ] || cp "$SRC/settings.json" "$DST/settings.json"
  check
}

settings() {
  case ${1:-} in
    diff) diff -u "$SRC/settings.json" "$DST/settings.json" ;;
    pull) cp "$DST/settings.json" "$SRC/settings.json"; echo "repo settings.json updated from $DST" ;;
    push) cp "$DST/settings.json" "$DST/settings.json.bak"; cp "$SRC/settings.json" "$DST/settings.json"
          echo "live settings.json replaced (previous: settings.json.bak)" ;;
    *) echo "usage: install.sh settings pull|push|diff" >&2; exit 2 ;;
  esac
}

case ${1:-} in
  "") link_all ;;
  --check) check ;;
  settings) settings "${2:-}" ;;
  *) echo "usage: install.sh [--check | settings pull|push|diff]" >&2; exit 2 ;;
esac
