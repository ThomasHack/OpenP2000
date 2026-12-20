#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# test-services-start.sh - offline checks of two steps of openp2000-services' start that no longer
# run a program (research/boot-wave3-scripts-20261218.md): bg() starts a daemon with HUP ignored
# and records the daemon's own pid, as `nohup CMD &` did; user_known NAME answers as `id NAME`
# for the users in /etc/passwd. The functions are taken from the script as it is.
#   sh kernel-boot/k612/rootfs/test-services-start.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SVC=$HERE/files/usr/local/sbin/openp2000-services
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
fails=0
ok() { echo "ok    $*"; }
bad() { echo "FAIL  $*"; fails=$((fails + 1)); }

for fn in pidf alive bg user_known; do
	f=$(sed -n "/^$fn() {/,/^}/p" "$SVC")
	[ -n "$f" ] || { echo "FAIL  no $fn() in $SVC"; exit 1; }
	eval "$f"
done
sed -n '/^bg() {/,/^}/p' "$SVC" | grep -v '^[[:space:]]*#' | grep -qw nohup && bad "bg() still runs nohup" || ok "bg() runs no nohup"
sed -n '/^start_bt() {/,/^}/p' "$SVC" | grep -qw 'id' && bad "start_bt still runs id" || ok "start_bt runs no id"
RUN=$T/run; mkdir -p "$RUN"
say() { echo "$*" >> "$T/say"; }

# the daemon: sends itself HUP, then writes its pid; with HUP ignored it lives on to write it
bg d "$T/d.log" sh -c 'kill -HUP $$; echo $$ > "$1"; exec sleep 5' sh "$T/self"; rc=$?
i=0; while [ ! -s "$T/self" ] && [ "$i" -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
[ "$rc" = 0 ] && [ -s "$T/self" ] && [ "$(cat "$T/self")" = "$(pidf "$RUN/d.pid")" ] && alive d &&
	ok "bg: the daemon ignores HUP, its own pid is recorded, alive() sees it" ||
	bad "bg: rc=$rc self=$(cat "$T/self" 2>/dev/null) recorded=$(pidf "$RUN/d.pid")"
bg d "$T/d2.log" sleep 5; rc=$?
[ "$rc" = 1 ] && grep -q "^d already running (pid $(cat "$T/self"))$" "$T/say" && ok "bg: a running daemon is left alone (returns 1, says its pid)" || bad "bg twice: rc=$rc"
kill "$(pidf "$RUN/d.pid")" 2>/dev/null
# a command that is not there: the log says why, and it is not alive afterwards
bg e "$T/e.log" "$T/nothere"; i=0; while alive e && [ "$i" -lt 30 ]; do sleep 0.1; i=$((i + 1)); done
! alive e && [ -s "$T/e.log" ] && ok "bg: a missing program: the reason in its log, not alive" || bad "bg missing: $(cat "$T/e.log")"
# stdin from /dev/null, the start lock's fd 9 not inherited
exec 9> "$T/lock"
bg f "$T/f.log" sh -c 'read -r x || echo "eof"; { true >&9; } 2>/dev/null && echo "fd9 open" || echo "fd9 closed"'
i=0; while alive f && [ "$i" -lt 30 ]; do sleep 0.1; i=$((i + 1)); done
exec 9>&-
[ "$(cat "$T/f.log")" = "$(printf 'eof\nfd9 closed')" ] && ok "bg: stdin /dev/null, output in the log, fd 9 (the start lock) not passed on" || bad "bg fds: $(cat "$T/f.log")"

k=0 m=0
for u in $(cut -d: -f1 /etc/passwd | grep -v '^#' | head -n 20) avahi nosuchuser-xyz; do
	if id "$u" > /dev/null 2>&1; then w=1; else w=0; fi
	if user_known "$u"; then h=1; else h=0; fi
	if [ "$w" = "$h" ]; then k=$((k + 1)); else m=$((m + 1)); echo "  $u: id $w, here $h"; fi
done
[ "$m" = 0 ] && user_known root && ! user_known nosuchuser-xyz && ok "user_known = id for $k names (the users of /etc/passwd, avahi, an unknown one)" || bad "user_known differs from id"

# ---- Bluetooth diagnostics (btconf, btstamp, btmon_ring, the bluetoothd command line) ----
for fn in btconf btstamp btmon_ring; do
	f=$(sed -n "/^$fn() {/,/^}/p" "$SVC")
	[ -n "$f" ] || { echo "FAIL  no $fn() in $SVC"; exit 1; }
	eval "$f"
done
# btconf: the file's NAME=value lines are read (not sourced), an environment value wins, nothing set = off
BTDIAG=$T/bt-diag.conf
printf '# comment\nBT_DEBUG=1\nBT_BTMON=0\nBT_DEBUG_FILES=*src/a.c:*src/b.c\nBTX=$(touch %s/pwned)\n' "$T" > "$BTDIAG"
btconf
[ "$bt_debug" = 1 ] && [ "$bt_btmon" = 0 ] && [ "$bt_files" = '*src/a.c:*src/b.c' ] && [ ! -e "$T/pwned" ] && ok "btconf: reads BT_DEBUG, BT_BTMON and BT_DEBUG_FILES from the file, runs nothing in it" || bad "btconf: $bt_debug $bt_btmon $bt_files"
BT_BTMON=1; btconf; unset BT_BTMON
[ "$bt_btmon" = 1 ] && ok "btconf: an environment value wins over the file" || bad "btconf env: $bt_btmon"
unset BT_BTMON; BTDIAG=$T/none; btconf
[ -z "$bt_debug" ] && [ -z "$bt_btmon" ] && ok "btconf: no file: both off" || bad "btconf no file: $bt_debug $bt_btmon"
# the shipped file is on for this test build, and says how to turn it off
CONF=$HERE/files/etc/openp2000/bt-diag.conf
grep -q '^BT_DEBUG=1$' "$CONF" && grep -q '^BT_BTMON=1$' "$CONF" && grep -q 'release' "$CONF" && ok "bt-diag.conf: BT_DEBUG=1 and BT_BTMON=1 in this test build, with the release note" || bad "bt-diag.conf"
# the command line: debug only with BT_DEBUG=1, with the file patterns (BlueZ: --debug=PATTERN, ':' between), nothing else new
sed -n '/^start_bt() {/,/^}/p' "$SVC" | grep -q '\[ "\$bt_debug" = 1 \] && set -- "\$@" "--debug=' && grep -q "^BT_DEBUG_FILES_DEFAULT='\*src/adapter.c:\*src/device.c:\*src/profile.c" "$SVC" &&
	ok "start bt: bluetoothd gets --debug=<patterns> only when BT_DEBUG=1 (adapter, device, profile, agent, policy)" || bad "start_bt: debug option"
# btstamp: stamped lines, order kept, last line without newline kept, head and chunks rotated
BTLOG_T=$T/bt.log; BT_LOG_CAP=300
mkfifo "$T/fifo"
( btstamp "$T/fifo" "$BTLOG_T" ) < /dev/null > /dev/null 2>&1 &
i=0; while [ "$i" -lt 40 ]; do echo "bluetoothd[1]: line $i padding padding padding"; i=$((i + 1)); done > "$T/fifo"
printf 'last without newline' > "$T/fifo"
sleep 1
all=$(cat "$BTLOG_T.0" "$BTLOG_T.1" "$BTLOG_T" 2>/dev/null)
n=$(printf '%s\n' "$all" | grep -c -E '^[0-9]+\.[0-9]+ bluetoothd\[1\]: line [0-9]+ ')
[ "$(head -n 1 "$BTLOG_T.0" | sed 's/^[0-9.]* //')" = "bluetoothd[1]: line 0 padding padding padding" ] && [ -s "$BTLOG_T.1" ] && grep -q '^[0-9.]* last without newline$' "$BTLOG_T" &&
	[ "$(wc -c < "$BTLOG_T")" -lt 400 ] && [ "$(wc -c < "$BTLOG_T.0")" -lt 400 ] && ! printf '%s\n' "$all" | grep -q -v -E '^[0-9]+\.[0-9]+ ' &&
	ok "btstamp: every line has its uptime in front; the log is capped, the head (.0) stays, the previous chunk (.1) and the current one follow" || bad "btstamp: $n lines, $(ls -l "$T"/bt.log* | wc -l) files: $(cat "$BTLOG_T.0" | head -3)"
[ -n "$(printf '%s\n' "$all" | grep -E 'line 39 ')" ] && ok "btstamp: the newest line is kept" || bad "btstamp: newest line lost"
# btmon_ring: two files used in turn, the older emptied when its turn comes, a btmon that dies is not restarted for ever
mkdir -p "$T/fakebin" "$T/ring"
cat > "$T/fakebin/btmon" <<'FAKE_EOF'
#!/bin/sh
# btmon -w FILE: 100 bytes every 0.05 s until killed
[ "$1" = -w ] || exit 2
while :; do printf '%0100d' 0 >> "$2"; sleep 0.05; done
FAKE_EOF
chmod +x "$T/fakebin/btmon"
( PATH="$T/fakebin:$PATH"; BTMON_DIR=$T/ring BTMON_MAX=3000 BTMON_POLL=0.2; btmon_ring ) > /dev/null 2>&1 &
RP=$!
sleep 5; kill "$RP" 2>/dev/null; pkill -f "$T/fakebin/btmon" 2>/dev/null; wait "$RP" 2>/dev/null
sa=$(wc -c < "$T/ring/btmon-a.snoop"); sb=$(wc -c < "$T/ring/btmon-b.snoop")
[ "$sa" -gt 0 ] && [ "$sb" -gt 0 ] && [ "$sa" -le 2200 ] && [ "$sb" -le 2200 ] && ok "btmon_ring: both files in use, each at most about half of BTMON_MAX ($sa and $sb bytes of 3000)" || bad "btmon_ring: sizes $sa $sb"
[ "$(stat -c %a "$T/ring/btmon-a.snoop" 2>/dev/null || stat -f %Lp "$T/ring/btmon-a.snoop")" = 600 ] && ok "btmon_ring: the files are mode 0600" || bad "btmon_ring: mode"
printf '#!/bin/sh\nexit 1\n' > "$T/fakebin/btmon"
t0=$(date +%s)
( PATH="$T/fakebin:$PATH"; BTMON_DIR=$T/ring BTMON_MAX=3000 BTMON_POLL=0.1; sleep() { :; }; btmon_ring ) > /dev/null 2>&1 &
RP=$!; i=0; while kill -0 "$RP" 2>/dev/null && [ "$i" -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
kill -0 "$RP" 2>/dev/null && { kill "$RP" 2>/dev/null; bad "btmon_ring: a btmon that exits at once is restarted for ever"; } || ok "btmon_ring: a btmon that exits at once is given up after 5 tries"
# start btlog: off without BT_BTMON=1 (--if-enabled), and no btmon in the image is said, not an error
sed -n '/^start_btlog() {/,/^}/p' "$SVC" | grep -q 'if-enabled.*bt_btmon.*!= 1.*off' && sed -n '/^start_btlog() {/,/^}/p' "$SVC" | grep -q 'command -v btmon' &&
	ok "start btlog: --if-enabled starts nothing unless BT_BTMON=1; a missing btmon is reported and skipped" || bad "start_btlog guards"
grep -q 'btlog_late' "$HERE/files/usr/local/sbin/openp2000-carplay" && sed -n '/^btlog_late() {/,/^}/p' "$HERE/files/usr/local/sbin/openp2000-carplay" | grep -q 'nice -n 10' &&
	sed -n '/^btlog_late() {/,/^}/p' "$HERE/files/usr/local/sbin/openp2000-carplay" | grep -q 'autostart done' && ok "openp2000-carplay: the trace starts after the autostart is done, niced, in a waiter that exists only when BT_BTMON=1" || bad "btlog_late"

[ "$fails" = 0 ] && echo "all checks pass" || echo "$fails check(s) failed"
exit "$fails"
