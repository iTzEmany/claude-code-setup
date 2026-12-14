# First sweep and timeline sources

Read-only commands, one per line in a code block. Tools missing on the machine: note "not installed", move on. A command that needs sudo or is denied by the guard: propose it as `! <command>`. `<X>` = program, unit or path under investigation, `<date>` = last time it worked. Redact secrets in whatever you keep (see SKILL.md §Rules).

## pc (USE: utilization, saturation, errors)
```
uptime
vmstat 1 5
mpstat -P ALL 1 3
pidstat 1 3
iostat -xz 1 3
free -m
df -h
df -i
top -bn1 | head -20
ps aux --sort=-%mem | head -10
dmesg -T --level=err,warn | tail -30
journalctl -b -p err --no-pager | tail -50
systemctl --failed --no-pager
```
`mpstat`, `pidstat`, `iostat` come from sysstat. `dmesg` may be restricted: propose `! sudo dmesg -T --level=err,warn | tail -30`.

## program
```
command -v <X>
<X> --version
dpkg -l | grep -i <X>
snap list | grep -i <X>
flatpak list | grep -i <X>
ls -la ~/.config/<X> ~/.local/state/<X> ~/.cache/<X>
journalctl --user -t <X> --no-pager | tail -50
```
Logs: look under `~/.local/state/<X>`, `~/.cache/<X>`, `~/.config/<X>`, `/var/log/<X>`; read them with `tail -n 80` or `grep -i -E 'error|fail|warn' <log> | tail -40`, never whole. Record exact versions: the known-bug search needs them.

## repo
```
git status --short --branch
git log --oneline -20
git log -p --since=<date> --stat
git diff --stat HEAD
git diff <good-commit> -- <lockfile>
git remote -v
git fetch
git log --oneline HEAD..@{u}
```
Toolchain versions: `node -v`, `python3 --version`, `cargo --version`, `flutter --version`, `java -version`, whichever the repo uses. Lockfile: `git log -p --since=<date> -- package-lock.json` (or the repo's lockfile). Bisect by reading: `git log --oneline <good>..HEAD`, then `git diff <commit>^ <commit>`.

## service
```
systemctl status <X> --no-pager
journalctl -u <X> --since "<date>" --no-pager | tail -60
ss -ltnp
curl -sSI --max-time 10 -w '%{http_code} %{time_total}s\n' <url> | tail -4
dig <host> +short
ping -c 3 <host>
```
HEAD request because `curl -o` (even to /dev/null) is denied by the guard. User services: `systemctl --user status <X>`, `journalctl --user -u <X>`.

## processes and ports
```
ps -eo pid,ppid,lstart,etime,stat,cmd --sort=start_time | tail -40
ps -o pid,ppid,lstart,cmd -p <pid>
readlink /proc/<pid>/cwd
ss -ltnp | grep ':<port>'
ps --ppid <pid> -o pid,etime,cmd
```
Who holds a port or file, how old a process is, its parent chain (is the parent still alive?) and its working directory. Never signal a process: stopping one is a proposal.

## config validation
```
git config --file <file> --list
<program> --check | --test | -t
python3 -I -c 'import json,sys; json.load(open(sys.argv[1]))' <file>
```
Validate a suspect config without loading it into the real program; a corrected copy is fed on stdin (`git config --file - --list < …` style), never written.

## Timeline sources
```
grep -E '^(Start-Date|Commandline|Upgrade|Install|Remove)' /var/log/apt/history.log | tail -40
tail -60 /var/log/dpkg.log
snap changes
flatpak history
last -x | head -20
journalctl --list-boots
uname -r
find ~/.config/<X> -newermt "<date>"
find /etc -maxdepth 2 -newermt "<date>"
git log --since=<date> --format='%h %ad %s' --date=short
```
Older rotated apt logs: `zgrep -h -E '^(Start-Date|Commandline)' /var/log/apt/history.log.*.gz`. List each change with its date; mark what falls between the last good day and the first bad one.
