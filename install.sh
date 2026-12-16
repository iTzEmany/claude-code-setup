#!/bin/bash
# Links this repo's setup into ~/.claude (the repo is the source of truth).
#   install.sh            link every managed path (real files are moved to a backup first)
#   install.sh --check    report what is linked, missing or drifted (jq missing too); exit 1 on any problem
#   install.sh --check --quiet
#                         print only the problems, one per line (`missing <path>`, `notlink <path>` (real file), `settings`, `jq`); used by
#                         claude/scripts/health.sh; exit 1 on any problem
#   install.sh settings pull|push|diff
#                         settings.json is copied, not linked: Claude Code rewrites it in place
#                         (/config, plugins), which would replace a link with a plain file.
# CLAUDE_DIR overrides ~/.claude (used by install-test.sh).
set -euo pipefail
REPO=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
SRC=$REPO/claude
DST=${CLAUDE_DIR:-$HOME/.claude}
UNITS=${SYSTEMD_USER_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user}
# systemctl only on a live install (CLAUDE_DIR unset) unless SYSTEMCTL names a command (tests)
SYSTEMCTL=${SYSTEMCTL-$([ -z "${CLAUDE_DIR:-}" ] && echo systemctl || true)}
dst() { case $1 in systemd/*) echo "$UNITS/${1#systemd/}" ;; *) echo "$DST/$1" ;; esac; }

managed() { # paths relative to claude/, one per line
  echo CLAUDE.md
  echo agents
  echo scripts
  for f in "$SRC"/hooks/*; do echo "hooks/${f##*/}"; done
  for f in "$SRC"/systemd/*; do if [ -e "$f" ]; then echo "systemd/${f##*/}"; fi; done
  for d in "$SRC"/skills/*/; do d=${d%/}; echo "skills/${d##*/}"; done
}

check() { # QUIET=1: problems only, machine-readable
  local bad=0 p t
  if ! command -v jq >/dev/null; then
    [ -n "${QUIET:-}" ] && echo "jq" || echo "MISSING  jq (sudo apt install jq)"; bad=1
  fi
  while read -r p; do
    t=$(dst "$p")
    if [ -L "$t" ] && [ "$(readlink -f "$t")" = "$(readlink -f "$SRC/$p")" ]; then
      [ -n "${QUIET:-}" ] || echo "ok       $p"
    elif [ -e "$t" ]; then
      [ -n "${QUIET:-}" ] && echo "notlink $p" || echo "NOT LINK $p"; bad=1
    else
      [ -n "${QUIET:-}" ] && echo "missing $p" || echo "MISSING  $p"; bad=1
    fi
  done < <(managed)
  if ! cmp -s "$SRC/settings.json" "$DST/settings.json"; then
    [ -n "${QUIET:-}" ] && echo "settings" || echo "DRIFT    settings.json (install.sh settings diff)"; bad=1
  elif [ -z "${QUIET:-}" ]; then
    echo "ok       settings.json (copy)"
  fi
  return $bad
}

link_all() {
  local stamp backup p t new_timer=
  stamp=$(date +%Y%m%d-%H%M%S)
  backup=$DST/backups/pre-claude-setup-$stamp
  # refuse first, change nothing: a live file that differs from the repo holds edits the repo lacks
  while read -r p; do
    t=$(dst "$p")
    [ -e "$t" ] && [ ! -L "$t" ] || continue
    if ! diff -rq -x __pycache__ "$t" "$SRC/$p" >/dev/null; then
      echo "refusing: $t differs from the repo; copy the change into $SRC/$p first" >&2
      diff -rq -x __pycache__ "$t" "$SRC/$p" >&2 || true
      exit 1
    fi
  done < <(managed)
  while read -r p; do
    t=$(dst "$p")
    if [ -L "$t" ] && [ "$(readlink -f "$t")" = "$(readlink -f "$SRC/$p")" ]; then continue; fi
    mkdir -p "$(dirname "$t")"
    if [ -e "$t" ] || [ -L "$t" ]; then
      mkdir -p "$backup/$(dirname "$p")"
      mv "$t" "$backup/$p"
    fi
    ln -s "$SRC/$p" "$t"
    [ "$p" = systemd/claude-evals.timer ] && new_timer=1
    echo "linked   $p"
  done < <(managed)
  [ -d "$backup" ] && echo "originals moved to $backup"
  [ -e "$DST/settings.json" ] || cp "$SRC/settings.json" "$DST/settings.json"
  # weekly behaviour evals timer (R-44): daemon-reload on every install (a pull may have changed a unit; links hide that from systemd);
  # enabled only when its link was just created, so a later `systemctl --user disable` survives; quiet skip without systemd user (CI)
  if [ -n "$SYSTEMCTL" ] && command -v "$SYSTEMCTL" >/dev/null 2>&1; then
    timeout 10 "$SYSTEMCTL" --user daemon-reload >/dev/null 2>&1 || true
    [ -n "$new_timer" ] && { "$SYSTEMCTL" --user enable --now claude-evals.timer >/dev/null 2>&1 || true; }
  fi
  check
}

settings() {
  local L="$DST/settings.json" R="$SRC/settings.json" ts n f old
  case ${1:-} in
    diff) diff -u "$R" "$L" ;;
    pull) if cmp -s "$L" "$R"; then echo "repo settings.json already matches $DST"; return; fi
          diff -u "$R" "$L" || true
          cp "$L" "$R"; echo "repo settings.json updated from $DST" ;;
    push) if cmp -s "$L" "$R"; then echo "live settings.json already matches repo"; return; fi
          diff -u "$L" "$R" || true
          ts=$(date -d "${INSTALL_NOW:-now}" +%Y%m%d-%H%M%S) # INSTALL_NOW: tests inject the time
          # same-second names grow past the highest existing suffix, so pruning never reuses an older slot
          f="$L.bak.$ts"; n=-1
          for old in "$f" "$f"-*; do [ -e "$old" ] || continue; m=${old#"$f"}; m=${m#-}; [ "${m:-0}" -gt "$n" ] && n=${m:-0}; done
          [ "$n" -ge 0 ] && f="$f-$((n + 1))"
          cp "$L" "$f"; cp "$R" "$L"
          # keep the 5 newest dated backups (legacy settings.json.bak is not matched)
          ls -d "$L".bak.[0-9]* 2>/dev/null | sort -rV | tail -n +6 | while read -r old; do rm -f "$old"; done
          echo "live settings.json replaced (previous: $f)" ;;
    *) echo "usage: install.sh settings pull|push|diff" >&2; exit 2 ;;
  esac
}

case ${1:-} in
  "") link_all ;;
  --check) [ "${2:-}" = --quiet ] && QUIET=1; check ;;
  settings) settings "${2:-}" ;;
  *) echo "usage: install.sh [--check [--quiet] | settings pull|push|diff]" >&2; exit 2 ;;
esac
