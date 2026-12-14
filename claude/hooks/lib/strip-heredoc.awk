# Shared by hooks/detective-guard.sh and hooks/guard-processes.sh: drop heredoc bodies (they are data).
# shortcut: an odd quote before << (echo "it's" <<EOF) or (( i++ )); cat <<EOF leaves that body unstripped; upgrade if it bites.
# <<< here-strings, arithmetic << and << inside quotes do not start a heredoc; several matches per line are checked.
delim != "" { l = $0; sub(/^\t+/, "", l); if (l == delim) delim = ""; next }
{ print; s = $0; off = 0
  while (match(s, /<<-?[ ]*["\x27]?[A-Za-z_][A-Za-z0-9_]*/)) {
    st = off + RSTART; tok = substr(s, RSTART, RLENGTH); pre = substr($0, 1, st - 1)
    q1 = pre; n1 = gsub(/"/, "", q1); q2 = pre; n2 = gsub(/\x27/, "", q2)
    if (!((st > 1 && substr($0, st - 1, 1) == "<") || pre ~ /\(\(/ || ((n1 % 2 || n2 % 2) && pre !~ /\$\(|`/))) { sub(/^<<-?[ ]*["\x27]?/, "", tok); delim = tok; break }
    off += RSTART + RLENGTH - 1; s = substr(s, RSTART + RLENGTH) } }
