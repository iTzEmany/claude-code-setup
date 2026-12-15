#!/usr/bin/env bash
# Self-test for scripts/detective-mode.sh.
set -u
s=$(dirname "$(readlink -f "$0")")/detective-mode.sh; fail=0
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export DETECTIVE_MARK_DIR=$tmp/m CLAUDE_CODE_SESSION_ID=sess-1
chk() { # chk <label> <expected-substring> <actual>
  case $3 in *"$2"*) ;; *) echo "FAIL $1: want '$2', got '$3'"; fail=1 ;; esac
}
chk status-off "off" "$("$s" status)"
chk on "detective guard: on (sess-1)" "$("$s" on)"
[ -f "$tmp/m/sess-1" ] || { echo "FAIL: marker missing"; fail=1; }
chk status-on "on (" "$("$s" status)"
touch -d '3 hours ago' "$tmp/m/sess-1"
chk status-stale "off (idle >2h)" "$("$s" status)"
chk off "detective guard: off" "$("$s" off)"
[ ! -e "$tmp/m/sess-1" ] || { echo "FAIL: marker not removed"; fail=1; }
chk off-twice "detective guard: off" "$("$s" off)"
"$s" on >/dev/null; touch -d '40 minutes ago' "$tmp/m/sess-1"
chk status-max "off (idle" "$(DETECTIVE_MAX_AGE_MIN=30 "$s" status)"
touch -d 'now + 1 hour' "$tmp/m/sess-1"; chk status-future "off (idle" "$("$s" status)"
mkdir -p "$tmp/ro" && touch "$tmp/ro/sess-1" && chmod 555 "$tmp/ro"
DETECTIVE_MARK_DIR=$tmp/ro "$s" off >/dev/null 2>&1; [ $? -eq 1 ] || { echo "FAIL: off with unremovable marker must exit 1"; fail=1; }
chmod 755 "$tmp/ro"
"$s" off >/dev/null
"$s" bogus 2>/dev/null; [ $? -eq 2 ] || { echo "FAIL: usage must exit 2"; fail=1; }
CLAUDE_CODE_SESSION_ID= "$s" on 2>/dev/null; [ $? -eq 2 ] || { echo "FAIL: missing session id must exit 2"; fail=1; }
# owner key: fake /proc with a claude ancestor (this shell is the script's parent)
mkdir -p "$tmp/fp/$$"; echo claude >"$tmp/fp/$$/comm"; echo "$$ (claude) S 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 777 19" >"$tmp/fp/$$/stat"
PILOT_PROC=$tmp/fp "$s" on >/dev/null; chk owner-key "owner proc-$$-777" "$(head -1 "$tmp/m/sess-1")"
PILOT_PROC=$tmp/nofp "$s" on >/dev/null; chk no-owner "20" "$(head -c2 "$tmp/m/sess-1")" # ISO time first, no owner line
[ $fail -eq 0 ] && echo "detective-mode-test: OK"; exit $fail
