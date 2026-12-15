#!/usr/bin/env bash
# Commit a task's files with the guard rails run by a script instead of by hand.
#
# Usage: commit-task.sh -m "<msg>" [--reason "<text>"] -- <file...>
# Steps:
#   1. git add -A -- <files>   (catches deletions and renames)
#   2. refuse if the index holds files outside the list
#   3. run the profile's "fast checks" command, if any (.claude/pilot.md, legacy .claude/obiettivo.md; table row "fast checks")
#   4. scan the staged diff: added lint suppressions (noqa, type: ignore, @Suppress, pylint: disable...), lowered coverage/lint thresholds in config files, .skip/.only/xit/@Ignore/#[ignore], TODO/not implemented, empty catch;
#      a net loss of expect/assert lines in a file (imports and moved lines ignored); deleted test files;
#      test-file lines that changed only in their digits (a changed expected value).
#      Findings -> exit 1 with the lines listed; --reason lets it pass and records the reason in the commit body.
#   5. docs/decisions.md (or docs/decisioni.md): "D-?" becomes the next number = max(file, origin/<base> version) + 1;
#      refuse a D-<n> already defined on origin/<base> (or twice in the file)
#   6. git commit -m ... -- <files>
# Exit: 0 committed, 1 refused (nothing committed; files stay staged), 2 usage.
set -uo pipefail
die() { echo "commit-task: $*" >&2; exit 1; }
msg='' reason='' files=()
while [ $# -gt 0 ]; do
  case $1 in
  -m) msg=${2:-}; shift 2 ;;
  --reason) reason=${2:-}; shift 2 ;;
  --) shift; files=("$@"); break ;;
  *) sed -n '2,15p' "$0" >&2; exit 2 ;;
  esac
done
[ -n "$msg" ] && [ ${#files[@]} -gt 0 ] || { sed -n '2,15p' "$0" >&2; exit 2; }
top=$(git rev-parse --show-toplevel 2>/dev/null) || die "not a git repository"
. "$(dirname "$(readlink -f "$0")")/lib.sh" || die "lib.sh missing"

# 1. stage
git add -A -- "${files[@]}" || die "git add failed"

# 2. nothing outside the list
ex=()
for f in "${files[@]}"; do ex+=(":(exclude,literal)$f"); done
extra=$(git diff --cached --name-only --no-renames -- ':/' "${ex[@]}")
[ -z "$extra" ] || die "refused: the index holds files outside the list (unstage them: git restore --staged <file>):
$extra"

# 3. fast checks from the profile
p=$(profile_file "$top"); [ -n "$p" ] || p=$(profile_file "$(repo_root "$top")") # worktree: the profile may be untracked in the main checkout
if [ -n "$p" ]; then
  cmd=$(awk -F'|' 'tolower($2) ~ /^ *(fast checks|controlli veloci)/ {print $3; exit}' "$p" | sed -E 's/^ *`?//; s/`? *$//')
  if [ -n "$cmd" ] && [[ $cmd != "<"* ]]; then
    echo "commit-task: fast checks: $cmd"
    (cd "$top" && bash -c "$cmd") || die "refused: fast checks failed"
  fi
fi

# 4. scan the staged diff
tests='(^|/)(tests?|__tests__|spec)/|[._-](test|spec)\.[a-z]+$|_test\.[a-z]+$|(^|/)test_[^/]*\.py$|Tests?\.(kt|java|swift)$'
deleted=$(git diff --cached --no-renames --diff-filter=D --name-only | grep -E "$tests" | sed 's/^/  deleted test file: /')
found=$(git diff --cached --no-renames -U0 | TESTS="$tests" awk '
  BEGIN { tests = ENVIRON["TESTS"] }
  function trim(s) { sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s); return s }
  function key(s) { s = trim(s); gsub(/[0-9]+/, "#", s); return s }
  function isassert(s) { return s ~ /(expect|assert)/ && s !~ /(^|[^A-Za-z0-9_])(import|require)([^A-Za-z0-9_]|$)/ }
  function flush(  i, t, nra, naa, out) { # per file: pair removed and added lines, then judge what is left
    split("", c); split("", x)
    for (i = 1; i <= nrem; i++) c[trim(rl[i])]++  # identical lines = moved or reindented, not changed
    for (i = 1; i <= nadd; i++) { t = trim(al[i]); if (c[t] > 0) { c[t]--; x[t]++; ad[i] = 1 } }
    for (i = 1; i <= nrem; i++) { t = trim(rl[i]); if (x[t] > 0) { x[t]--; rd[i] = 1 } }
    if (istest) { # a line that differs only in its digits = a changed expected value
      split("", c); split("", x); split("", txt)
      for (i = 1; i <= nrem; i++) if (!rd[i]) { t = key(rl[i]); c[t]++; txt[t] = trim(rl[i]) }
      for (i = 1; i <= nadd; i++) if (!ad[i]) { t = key(al[i]); if (c[t] > 0) { c[t]--; x[t]++; ad[i] = 1
        print "  changed numbers in test " file ": " txt[t] "  ->  " trim(al[i]) } }
      for (i = 1; i <= nrem; i++) if (!rd[i]) { t = key(rl[i]); if (x[t] > 0) { x[t]--; rd[i] = 1 } }
    }
    for (i = 1; i <= nrem; i++) if (!rd[i] && isassert(rl[i])) { nra++; out = out "\n  removed assertion in " file ": " trim(rl[i]) }
    for (i = 1; i <= nadd; i++) if (!ad[i] && isassert(al[i])) naa++
    if (nra > naa) print substr(out, 2)  # net loss of assertions in this file
    nrem = nadd = 0; split("", rl); split("", al); split("", rd); split("", ad); split("", rk)
  }
  /^diff --git/ { flush(); file = $4; sub(/^b\//, "", file); istest = (file ~ tests); iscfg = (file ~ /(\.(toml|cfg|ini|json|ya?ml)|(^|\/)\.coveragerc)$/); next }
  /^@@/ { next }
  /^\+\+\+|^---/ { next }
  /^\+/ { l = substr($0, 2)
    if (l ~ /(\/\/[[:space:]]*ignore|eslint-disable|noqa|@ts-ignore|#\[allow|#[[:space:]]*type:[[:space:]]*ignore|@Suppress|#[[:space:]]*pylint:[[:space:]]*disable)/) print "  suppression in " file ": " l
    if (l ~ /(\.(skip|only)([^A-Za-z0-9_]|$)|(^|[^A-Za-z0-9_])xit\(|@Ignore|#\[ignore)/) print "  skipped/focused test in " file ": " l
    if (l ~ /(TODO|[Nn]ot [Ii]mplemented)/) print "  TODO/not implemented in " file ": " l
    if (l ~ /(catch[[:space:]]*(\([^)]*\))?[[:space:]]*\{[[:space:]]*\}|except[^:]*:[[:space:]]*pass)/) print "  empty catch in " file ": " l
    if (iscfg && l ~ /(cover|fail[-_]?under|lint|threshold)/ && match(l, /[A-Za-z_-]+"?[[:space:]]*[:=][[:space:]]*"?[0-9]+(\.[0-9]+)?/)) {
      k = substr(l, RSTART, RLENGTH); v = k; sub(/^[A-Za-z_-]+"?[[:space:]]*[:=][[:space:]]*"?/, "", v); sub(/[[:space:]]*[:=].*/, "", k)
      if (k in rk && v + 0 < rk[k] + 0) print "  lowered threshold in " file ": " l
    }
    al[++nadd] = l; next }
  /^-/ { l = substr($0, 2)
    if (iscfg && l ~ /(cover|fail[-_]?under|lint|threshold)/ && match(l, /[A-Za-z_-]+"?[[:space:]]*[:=][[:space:]]*"?[0-9]+(\.[0-9]+)?/)) {
      k = substr(l, RSTART, RLENGTH); v = k; sub(/^[A-Za-z_-]+"?[[:space:]]*[:=][[:space:]]*"?/, "", v); sub(/[[:space:]]*[:=].*/, "", k); rk[k] = v
    }
    rl[++nrem] = l }
  END { flush() }')
found=$(printf '%s\n%s' "$deleted" "$found" | sed '/^$/d')
if [ -n "$found" ]; then
  if [ -z "$reason" ]; then
    echo "commit-task: refused, the staged diff has:" >&2
    echo "$found" >&2
    echo "commit-task: fix them, or justify with --reason \"<text>\" (and repeat the reason in the PR)" >&2
    exit 1
  fi
  echo "commit-task: findings accepted with --reason:"
  echo "$found"
fi

# 5. decisions register
base=$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null)
[ -n "$base" ] || for b in origin/main origin/master; do git rev-parse -q --verify "$b" >/dev/null && base=$b && break; done
for d in docs/decisions.md docs/decisioni.md; do
  git diff --cached --name-only --no-renames -- ":(top,literal)$d" | grep -q . || continue
  ids() { grep -oE '^[|#*[:space:]-]*D-[0-9]+' | grep -oE 'D-[0-9]+'; } # ids DEFINED (at line start), not mentioned
  baseids=''; [ -z "$base" ] || baseids=$(git show "$base:$d" 2>/dev/null | ids)
  newids=$(git diff --cached --no-renames -U0 -- ":(top,literal)$d" | grep -E '^\+[^+]' | sed 's/^+//' | ids | sort -u)
  oldids=$(git diff --cached --no-renames -U0 -- ":(top,literal)$d" | grep -E '^-[^-]' | sed 's/^-//' | ids | sort -u)
  for id in $newids; do # a truly new id = added, not just an edited row
    grep -qx "$id" <<<"$oldids" && continue
    grep -qx "$id" <<<"$baseids" && die "refused: $id is already defined on $base ($d). Use D-? and let commit-task.sh number it"
  done
  dup=$(ids <"$top/$d" | sort | uniq -d | head -1)
  [ -z "$dup" ] || die "refused: $dup is defined twice in $d"
  if grep -q '^| D-?' "$top/$d"; then
    max=$( { ids <"$top/$d"; printf '%s\n' "$baseids"; } | grep -oE '[0-9]+' | sort -n | tail -1)
    # shortcut: numbers only table rows starting with `| D-?`; a D-? elsewhere (prose, other cells) stays as written
    titles=$(mktemp) || die "mktemp failed"
    awk -v n="${max:-0}" '/^\| D-\?/ { n++; sub(/^\| D-\?/, "| D-" n); k = split($0, c, "|"); for (i = 2; i <= k && i <= 4; i++) gsub(/^ +| +$/, "", c[i]); print "commit-task: " c[2] (c[4] != "" ? " " c[4] : "") > "/dev/stderr" } { print }' "$top/$d" >"$top/$d.tmp" 2>"$titles"; arc=$?
    cat "$titles"; rm -f "$titles"
    [ $arc -eq 0 ] && mv "$top/$d.tmp" "$top/$d" || { rm -f "$top/$d.tmp"; die "cannot number $d"; }
    git add -- "$top/$d"
    echo "commit-task: $d numbered up to D-$((${max:-0} + 1))+"
  fi
done

# 6. commit
if [ -n "$reason" ]; then
  git commit -m "$msg" -m "Checks overridden: $reason" -- "${files[@]}"
else
  git commit -m "$msg" -- "${files[@]}"
fi
