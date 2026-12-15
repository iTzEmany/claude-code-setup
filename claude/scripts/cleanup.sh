#!/usr/bin/env bash
# Targeted disk cleanup with guard rails: deletes only the given paths, and only when that is safe.
#
# Usage:
#   cleanup.sh measure [path...]   free space and size of paths (default: the heaviest git-ignored things in the repo)
#   cleanup.sh via <path>...       delete the paths and print the space freed
#   cleanup.sh rust [days]         in target/ dirs of the repo and worktrees remove artifacts unused for N days (default 7)
#   cleanup.sh ram [--stop]        list (with --stop: SIGTERM) dev leftovers holding RAM: build daemons, test runners,
#                                  virtual screens, headless browsers, dev servers, emulators. Only ORPHANS (whoever started
#                                  them has exited) that used no CPU in a 2 s sample; Gradle/Kotlin daemons also only while no
#                                  heavy job (watch.sh --heavy) and no Gradle client runs. Never SIGKILL, never other processes.
#
# A path is SKIPPED (with the reason) if:
#   - it is not inside the repo or one of its worktrees, the pilot state dir, /tmp/claude-<uid>/, a top-level /tmp/<name>
#     owned by you and modified < 24 h ago, or a cache listed in CLEANUP_EXTRA (":"-separated, e.g. ~/.gradle/caches/build-cache-1);
#   - it is the repo root, a .git dir or the home;
#   - it is listed in "$(pilot_dir)/.keep" (one path per line: deliverables, gate scripts);
#   - it contains git-tracked files, or secrets (.env*, *.pem, *.key, id_rsa*, id_ed25519*, *.jks, *.keystore,
#     key.properties, credentials*), except inside */site-packages/*, */certifi/*, cacert.pem; or a nested git repo.
#     Under /tmp/claude-<uid>/ (Claude's temp dir, outside the repo) clones, nested repos and fake secrets are accepted.
#   A linked git worktree (sibling worktree of a breaker, etc.) is removed with `git worktree remove --force` + `prune`
#   (never the main worktree or the one you are in); refused if it has uncommitted or untracked
#   non-ignored files, a HEAD commit on no branch/tag/remote, or secrets (ignored build output is deleted with it). In the scratch
#   dir a target holding the current repo, a worktree of it or a dirty repo is refused.
# Never git clean: it would also delete .env, models and ignored data.
set -uo pipefail

die() {
  echo "cleanup: $*" >&2
  exit 1
}
. "$(dirname "$(readlink -f "$0")")/lib.sh" || die "lib.sh missing"

root=$(git rev-parse --show-toplevel 2>/dev/null) || root=''
allowed=() wtl=()
if [ -n "$root" ]; then
  while IFS= read -r w; do allowed+=("$(readlink -f "$w")") wtl+=("$(readlink -f "$w")"); done < <(git worktree list --porcelain | sed -n 's/^worktree //p')
fi
state=$(pilot_dir "$PWD") || { echo "cleanup: no HOME" >&2; exit 1; }
allowed+=("$(readlink -f "$state" 2>/dev/null || echo "$state")" "/tmp/claude-$(id -u)")
IFS=: read -ra extra <<<"${CLEANUP_EXTRA:-}"
for e in "${extra[@]}"; do [ -n "$e" ] && allowed+=("$(readlink -f "${e/#\~/$HOME}")"); done

keep=()
if [ -f "$state/.keep" ]; then
  while IFS= read -r k; do [ -n "$k" ] && keep+=("$(readlink -f "${k/#\~/$HOME}" 2>/dev/null || echo "$k")"); done <"$state/.keep"
fi

human() { numfmt --to=iec --suffix=B "$1" 2>/dev/null || echo "${1}B"; }
disk() { df -h --output=pcent,avail "${root:-.}" | tail -1 | awk '{print $1 " used, " $2 " free"}'; }

linked_wt() { # is $1 the top of a LINKED git worktree (never the main one)? prints its main repo
  local p=$1 gd cd
  [ -d "$p" ] && [ ! -L "$p" ] || return 1
  [ "$(git -C "$p" rev-parse --show-toplevel 2>/dev/null)" = "$(readlink -f -- "$p")" ] || return 1
  gd=$(git -C "$p" rev-parse --path-format=absolute --git-dir 2>/dev/null) || return 1
  cd=$(git -C "$p" rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
  [ "$gd" != "$cd" ] && dirname "$cd"
}

secret_in() {
  find "$1" -maxdepth 8 \( -name '.env*' -o -name '*.pem' -o -name '*.key' -o -name 'id_rsa*' -o -name 'id_ed25519*' \
    -o -name '*.jks' -o -name '*.keystore' -o -name 'key.properties' -o -name 'credentials*' \) \
    -not -path '*/site-packages/*' -not -path '*/certifi/*' -not -name 'cacert.pem' -print -quit 2>/dev/null
}

why_not() { # print the reason if the path cannot be deleted
  local p=$1 phys a k ok=0
  [ -e "$p" ] || [ -L "$p" ] || {
    echo "does not exist"
    return
  }
  case $(basename -- "$p") in
  . | ..) phys=$(readlink -f -- "$p") ;;
  *) phys=$(readlink -f -- "$(dirname -- "$p")")/$(basename -- "$p") ;; # a link is deleted as a link, not followed
  esac
  case $phys in / | "$HOME" | "$HOME/" | */.git | */.git/*) echo "protected path"; return ;; esac
  for k in "${keep[@]}"; do
    { [ "$phys" = "$k" ] || [[ $k == "$phys"/* ]] || [[ $phys == "$k"/* ]]; } && {
      echo "listed in .keep ($k)"
      return
    }
  done
  local wt=0
  linked_wt "$p" >/dev/null && wt=1
  for a in "${allowed[@]}"; do
    [ "$wt" -eq 1 ] && [ "$phys" = "$a" ] && [ "$phys" != "$(readlink -f -- "${root:-/nonexistent}")" ] && { ok=1; continue; }
    [ "$phys" = "$a" ] && {
      echo "is a root (repo, worktree or state dir)"
      return
    }
    case $phys in "$a"/*) ok=1 ;; esac
  done
  # top-level /tmp/<name>, owned by the user, modified < 24 h ago
  if [ "$ok" -eq 0 ] && [[ $phys =~ ^/tmp/[^/]+(/.*)?$ ]]; then
    local top=/tmp/$(cut -d/ -f3 <<<"$phys")
    case $(basename "$top") in tmux-* | ssh-* | systemd-* | .X* | pulse-* | gnome-* | dbus-*) echo "system temp entry"; return ;; esac
    [ -n "$(find "$top" -type s -print -quit 2>/dev/null)" ] && { echo "contains a socket"; return; }
    [ -O "$top" ] && [ -n "$(find "$top" -maxdepth 0 -mmin -1440 2>/dev/null)" ] && ok=1
  fi
  [ "$ok" -eq 1 ] || {
    echo "outside the project and the allowed caches"
    return
  }
  if [ "$wt" -eq 1 ]; then # removed with git worktree remove: refuse whatever would be lost (ignored build output is fine)
    local ap; ap=$(readlink -f -- "$p")
    [ -n "$(git -C "$ap" status --porcelain 2>/dev/null | head -1)" ] && { echo "linked worktree with uncommitted or untracked (not ignored) files"; return; }
    [ -z "$(git -C "$ap" for-each-ref --contains HEAD refs/heads refs/remotes refs/tags 2>/dev/null | head -1)" ] && { echo "linked worktree whose HEAD commit is on no branch, tag or remote ref"; return; }
    # tracked files survive in git; only ignored ones are lost, so only those are checked for secrets
    s=$(git -C "$ap" ls-files --others --ignored --exclude-standard --directory 2>/dev/null | grep -E '(^|/)(\.env[^/]*|[^/]*\.(pem|key|jks|keystore)|id_rsa[^/]*|id_ed25519[^/]*|key\.properties|credentials[^/]*)/?$' | head -1)
    [ -n "$s" ] && echo "contains a possible secret (ignored, not in git): $s"
    return
  fi
  # Claude's own temp dir holds throwaway test data: untracked fake secrets and nested repos with nothing tracked are fine
  local zone=0
  [[ $phys == "/tmp/claude-$(id -u)"/* ]] && { [ -z "$root" ] || [[ $phys != "$(readlink -f "$root")"/* ]]; } && zone=1
  if [ -d "$p" ] && [ ! -L "$p" ] && [ $zone -eq 1 ]; then
    # scratch dir: clones (tracked files, nested .git) are throwaway copies, unless they hold the current repo, a worktree or unsaved work
    local w g2 rr; rr=$(readlink -f -- "${root:-/nonexistent}")
    for w in "$rr" "${wtl[@]}"; do
      { [ "$w" = "$phys" ] || [[ $w == "$phys"/* ]]; } && { echo "contains the current repo or one of its worktrees: $w"; return; }
    done
    while IFS= read -r g2; do
      [ -n "$(git -C "$(dirname -- "$g2")" status --porcelain 2>/dev/null | head -1)" ] && { echo "contains a repo with uncommitted or untracked work: ${g2#"$p"/}"; return; }
    done < <(find "$p" -maxdepth 4 -name .git 2>/dev/null)
  elif [ -d "$p" ] && [ ! -L "$p" ]; then
    [ -n "$(git -C "$p" ls-files 2>/dev/null | head -1)" ] && {
      echo "contains git-tracked files"
      return
    }
  else
    git -C "$(dirname -- "$p")" ls-files --error-unmatch -- "$(basename -- "$p")" >/dev/null 2>&1 && {
      echo "is tracked by git"
      return
    }
  fi
  local s g
  if [ -d "$p" ] && [ $zone -eq 0 ]; then # a nested repo (submodule, vendored clone) that is not the one being cleaned
    while IFS= read -r g; do
      [ "$(readlink -f -- "$(dirname -- "$g")")" = "$(readlink -f -- "${root:-/nonexistent}")" ] && continue
      [ $zone -eq 1 ] && [ -z "$(git -C "$(dirname -- "$g")" ls-files 2>/dev/null | head -1)" ] && continue
      [ $zone -eq 1 ] && echo "contains a nested git repo with tracked files: ${g#"$p"/}" || echo "contains a nested git repo: ${g#"$p"/}"
      return
    done < <(find "$p" -maxdepth 4 -name .git 2>/dev/null)
  fi
  [ $zone -eq 1 ] && return # nothing in it is tracked (checked above), so its secrets are fakes
  s=$(secret_in "$p")
  [ -n "$s" ] && echo "contains a possible secret: ${s#"$p"/}"
}

cmd=${1:-measure}
shift || true
case $cmd in
measure)
  echo "disk: $(disk)"
  if [ $# -gt 0 ]; then
    du -sh -- "$@" 2>/dev/null | sort -rh
  elif [ -n "$root" ]; then
    echo "heaviest git-ignored things in $root:"
    git -C "$root" status --ignored --porcelain=v1 2>/dev/null | sed -n 's/^!! //p' | while IFS= read -r r; do
      du -sh -- "$root/$r" 2>/dev/null
    done | sort -rh | head -n 12
  fi
  ;;
via)
  [ $# -gt 0 ] || die "which paths? cleanup.sh via <path>..."
  before=$(df --output=avail -B1 "${root:-.}" | tail -1)
  tot=0
  for p in "$@"; do
    while [ "${p%/}" != "$p" ] && [ -n "${p%/}" ]; do p=${p%/}; done # "link/" would follow the symlink
    no=$(why_not "$p")
    if [ -n "$no" ]; then
      echo "skipped $p: $no"
      continue
    fi
    sz=$(du -sb -- "$p" 2>/dev/null | cut -f1)
    if mr=$(linked_wt "$p"); then
      git -C "$mr" worktree remove --force "$(readlink -f -- "$p")" && rm -rf --one-file-system -- "$p"
      git -C "$mr" worktree prune # plain prune: also drops other stale entries (e.g. an unmounted drive), accepted
    else rm -rf --one-file-system -- "$p"; fi
    if [ ! -e "$p" ]; then
      tot=$((tot + ${sz:-0}))
      echo "removed $p ($(human "${sz:-0}"))"
    else
      echo "failed: $p"
    fi
  done
  after=$(df --output=avail -B1 "${root:-.}" | tail -1)
  echo "freed $(human "$tot") (free space: $(human "$before") -> $(human "$after")); disk: $(disk)"
  ;;
rust)
  days=${1:-7}
  [[ $days =~ ^[1-9][0-9]*$ ]] || die "days >= 1 (0 would also delete the build just made)"
  command -v cargo-sweep >/dev/null || die "cargo-sweep missing: cargo install cargo-sweep --locked"
  pgrep -x 'cargo|rustc' >/dev/null && die "a Rust build is running (cargo/rustc): retry when it ends"
  [ -n "$root" ] || die "not in a git repo"
  before=$(df --output=avail -B1 "$root" | tail -1)
  for w in "${allowed[@]}"; do # repo and worktrees (the other entries have no Cargo projects)
    [ -d "$w" ] && [ "$w" != "/tmp/claude-$(id -u)" ] && cargo sweep --recursive --time "$days" "$w" 2>&1 | grep -E 'Cleaned|Would clean|ERROR' | grep -v 'nothing'
  done
  after=$(df --output=avail -B1 "$root" | tail -1)
  echo "Rust artifacts unused for $days days: freed $(human $((after - before))); disk: $(disk)"
  ;;
ram)
  stop=0
  [ "${1:-}" = --stop ] && stop=1
  pat='GradleDaemon|GradleWorkerMain|KotlinCompileDaemon|kotlin-daemon|flutter_tester|flutter_tools\.snapshot|analysis_server|language-server|frontend_server|Xvfb|--headless|chrome-headless-shell|playwright|vite|webpack|next dev|http\.server|http-server|qemu-system|/emulator/|godot.*--headless'
  pat=${CLEANUP_RAM_PATTERN:-$pat} # tests only
  cpu() { awk '{print $12 + $13}' <(sed 's/.*) //' "/proc/$1/stat" 2>/dev/null) 2>/dev/null; }
  build_busy=''
  for lock in "${XDG_RUNTIME_DIR:-/tmp}/claude-heavy.lock" "${XDG_RUNTIME_DIR:-/tmp}/claude-heavy.2.lock"; do # both slots of watch.sh
    [ -n "$build_busy" ] || flock -n "$lock" true 2>/dev/null || build_busy="a heavy job is running ($(cut -d' ' -f3- "$lock.who" 2>/dev/null | cut -c1-60))"
  done
  client=${CLEANUP_RAM_CLIENT:-'GradleWrapperMain|org\.gradle\.launcher|gradlew'} # tests only
  [ -z "$build_busy" ] && pgrep -u "$(id -u)" -f -- "$client" >/dev/null && build_busy="a Gradle client is running"
  declare -A c0
  cand=()
  while read -r pid ppid; do
    [ "$pid" = "$$" ] && continue
    pc=$(cat "/proc/$ppid/comm" 2>/dev/null)
    [ "$ppid" = 1 ] || [ "$pc" = systemd ] || continue # not an orphan: its starter is alive and owns it
    cand+=("$pid")
    c0[$pid]=$(cpu "$pid")
  done < <(pgrep -u "$(id -u)" -f -- "$pat" | while read -r p; do echo "$p $(ps -o ppid= -p "$p" | tr -d ' ')"; done)
  [ ${#cand[@]} -gt 0 ] && sleep 2
  tot=0 n=0 killed=()
  for pid in "${cand[@]}"; do
    [ -d "/proc/$pid" ] || continue
    args=$(tr '\0' ' ' <"/proc/$pid/cmdline" | cut -c1-90)
    rss=$(awk '/^VmRSS/{print $2}' "/proc/$pid/status" 2>/dev/null)
    if [ "$(cpu "$pid")" != "${c0[$pid]}" ]; then echo "busy, left alone: $pid $args"; continue; fi
    if [[ $args =~ GradleDaemon|GradleWorkerMain|KotlinCompileDaemon|kotlin-daemon ]] && [ -n "$build_busy" ]; then
      echo "build daemon left alone ($build_busy): $pid $args"; continue
    fi
    printf '%s %6d MB  %s\n' "$pid" $((${rss:-0} / 1024)) "$args"
    tot=$((tot + ${rss:-0})) n=$((n + 1))
    [ $stop -eq 1 ] && kill -TERM "$pid" 2>/dev/null && killed+=("$pid")
  done
  if [ $stop -eq 1 ] && [ $n -gt 0 ]; then
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      left=0; for k in "${killed[@]}"; do [ -d "/proc/$k" ] && left=1; done
      [ $left -eq 0 ] && break; sleep 1
    done
    echo "stopped $n idle orphan(s), about $((tot / 1024)) MB; RAM available now: $(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo) MB"
  else
    echo "$n idle orphan(s), about $((tot / 1024)) MB$([ $n -gt 0 ] && echo ': cleanup.sh ram --stop to free them')"
  fi
  ;;
*) sed -n '2,20p' "$0" >&2 && exit 2 ;;
esac
