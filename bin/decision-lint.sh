#!/bin/bash
# decision-lint.sh <base-ref> <head-ref> [<pr-body-file>]: a change under claude/ needs a new/changed docs/decisions.md row
# and the matching docs/components/<area>.md; escape: a "No-Decision: <reason>" line in the PR body. Exit 1 on failure. (R-55, D-90)
set -uo pipefail
[ $# -ge 2 ] || { echo "usage: decision-lint.sh <base-ref> <head-ref> [<pr-body-file>]" >&2; exit 2; }
base=$1 head=$2 body=${3:-}
gd() { git -c core.quotepath=off diff --no-renames "$@"; }
files=$(gd --name-only "$base...$head" -- claude/) || exit 2
[ -n "$files" ] || exit 0
if [ -n "$body" ] && [ -f "$body" ]; then
  reason=$(tr -d '\r' <"$body" | sed -n 's/^No-Decision:[[:space:]]*\(.*[^[:space:]]\)[[:space:]]*$/\1/p' | head -1)
  [ -z "$reason" ] || { echo "decision-lint: skipped: $reason"; exit 0; }
fi
miss=()
rows=$(gd -U0 "$base...$head" -- docs/decisions.md) || exit 2
grep -qE '^\+\| D-([0-9]+|\?) \|' <<<"$rows" \
  || miss+=("no row added or changed in docs/decisions.md")
for a in skills agents scripts hooks; do
  f=$(grep -m1 "^claude/$a/" <<<"$files") || continue
  docs=$(gd --name-only "$base...$head" -- "docs/components/$a.md") || exit 2
  [ -n "$docs" ] \
    || miss+=("docs/components/$a.md not touched ($f changed)")
done
[ ${#miss[@]} -eq 0 ] && exit 0
printf 'decision-lint: %s\n' "${miss[@]}"
echo 'Add a D-? row and the component doc, or put "No-Decision: <reason>" in the PR body.'
exit 1
