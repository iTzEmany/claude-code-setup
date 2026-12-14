#!/usr/bin/env bash
# Self-test for device.sh with adb stubbed (fake settings in a file).
set -u
d=$(dirname "$(readlink -f "$0")"); fail=0
t=$(mktemp -d /tmp/claude-$UID/dt.XXXX 2>/dev/null || { mkdir -p /tmp/claude-$UID; mktemp -d /tmp/claude-$UID/dt.XXXX; })
cat >"$t/adb" <<STUB
#!/usr/bin/env bash
# stub: adb -s SER shell settings list|put|delete NS ... ; input ... (logged)
f=$t/settings; shift 2; [ "\$1" = shell ] && shift
eval "set -- \$*" # like the device shell: re-parse the joined string
case \$1 in
get-state) cat $t/state ;;
dumpsys) [ "\$3" = policy ] && { echo KeyguardStateMonitor; grep -q "input text" $t/input.log 2>/dev/null && echo mIsShowing=false || echo mIsShowing=true; }
  { [ "\$2" = window ] && [ -z "\$3" ] && cat $t/window; :; } ;;
input) echo "\$*" >>$t/input.log ;;
settings) shift; case \$1 in
  list) grep "^\$2 " $t/settings | cut -d' ' -f2- ;;
  put) grep -v "^\$2 \$3=" $t/settings >$t/s2; echo "\$2 \$3=\$4" >>$t/s2; mv $t/s2 $t/settings ;;
  delete) grep -v "^\$2 \$3=" $t/settings >$t/s2; mv $t/s2 $t/settings ;;
  esac ;;
esac
STUB
chmod +x "$t/adb"
export ADB=$t/adb XDG_RUNTIME_DIR=$t PILOT_DEVICE_STATE=$t/st PILOT_PIN_DIR=$t/pin
ck() { [ "$1" = "$2" ] || { echo "FAIL: $3 (got '$1' want '$2')"; fail=1; }; }
printf 'system a=1\nsystem b=2\nglobal c=3\n' >"$t/settings"
"$d/device.sh" snapshot S1 >/dev/null
printf 'system a=9\nglobal c=3\nglobal new=1\n' >"$t/settings"  # a changed, b removed, new added
"$d/device.sh" restore S1 >/dev/null
ck "$(sort "$t/settings" | tr '\n' ,)" "global c=3,system a=1,system b=2," "restore"
# values with spaces, quotes and empty
printf 'system a=hello world\nsystem b=\nsecure q=it'"'"'s $x\n' >"$t/settings"
"$d/device.sh" snapshot S1 >/dev/null
printf 'system a=1\nsystem b=2\nsecure q=3\n' >"$t/settings"
"$d/device.sh" restore S1 >/dev/null
ck "$(sort "$t/settings" | tr '\n' ,)" "secure q=it's \$x,system a=hello world,system b=," "restore with spaces/empty values"
# lock: a different holder pid (live) blocks us
mkdir -p "$t/claude-devices"; sleep 30 & sp=$!; echo "$sp other" >"$t/claude-devices/S1.holder"
"$d/device.sh" take S1 2>/dev/null; ck $? 1 "take blocked"
"$d/device.sh" free S1 >/dev/null; ck $? 1 "not free"
echo "999999 dead" >"$t/claude-devices/S1.holder"
"$d/device.sh" free S1 >/dev/null; ck $? 0 "stale is free"
"$d/device.sh" take S1; ck $? 0 "take"
"$d/device.sh" release S1; ck $? 0 "release"
# PIN: refused when not 0600, never printed
mkdir -p "$t/pin"; echo 123456 >"$t/pin/S1"; chmod 644 "$t/pin/S1"
"$d/device.sh" unlock S1 2>/dev/null; ck $? 1 "pin 644 refused"
chmod 600 "$t/pin/S1"
out=$(bash -x "$d/device.sh" unlock S1 2>&1); ck "$(grep -c 123456 <<<"$out")" 0 "pin not in output/xtrace"
grep -q 'input text 123456' "$t/input.log" || { echo "FAIL: pin not sent"; fail=1; }
# preflight (stubbed adb, PIN never printed)
echo device >"$t/state"
out=$("$d/device.sh" preflight S1 2>&1); ck "$out" OK "preflight ok"; ck "$(grep -c 123456 <<<"$out")" 0 "preflight no pin"
chmod 644 "$t/pin/S1"; "$d/device.sh" preflight S1 2>&1 | grep -q 'mode 600'; ck $? 0 "preflight bad mode"; chmod 600 "$t/pin/S1"
echo offline >"$t/state"; "$d/device.sh" preflight S1 2>&1 | grep -q 'not connected'; ck $? 0 "preflight not connected"
"$d/device.sh" preflight S9 2>&1 | grep -q 'missing'; ck $? 0 "preflight no pin file"
# foreground + take refusal message
echo '  mCurrentFocus=Window{abc u0 com.other.app/com.other.app.Main}' >"$t/window"
ck "$("$d/device.sh" foreground S1)" com.other.app "foreground pkg"
echo "$sp other" >"$t/claude-devices/S1.holder"
"$d/device.sh" take S1 2>&1 | grep -q 'foreground app: com.other.app'; ck $? 0 "take names foreground app"
# TTL: live holder older than TTL is reported stale with owner
touch -d '3 hours ago' "$t/claude-devices/S1.holder"
"$d/device.sh" take S1 2>&1 | grep -q "STALE.*$sp"; ck $? 0 "stale lock reported with owner"
PILOT_DEVICE_TTL=999999 "$d/device.sh" take S1 2>&1 | grep -q STALE; ck $? 1 "TTL env override"
rm -f "$t/claude-devices/S1.holder"; "$d/device.sh" take S1 com.me.app; ck $? 0 "take with pkg"
grep -q 'com.me.app' "$t/claude-devices/S1.holder"; ck $? 0 "pkg recorded"
kill $sp; rm -rf "$t"; [ $fail -eq 0 ] && echo "device-test: OK"; exit $fail
