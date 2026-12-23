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
exec 9> "$T/lock" 7> "$T/lock7"
bg f "$T/f.log" sh -c 'read -r x || echo "eof"; { true >&9; } 2>/dev/null && echo "fd9 open" || echo "fd9 closed"; { true >&7; } 2>/dev/null && echo "fd7 open" || echo "fd7 closed"'
i=0; while alive f && [ "$i" -lt 30 ]; do sleep 0.1; i=$((i + 1)); done
exec 9>&- 7>&-
[ "$(cat "$T/f.log")" = "$(printf 'eof\nfd9 closed\nfd7 closed')" ] && ok "bg: stdin /dev/null, output in the log, fd 9 (the start lock) and fd 7 (bluetoothd's log pipe) not passed on" || bad "bg fds: $(cat "$T/f.log")"
# bluetoothd ignores SIGPIPE (a log pipe whose reader died must not end it); other daemons keep the default
bg bluetoothd "$T/p1.log" sh -c 'kill -PIPE $$; echo survived; exec sleep 1'; sleep 0.5
grep -q '^survived$' "$T/p1.log" && ok "bg: bluetoothd starts with SIGPIPE ignored" || bad "bg: bluetoothd and SIGPIPE: $(cat "$T/p1.log")"
pkill -P $$ -x sleep 2>/dev/null; rm -f "$RUN/bluetoothd.pid"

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
grep -q '^BT_DEBUG=0$' "$CONF" && grep -q '^BT_BTMON=0$' "$CONF" && grep -q 'TESTERS.md' "$CONF" && ok "bt-diag.conf: BT_DEBUG=0 and BT_BTMON=0 in release images, with the note on how to switch them on" || bad "bt-diag.conf"
# the command line: debug only with BT_DEBUG=1, with the file patterns (BlueZ: --debug=PATTERN, ':' between)
sed -n '/^start_bluetoothd() {/,/^}/p' "$SVC" | grep -q '\[ "\$bt_debug" = 1 \] && btd_dbg="--debug=' && grep -q "^BT_DEBUG_FILES_DEFAULT='\*src/adapter.c:\*src/device.c:\*src/profile.c" "$SVC" &&
	ok "start bt: bluetoothd gets --debug=<patterns> only when BT_DEBUG=1 (adapter, device, profile, agent, policy)" || bad "start_bluetoothd: debug option"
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
# start_bluetoothd / bluetoothd_ready with a stand-in bluetoothd (the real function text from the script)
for fn in ready stamp start_bluetoothd bluetoothd_ready; do
	f=$(sed -n "/^$fn() {/,/^}/p" "$SVC"); [ -n "$f" ] || { echo "FAIL  no $fn() in $SVC"; exit 1; }
	eval "$f"
done
eval "$(sed -n '/^btstamp() {/,/^}/p' "$SVC" | sed '1s/btstamp/real_btstamp/')"
btstamp() { sh -c 'echo $PPID' > "$T/rpid"; real_btstamp "$@"; }
has_name() { [ -e "$T/up" ]; }
TIMES=$T/times; BTLOG=$T/btd/bluetoothd.log; mkdir -p "$T/btd"; BT_LOG_CAP=1000000
BTDIAG=$T/bt-diag-d.conf; printf 'BT_DEBUG=1\n' > "$BTDIAG"; BT_DEBUG_FILES_DEFAULT='*src/adapter.c:*src/device.c'
cat > "$T/fakebtd" <<'FAKE_EOF'
#!/bin/sh
# stand-in bluetoothd: refuses --debug when $T/refuse exists; writes its arguments; then lives on
echo "args: $*" > "$T/btd-args"
for a; do case $a in --debug=*) [ -e "$T/refuse" ] && { echo "bluetoothd[1]: Unknown option $a"; exit 1; } ;; esac; done
echo "bluetoothd[1]: Bluetooth daemon 5.82"
: > "$T/up"
[ -e "$T/burst" ] || exec sleep 20
sleep 1
i=0; while [ "$i" -lt 3000 ]; do echo "bluetoothd[1]: padding padding padding padding padding padding $i" >&2 || echo "write failed" > "$T/wfail"; i=$((i + 1)); done
echo finished > "$T/fin"
exec sleep 20
FAKE_EOF
chmod +x "$T/fakebtd"; export T; BLUETOOTHD=$T/fakebtd
stopfake() { p=$(pidf "$RUN/bluetoothd.pid"); [ -n "$p" ] && kill "$p" 2>/dev/null; rm -f "$RUN/bluetoothd.pid" "$T/up"; sleep 0.3; }
# 1. debug accepted: one start, the option on the command line, the log stamped
exec 7>&-
start_bluetoothd; bluetoothd_ready; exec 7>&-; sleep 0.5
grep -q -- '--debug=\*src/adapter.c:\*src/device.c' "$T/btd-args" && alive bluetoothd && grep -q '^[0-9.]* bluetoothd\[1\]: Bluetooth daemon 5.82$' "$BTLOG" &&
	ok "start_bluetoothd: BT_DEBUG=1 starts bluetoothd with --debug=<patterns>; its log has the uptime in front" || bad "start_bluetoothd debug: $(cat "$T/btd-args") / $(cat "$BTLOG" 2>/dev/null)"
stopfake
# 2. bluetoothd refuses the debug option and exits at once: it is started again without, same log
touch "$T/refuse"; : > "$T/say"
start_bluetoothd; bluetoothd_ready; exec 7>&-; sleep 0.5
if alive bluetoothd && ! grep -q -- '--debug' "$T/btd-args" && grep -q 'Unknown option' "$BTLOG" && grep -q 'Bluetooth daemon 5.82' "$BTLOG" && grep -q 'starting it again without debug' "$T/say" && grep -q 'bluetoothd debug off' "$T/times"; then
	ok "bluetoothd_ready: a bluetoothd that exits on the debug option is started again without it (Bluetooth does not depend on the switch)"
else bad "fallback: alive=$(alive bluetoothd && echo y) args=$(cat "$T/btd-args") say=$(cat "$T/say") log=$(cat "$BTLOG") times=$(cat "$T/times")"; fi
stopfake; rm -f "$T/refuse"
# 3. the reader of the log dies while bluetoothd writes: bluetoothd neither stalls nor dies
touch "$T/burst"; rm -f "$T/fin" "$T/wfail"
start_bluetoothd; b=$?
i=0; while [ ! -e "$T/up" ] && [ "$i" -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
bluetoothd_ready; exec 7>&-
kill -9 "$(cat "$T/rpid")" 2>/dev/null; sleep 0.2
i=0; while [ ! -e "$T/fin" ] && [ "$i" -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
[ -e "$T/fin" ] && alive bluetoothd && ok "bluetoothd: with the log's reader dead, 3000 lines (200 KB) are written without a stall or a SIGPIPE death (finished in $((i / 10)) s)" || bad "reader death: fin=$(ls "$T/fin" 2>&1) alive=$(alive bluetoothd && echo y)"
stopfake; rm -f "$T/burst"
# 4. no FIFO can be made: bluetoothd writes the log file itself
mkdir -p "$T/btd2"; BTLOG=$T/btd2/bluetoothd.log; rm -f "$RUN/bluetoothd.fifo"; mkfifo() { return 1; }
start_bluetoothd; bluetoothd_ready; exec 7>&-; sleep 0.3
unset -f mkfifo
alive bluetoothd && grep -q '^bluetoothd\[1\]: Bluetooth daemon 5.82$' "$BTLOG" && ok "start_bluetoothd: no FIFO: bluetoothd still starts and writes the log file itself" || bad "no fifo: $(cat "$BTLOG" 2>&1)"
stopfake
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

# ---- PipeWire's main threads back to module-rt's -11 once the start is over (pw_renice_late) ----
# (research/call-audio-choppy-20261222.md) The waiter, renice and the autostart check are the
# script's own functions; stand-in daemons are sleeps started at nice 5, and a value a user may
# set (8, a higher nice) stands for -11, which needs root.
CPL=$HERE/files/usr/local/sbin/openp2000-carplay
[ "$(sed -n '/^autostart_running() {/,/^}/p' "$SVC")" = "$(sed -n '/^autostart_running() {/,/^}/p' "$CPL")" ] &&
	ok "autostart_running: the same function as openp2000-carplay's (tested in test-carplay-start.sh)" || bad "autostart_running differs from openp2000-carplay's"
for fn in autostart_running nice_of pw_renice pw_renice_late; do
	f=$(sed -n "/^$fn() {/,/^}/p" "$SVC"); [ -n "$f" ] || { echo "FAIL  no $fn() in $SVC"; exit 1; }
	eval "$f"
done
sed -n '/^pw_renice() {/,/^}/p' "$SVC" | grep -q 'renice "\$NICE_PW_RUN" -p "\$p_"' && ! sed -n '/^pw_renice() {/,/^}/p' "$SVC" | grep -q 'renice -n' &&
	ok "pw_renice: the value first, no -n (absolute in util-linux and BusyBox; BusyBox's -n is relative)" || bad "pw_renice renice form"
grep -q '^NICE_PW_RUN=${OPENP2000_NICE_PW_RUN:--11}$' "$SVC" && grep -q '^PW_RENICE_DELAY=${OPENP2000_PW_RENICE_DELAY:-20}$' "$SVC" &&
	sed -n '/^start_audio() {/,/^}/p' "$SVC" | grep -q 'pw_renice_late' && sed -n '/^stop() {/,/^}/p' "$SVC" | grep -q 'for n in pw-renice ' &&
	ok "defaults -11 after 20 s; start audio schedules the waiter, stop ends it" || bad "pw_renice_late defaults or wiring"
# (ps where there is one; else field 19 of /proc/PID/stat by awk: the stand-ins' names have no spaces)
ni_ps() { if command -v ps > /dev/null 2>&1; then ps -o ni= -p "$1" 2>/dev/null | tr -d ' '; else awk '{ print $19 }' "/proc/$1/stat" 2>/dev/null; fi; }
RUN=$T/pwrun; mkdir -p "$RUN"; TIMES=$T/pwtimes
nice -n 5 sleep 60 & echo $! > "$RUN/pipewire.pid"
nice -n 5 sleep 60 & echo $! > "$RUN/pipewire-pulse.pid"
nice -n 5 sleep 60 & wp=$!
sleep 0.3
pw=$(pidf "$RUN/pipewire.pid"); pp=$(pidf "$RUN/pipewire-pulse.pid")
[ "$(ni_ps "$pw")" = 5 ] && [ "$(ni_ps "$pp")" = 5 ] || bad "stand-ins not at nice 5: $(ni_ps "$pw") $(ni_ps "$pp")"
NICE_PW=5 NICE_PW_RUN=5 PW_RENICE_DELAY=0
pw_renice_late; ! alive pw-renice && [ ! -e "$RUN/pw-renice.pid" ] && ok "pw_renice_late: no waiter when the value after the start is the start's" || bad "waiter with equal nice values"
NICE_PW_RUN=8
printf '3.02 autostart start 6.12\n9.1 services audio up\n' > "$TIMES"
pw_renice_late; w1=$(pidf "$RUN/pw-renice.pid")
pw_renice_late; w2=$(pidf "$RUN/pw-renice.pid")
alive pw-renice && [ "$w1" = "$w2" ] && ok "pw_renice_late: one waiter (a second start finds it and starts none)" || bad "waiters: '$w1' '$w2'"
sleep 2
[ "$(ni_ps "$pw")" = 5 ] && [ "$(ni_ps "$pp")" = 5 ] && alive pw-renice && ok "while the autostart runs: nothing reniced yet, the waiter waits" || bad "reniced during the autostart: $(ni_ps "$pw") $(ni_ps "$pp")"
echo '28.4 autostart done 0' >> "$TIMES"
i=0; while alive pw-renice && [ "$i" -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
[ "$(ni_ps "$pw")" = 8 ] && [ "$(ni_ps "$pp")" = 8 ] && [ "$(ni_ps "$wp")" = 5 ] && ! alive pw-renice && [ ! -e "$RUN/pw-renice.pid" ] &&
	ok "after the autostart's done: pipewire and pipewire-pulse at the new value, the third daemon untouched, the waiter gone" ||
	bad "after done: pipewire $(ni_ps "$pw") pulse $(ni_ps "$pp") other $(ni_ps "$wp"), waiter $(pidf "$RUN/pw-renice.pid")"
grep -q ' services pipewire main thread at nice ' "$TIMES" && grep -q ' services pipewire-pulse main thread at nice ' "$TIMES" && grep -q ' services pipewire renice to 8 scheduled$' "$TIMES" &&
	ok "timing record: the scheduling and each renice (with the value read back)" || bad "timing record: $(cat "$TIMES" | tr '\n' '|')"
if [ -r "/proc/$pw/stat" ]; then
	[ "$(nice_of "$pw")" = 8 ] && [ "$(nice_of $$)" = "$(ni_ps $$)" ] && ok "nice_of reads /proc/PID/stat as ps does" || bad "nice_of: $(nice_of "$pw") / $(nice_of $$) vs $(ni_ps $$)"
else
	[ "$(nice_of "$pw")" = '?' ] && ok "nice_of without /proc: ? (no error)" || bad "nice_of without /proc: $(nice_of "$pw")"
fi
# a daemon that is gone is skipped, and the renice never fails the caller
kill "$pp" 2>/dev/null; wait "$pp" 2>/dev/null
NICE_PW_RUN=9; ( pw_renice ); rc=$?
[ "$rc" = 0 ] && [ "$(ni_ps "$pw")" = 9 ] && ok "pw_renice: a daemon that has exited is skipped, exit 0" || bad "pw_renice with one daemon gone: rc $rc, $(ni_ps "$pw")"
# no autostart line at all (a start by hand): only the delay
rm -f "$TIMES"; NICE_PW_RUN=10 PW_RENICE_DELAY=1
pw_renice_late; i=0; while alive pw-renice && [ "$i" -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
[ "$(ni_ps "$pw")" = 10 ] && [ "$i" -ge 8 ] && ok "no autostart (start by hand): reniced after the delay alone" || bad "start by hand: $(ni_ps "$pw") after $i tenths"
kill "$pw" "$wp" 2>/dev/null; wait 2>/dev/null

[ "$fails" = 0 ] && echo "all checks pass" || echo "$fails check(s) failed"
exit "$fails"
