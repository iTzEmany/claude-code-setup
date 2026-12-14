#!/usr/bin/env bash
# Self-test for shot.sh with fake google-chrome and montage on PATH.
set -u
d=$(dirname "$(readlink -f "$0")"); fail=0
chk() { [ "$1" = "$2" ] || { echo "FAIL: $3 (got '$1', want '$2')"; fail=1; }; }
t=$(mktemp -d) && trap 'rm -rf "$t"' EXIT
mkdir "$t/bin" "$t/empty"
cat >"$t/bin/google-chrome" <<'EOT'
#!/bin/bash
echo "$*" >>"$FAKE_LOG"
for a; do case $a in --screenshot=*) echo png >"${a#--screenshot=}" ;; esac; done
EOT
cat >"$t/bin/montage" <<'EOT'
#!/bin/bash
echo "montage $*" >>"$FAKE_LOG"
for a; do o=$a; done
echo sheet >"$o"
EOT
chmod +x "$t/bin/"*
export FAKE_LOG=$t/log TMPDIR=$t
echo '<p>x</p>' >"$t/p.html"

/bin/bash "$d/shot.sh" only-one >/dev/null 2>&1; chk $? 2 "usage error exits 2"
out=$(PATH=$t/empty /bin/bash "$d/shot.sh" "$t/p.html" "$t/o.png" 2>&1); chk $? 1 "missing chrome exits 1"
case $out in *"google-chrome missing"*) ;; *) echo "FAIL: missing chrome message (got '$out')"; fail=1 ;; esac

export PATH=$t/bin:$PATH
/bin/bash "$d/shot.sh" "$t/p.html" "$t/sub/one.png" 500 >/dev/null; chk $? 0 "one width exits 0"
[ -s "$t/sub/one.png" ] || { echo "FAIL: one-width out file missing"; fail=1; }
grep -q -- '--window-size=500,900' "$FAKE_LOG" && grep -q "file://$(readlink -f "$t")/p.html" "$FAKE_LOG" || { echo "FAIL: chrome args (width/src)"; fail=1; }
chk "$(grep -c montage "$FAKE_LOG")" 0 "one width does not call montage"

: >"$FAKE_LOG"
/bin/bash "$d/shot.sh" "$t/p.html" "$t/two.png" 360,1440 >/dev/null; chk $? 0 "two widths exit 0"
[ -s "$t/two.png" ] || { echo "FAIL: sheet missing"; fail=1; }
grep -q -- '--window-size=360,900' "$FAKE_LOG" && grep -q -- '--window-size=1440,900' "$FAKE_LOG" || { echo "FAIL: both widths not used"; fail=1; }
grep -q 'montage.*360px.*1440px' "$FAKE_LOG" || { echo "FAIL: montage labels"; fail=1; }
/bin/bash "$d/shot.sh" "$t/p.html" "$t/x.png" 360,abc >/dev/null 2>&1; chk $? 2 "bad width exits 2"
[ $fail -eq 0 ] && echo "shot-test: OK"; exit $fail
