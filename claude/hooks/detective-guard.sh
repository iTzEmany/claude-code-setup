#!/usr/bin/env bash
# PreToolUse hook (matchers Bash, Edit|Write|NotebookEdit): while ~/.claude/scripts/detective-mode.sh is on for this session
# (marker $DETECTIVE_MARK_DIR/<session_id>, refreshed on every judged call so DETECTIVE_MAX_AGE_MIN (default 120) is an idle timeout; ignored when stale or dated in the future), deny what changes state:
# Edit/Write/NotebookEdit outside $DETECTIVE_NOTES_DIR (default ~/.claude/detective); Bash segments whose command word (after wrappers such as env, nohup,
# time, nice, xargs, timeout, setsid, stdbuf, ionice, watch.sh .. --, command, builtin, if/while) is rm mv cp tee dd chmod kill sudo eval touch mkdir reboot ..., or a mutating verb of
# git/systemctl/apt/dpkg/snap/flatpak/pip/npm/docker/find/journalctl/tar/curl/wget/..., or a bare sh/bash reading stdin; and output redirections
# (> >> >| &> >&file >(..)) to anything but /dev/null or the notes dir. sh -c '...' bodies are scanned recursively.
# This stops ACCIDENTAL changes by a cooperative model; it is not a sandbox against an adversary.
# `git fetch` stays allowed on purpose (only touches .git refs; needed to compare with the remote). detective-mode.sh is not a denied word:
# `detective-mode.sh off` always passes (a redirection after it is still judged).
# Subagents share the parent's session_id, so they are covered too. Any error, missing session id or no/stale marker: exit 0 silently (never block when unsure).
# shortcut: quoted ; & | still split segments (grep -E "a|rm b" is denied); $(...) and backticks are not scanned; python -c / node -e / awk system()
# writing files are not detected; `source x.sh` is allowed; MCP tools and ssh/adb remote commands are not guarded (the skill rules cover them). Upgrade if it bites.
set -uo pipefail
. "$(dirname "$(readlink -f "$0")")/../scripts/deny-count.sh" 2>/dev/null || deny_count() { :; }
in=$(cat)
sid=$(jq -r '.session_id // empty' <<<"$in" 2>/dev/null) || exit 0
[ -n "$sid" ] || exit 0
m=${DETECTIVE_MARK_DIR:-/tmp/claude-$(id -u)/detective}/$sid
[ -f "$m" ] || exit 0
age=$(( ($(date +%s) - $(stat -c %Y "$m" 2>/dev/null || echo 0)) / 60 ))
[ "$age" -ge 0 ] && [ "$age" -le "${DETECTIVE_MAX_AGE_MIN:-120}" ] || exit 0 # future mtime = stale
touch -c "$m" 2>/dev/null # idle timeout: every judged call while armed refreshes the marker
nd_=${DETECTIVE_NOTES_DIR:-${HOME:+$HOME/.claude/detective}}
notes=$(realpath -m -- "${nd_:-/nonexistent/detective-notes}") # no HOME and no env: nothing is allowed
deny() {
  deny_count detective-guard read-only
  jq -n '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:"detective is read-only while investigating: propose it to the user as `! <command>`. The guard ends with `~/.claude/scripts/detective-mode.sh off` once the report is delivered or the case is abandoned or suspended."}}'
  exit 0
}
tool=$(jq -r '.tool_name // empty' <<<"$in" 2>/dev/null) || exit 0
case $tool in
  Edit|Write|NotebookEdit)
    p=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$in" 2>/dev/null) || exit 0
    [ -n "$p" ] || exit 0
    case $(realpath -m -- "$p") in "$notes"/*) exit 0 ;; esac
    deny ;;
  Bash) ;;
  *) exit 0 ;;
esac
cmd=$(jq -r '.tool_input.command // empty' <<<"$in" 2>/dev/null) || exit 0
[ -n "$cmd" ] || exit 0

strip_here() { awk -f "$(dirname "$(readlink -f "$0")")/lib/strip-heredoc.awk" <<<"$1"; }

segdeny() { # segdeny <heredoc-stripped text>: split on ; & | newline, judge the command word (+ args) of each segment
  local r
  r=$(sed -E 's/[0-9]*>&([0-9]+|-)//g; s/>\|/>/g; s/\|&/|/g; s/&>>?/>/g; s/>&/>/g' <<<"$1" | tr ';&|' '\n\n\n' | awk '
    function D() { print "deny"; exit }
    function nd(n,   j, c) { c = 0; for (j = a + 1; j <= NF; j++) if ($j !~ /^-/ && $j !~ /^</) { c++; if (c == n) return $j } return "" }
    function has(s,   j) { for (j = a + 1; j <= NF; j++) if ($j == s) return 1; return 0 }
    function hasre(r,   j) { for (j = a + 1; j <= NF; j++) if ($j ~ r) return 1; return 0 }
    function inl(v, l) { return v != "" && index(" " l " ", " " v " ") > 0 }
    function gitverb(   j) { gi = 0; for (j = a + 1; j <= NF; j++) { if ($j ~ /^(-C|-c|--work-tree|--git-dir|--namespace)$/) { j++; continue } if ($j !~ /^-/) { gi = j; return $j } } return "" }
    function gnd(n,   j, c) { c = 0; for (j = gi + 1; j <= NF; j++) if ($j !~ /^-/) { c++; if (c == n) return $j } return "" }
    function ghas(re,   j) { for (j = gi + 1; j <= NF; j++) if ($j ~ re) return 1; return 0 }
    { for (i = 1; i <= NF; i++) {
        w = $i; sub(/^[({]+/, "", w)
        if (w == "") continue
        if (w ~ /^[A-Za-z_][A-Za-z0-9_]*=/) { # VAR=value, a quoted value may hold spaces
          v = w; sub(/^[^=]*=/, "", v)
          if (v ~ /^["\x27]/) { q = substr(v, 1, 1); t = substr(v, 2); while (t !~ (q "$") && i < NF) { i++; t = $i } }
          continue }
        n = w; gsub(/\\|"|\x27/, "", n); sub(/.*\//, "", n)
        if (n == "eval") D()
        if (n ~ /^(nohup|builtin|if|elif|while|until|then|else|do|!)$/) continue
        if (n == "command") { # command -v / -V only looks a name up
          while (i < NF && $(i+1) ~ /^-/) { i++; if ($i ~ /^-[A-Za-z]*[vV]/) next }
          continue }
        if (n == "env") { while (i < NF && $(i+1) ~ /^-/) { i++; if ($i ~ /^-S/) D(); if ($i ~ /^-[Cu]$/) i++ } continue }
        if (n == "xargs") { while (i < NF && $(i+1) ~ /^-/) { i++; if ($i ~ /^-[IiLPdEnsa]$/) i++ } continue }
        if (n == "nice") { while (i < NF && $(i+1) ~ /^-/) { i++; if ($i == "-n") i++ } continue }
        if (n == "exec") { while (i < NF && $(i+1) ~ /^-/) { i++; if ($i == "-a") i++ } continue }
        if (n == "time") { while (i < NF && $(i+1) ~ /^-/) { i++; if ($i ~ /^-[fo]$/) i++ } continue }
        if (n == "setsid") { while (i < NF && $(i+1) ~ /^-/) i++; continue }
        if (n == "stdbuf") { while (i < NF && $(i+1) ~ /^-/) { i++; if ($i ~ /^-[ioe]$/) i++ } continue }
        if (n == "ionice") { while (i < NF && $(i+1) ~ /^-/) { i++; if ($i ~ /^-[cnp]$/) i++ } continue }
        if (n == "watch.sh") { for (i++; i <= NF && $i != "--"; i++); continue } # judge the command after --
        if (n == "timeout") { while (i < NF && $(i+1) ~ /^-/) { i++; if ($i ~ /^-[sk]$/) i++ } i++; continue }
        w = n; a = i; s = nd(1)
        if (inl(w, "rm rmdir mv cp tee dd umount chmod chown chgrp ln truncate shred kill killall pkill sudo su doas pkexec touch mkdir install unlink reboot shutdown poweroff halt") || w ~ /^(mkfs|kwriteconfig)/) {
          if (w == "kill" && (has("-0") || has("-l") || has("-L"))) break
          D() }
        if (w == "mount" && s != "") D()
        if (w ~ /^(sh|bash|zsh|dash|ksh)$/) { # pipe-to-shell: no -c and no script file
          if (hasre("^<<<")) D()
          if (!hasre("^-[A-Za-z]*c[A-Za-z]*$") && s == "") D()
          break }
        if (w == "find" && hasre("^-(delete|exec|execdir|ok|okdir|fprint.*|fls)$")) D()
        if (w == "journalctl" && hasre("^--(vacuum|rotate|flush|sync|relinquish|smart-relinquish)")) D()
        if (w ~ /^pip3?$/ && inl(s, "install uninstall")) D()
        if (w ~ /^python[0-9.]*$/ && has("-m") && (has("pip") || has("pipx")) && (has("install") || has("uninstall"))) D()
        if (inl(w, "npm pnpm yarn") && inl(s, "install i add remove uninstall ci")) D()
        if (inl(w, "apt apt-get") && s != "" && !inl(s, "list show policy search changelog depends rdepends") && !hasre("^(-s|--simulate|--just-print|--dry-run|--no-act)$")) D()
        if (w == "dpkg" && hasre("^(-i|-r|-P|--install|--remove|--purge|--configure)$")) D()
        if (w == "snap" && inl(s, "install remove refresh revert set disable enable connect")) D()
        if (w == "flatpak" && inl(s, "install uninstall update override")) D()
        if (w == "systemctl") for (j = i + 1; j <= NF; j++) if (inl($j, "start stop restart try-restart reload reload-or-restart try-reload-or-restart enable disable mask unmask kill daemon-reload daemon-reexec set-property edit link reboot poweroff halt suspend hibernate isolate kexec")) D()
        if (w == "service" && inl($(i+2), "start stop restart reload")) D()
        if (w == "git") { g = gitverb(); r2 = gnd(1)
          if (inl(g, "commit push checkout switch reset clean merge rebase pull am apply restore rm mv add cherry-pick revert gc update-ref")) D()
          if (g == "stash" && !inl(r2, "list show")) D()
          if (g == "remote" && inl(r2, "add remove rm rename set-url prune update")) D()
          if (g == "worktree" && inl(r2, "add remove move prune")) D()
          if (g == "tag" && ghas("^(-d|-a|-s|-f|-u|-m|--delete|--annotate|--sign|--force)$")) D()
          if (g == "branch" && ghas("^(-d|-D|--delete|-m|-M|--move|-c|-C|--copy|-u|--set-upstream-to|--unset-upstream)")) D()
          if ((g == "tag" || g == "branch") && r2 != "" && !ghas("^(-l|--list|-n[0-9]*|-r|-a|-v+|--contains|--no-contains|--merged|--no-merged|--points-at|--show-current)$")) D()
          if (g == "config" && !ghas("^(--get|--list|-l$)") && (gnd(2) != "" || ghas("^(--add|--unset|--replace|--edit|-e$|--rename|--remove)") || gnd(1) == "")) D() }
        if (inl(w, "docker podman docker-compose")) {
          if (inl(s, "run rm rmi stop kill start restart exec") || (w == "docker-compose" && inl(s, "up down"))) D()
          if (inl(s, "system image volume container network builder") && inl(nd(2), "prune rm remove rmi")) D()
          if (s == "compose" && inl(nd(2), "up down")) D() }
        if (w == "sed" && hasre("^(-[A-Za-z]*i|--in-place)")) D()
        if (w == "perl" && hasre("^-[plnaswWXtTuUc0-9]*i")) D()
        if (w == "crontab" && !has("-l")) D()
        if (w == "gsettings" && s == "set") D()
        if (w == "dconf" && inl(s, "write reset")) D()
        if (w == "curl" && hasre("^(-[A-Za-z]*[oO]|--output|--remote-name|--remote-header-name)")) D()
        if (w == "wget" && !hasre("^(-[A-Za-z]*O-|--spider)$") && !(has("-O") && has("-"))) D()
        if (w == "tar") for (j = i + 1; j <= NF; j++) if (($j ~ /^-?[A-Za-z]+$/ && (j == i + 1 || $j ~ /^-/) && $j ~ /[cxruA]/) || $j ~ /^--(create|extract|get|append|update|delete)/) D()
        break } }')
  [ -n "$r" ]
}
reddeny() { # reddeny <heredoc-stripped text>: any output redirection whose target is not /dev/null, /dev/std* or under the notes dir
  local q t h sq="'"
  q=$(sed -E "s/>[[:space:]]*[\"']\/dev\/null[\"']/>\/dev\/null/g; s/\\\\>//g; s/${sq}[^${sq}]*${sq}/Q/g; s/\"[^\"]*\"/Q/g; s/[0-9]*>&([0-9]+|-)//g; s/>\|/>/g; s/&>>?/>/g; s/>&/>/g; s/(^|[[:space:]])#.*//" <<<"$1")
  grep -qE '>\(' <<<"$q" && return 0
  while read -r t; do
    t=${t#>}; t=${t#>}; t=${t//[[:space:]]/}
    h=${t/#\~/${HOME:-}}; h=${h/#\$HOME/${HOME:-}}
    case $h in /dev/null|/dev/stderr|/dev/stdout) continue ;; esac
    case $h in *..*) return 0 ;; "$notes"/*) continue ;; esac
    return 0
  done < <(grep -oE '>>?[[:space:]]*[^][:space:];&|<>()]+' <<<"$q")
  return 1
}
scan() { # scan <text>: true (0) when it must be denied; recurses into sh -c bodies
  local t re body
  t=$(strip_here "$1")
  segdeny "$t" && return 0
  reddeny "$t" && return 0
  re="(^|[^A-Za-z0-9_])(ba|z|da|k)?sh[[:space:]]+(-[^[:space:]]+[[:space:]]+)*-[A-Za-z]*c[[:space:]]+('([^']*)'|\"([^\"]*)\")"
  while [[ $t =~ $re ]]; do
    body=${BASH_REMATCH[5]}${BASH_REMATCH[6]}
    t=${t/"${BASH_REMATCH[0]}"/}
    [ -n "$body" ] && scan "$body" && return 0
  done
  return 1
}
scan "$cmd" && deny
exit 0
