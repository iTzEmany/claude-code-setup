#!/usr/bin/env bash
# Headless screenshot at one or more widths; several widths are combined into one labelled sheet.
# Usage: shot.sh <url|file.html> <out.png> [widths, default 360,1440]
set -uo pipefail
[ $# -ge 2 ] || { echo "usage: shot.sh <url|file.html> <out.png> [widths, default 360,1440]" >&2; exit 2; }
command -v google-chrome >/dev/null || { echo "shot: google-chrome missing" >&2; exit 1; }
src=$1 out=$2 widths=${3:-360,1440}
[ -f "$src" ] && src=file://$(readlink -f "$src")
IFS=, read -ra ws <<<"$widths"
[ ${#ws[@]} -gt 1 ] && ! command -v montage >/dev/null && { echo "shot: montage missing" >&2; exit 1; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/shot.XXXX") && trap 'rm -rf --one-file-system -- "$tmp"' EXIT
files=()
for w in "${ws[@]}"; do
  [[ $w =~ ^[0-9]+$ ]] || { echo "shot: bad width '$w'" >&2; exit 2; }
  h=900
  google-chrome --headless --disable-gpu --no-sandbox --hide-scrollbars --user-data-dir="$tmp/profile$w" \
    --window-size="$w,$h" --screenshot="$tmp/$w.png" "$src" >/dev/null 2>&1
  [ -s "$tmp/$w.png" ] || { echo "shot: screenshot at width $w failed" >&2; exit 1; }
  files+=(-label "${w}px" "$tmp/$w.png")
done
mkdir -p "$(dirname -- "$out")"
if [ ${#ws[@]} -eq 1 ]; then mv "$tmp/${ws[0]}.png" "$out"
else montage "${files[@]}" -tile "${#ws[@]}x1" -geometry +8+8 -background '#888' "$out" || exit 1; fi
echo "$out"
