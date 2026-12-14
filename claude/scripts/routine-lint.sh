#!/usr/bin/env bash
# Consistency check of the routine docs: cited scripts exist, cited subcommands/flags exist in the script, agents exist, no stray legacy names.
# Prints "file:line · problem" and exits 1 on any. Env: LINT_HOME (default ~/.claude) is the root that "~/.claude" and the absolute path resolve to.
set -uo pipefail
H=${LINT_HOME:-$HOME/.claude}
shopt -s nullglob
files=("$H/CLAUDE.md" "$H"/skills/{pilot,kickoff,refactor,ideas,detective,diagnosing-bugs-plus}/*.md "$H"/agents/*.md)
builtin='Explore|Plan|general-purpose|claude-code-guide'
agentre=$(for a in "$H"/agents/*.md; do basename "$a" .md; done | paste -sd'|') # agents defined by files
bad=0
rep() { echo "${1#"$H"/}:$2 · $3"; bad=1; }

for f in "${files[@]}"; do
  [ -f "$f" ] || continue
  skill=$(dirname "$f")
  # 1. cited script paths must exist
  while IFS=: read -r n p; do
    q=${p#\~/.claude/}; q=${q#~/.claude/}
    [[ $p == '${CLAUDE_SKILL_DIR}'* ]] && q=${skill#"$H"/}/${p#'${CLAUDE_SKILL_DIR}/'}
    [ -e "$H/$q" ] || rep "$f" "$n" "missing path $p"
  done < <(grep -noE '(~/\.claude/(scripts|skills)/|~/\.claude/(scripts|skills)/|\$\{CLAUDE_SKILL_DIR\}/)[A-Za-z0-9_./-]*[A-Za-z0-9_]' "$f")
  # 2. subcommand or --flag right after one of our scripts (or the PL/KO/KR aliases) must appear in its source
  while IFS=: read -r n s t; do
    case $s in PL) s=pilot.sh ;; KO | KR) s=kickoff.sh ;; esac
    [ -f "$H/scripts/$s" ] || continue
    grep -qE -- "(^|[^A-Za-z0-9_-])${t//-/\\-}($|[^A-Za-z0-9_-])" "$H/scripts/$s" || rep "$f" "$n" "$s has no '$t'"
  done < <(awk '{ l=$0; while (match(l, /`[^`]*`/)) { sp=substr(l,RSTART+1,RLENGTH-2); l=substr(l,RSTART+RLENGTH)
      if (match(sp, /(^|[ \/])([a-z0-9-]+\.sh|PL|KO|KR) +(--[a-z-]+|[a-z][a-z-]+)/)) { m=substr(sp,RSTART,RLENGTH); sub(/^[ \/]/,"",m); split(m,a," +"); print NR ":" a[1] ":" a[2] } } }' "$f" |
    sed -E 's#^([0-9]+):([^:]*/)?#\1:#')
  # 3. agents used must have a definition
  while IFS=: read -r n a; do
    [[ $a =~ ^($builtin)$ ]] || [ -f "$H/agents/$a.md" ] || rep "$f" "$n" "agent '$a' has no agents/$a.md"
  done < <({ grep -noE "\`($agentre)\`" "$f"
             grep -noE '`[A-Za-z][A-Za-z-]*` +(sub)?agents?\b|\bagents? +`[A-Za-z][A-Za-z-]*`' "$f"; } | sed -E 's/^([0-9]+):.*`([A-Za-z-]+)`.*$/\1:\2/' | grep -vE ':(agents?|subagents?)$')
  # 4. legacy names need a marker word on the same line
  while IFS=: read -r n _; do rep "$f" "$n" "legacy name without legacy/old/was/existing/whichever marker"; done < <(
    grep -nE 'obiettivo|scheggia|sorveglia|pulizia|pr-attendi|costi\.sh|contesto\.sh|decisioni\.md' "$f" |
      grep -viE 'legacy|old|\bex\b|\bwas\b|italian|existing|keep|whichever')
done
exit $bad
