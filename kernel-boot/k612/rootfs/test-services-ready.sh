#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# test-services-ready.sh - offline checks of openp2000-services' ready(): the wait for a daemon's
# bus name asks D-Bus (a dbus-send each time) only once the daemon has logged its first line, or
# once a second; it stays bounded and still reports exited / not ready. ready() is taken from the
# script as it is; the clock is the poll count (sleep is a stub), nothing is started.
#   sh kernel-boot/k612/rootfs/test-services-ready.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
SVC=$HERE/files/usr/local/sbin/openp2000-services
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
fails=0
ok() { echo "ok    $*"; }
bad() { echo "FAIL  $*"; fails=$((fails + 1)); }

f=$(sed -n '/^ready() {/,/^}/p' "$SVC")
[ -n "$f" ] || { echo "FAIL  no ready() in $SVC"; exit 1; }
eval "$f"
RUN=$T/run; mkdir -p "$RUN"
say() { :; }
stamp() { echo "$POLL $*" >> "$T/stamps"; }
pidf() { echo 1; }
# the daemon: alive until poll DIE; its log gets a line at poll LOGAT, its name at poll NAMEAT
alive() { [ "$POLL" -lt "$DIE" ]; }
sleep() {
	POLL=$((POLL + 1))
	[ "$POLL" -ge "$LOGAT" ] && echo "bluetoothd[99]: Bluetooth daemon 5.82" > "$T/d.log"
	return 0
}
has_name() { ASKED=$((ASKED + 1)); [ "$POLL" -ge "$NAMEAT" ]; }
# case LOGAT NAMEAT DIE MAX [log]: run ready, leave POLL, ASKED, RC and the stamps
case_() {
	POLL=0 ASKED=0 LOGAT=$1 NAMEAT=$2 DIE=$3; : > "$T/d.log"; : > "$T/stamps"
	[ "$LOGAT" != 0 ] || echo "bluetoothd[99]: Bluetooth daemon 5.82" > "$T/d.log"
	ready d "$T/d.log" 'has_name org.bluez' "$4" ${5:-}; RC=$?
	ST=$(tr '\n' '|' < "$T/stamps")
}
never=100000

case_ 31 34 "$never" 50 log
[ "$RC" = 0 ] && [ "$ST" = "31 d logging|34 d ready|" ] && [ "$ASKED" = 7 ] &&
	ok "log at 3.1 s, name 0.3 s later: ready at once; 7 D-Bus questions (3 once a second, 4 after the line), not 35" ||
	bad "log then name: rc=$RC stamps=$ST asked=$ASKED"
case_ 31 34 "$never" 50
[ "$RC" = 0 ] && [ "$ST" = "34 d ready|" ] && [ "$ASKED" = 35 ] &&
	ok "without 'log' (PipeWire's socket tests): the test runs at every poll as before" || bad "ungated: rc=$RC stamps=$ST asked=$ASKED"
case_ "$never" 25 "$never" 50 log
[ "$RC" = 0 ] && [ "$ST" = "29 d ready|" ] && [ "$ASKED" = 3 ] &&
	ok "a daemon that logs nothing: still found, at most 1 s late (once a second)" || bad "silent daemon: rc=$RC stamps=$ST asked=$ASKED"
case_ 3 "$never" "$never" 50 log
[ "$RC" = 0 ] && [ "$ST" = "3 d logging|50 d not ready|" ] && [ "$POLL" = 50 ] &&
	ok "name never taken: 'not ready' after the same 5 s bound" || bad "never ready: rc=$RC stamps=$ST polls=$POLL"
case_ "$never" "$never" 12 50 log
[ "$RC" = 1 ] && [ "$ST" = "12 d exited (see $T/d.log)|" ] && [ ! -e "$RUN/d.pid" ] &&
	ok "the daemon exits: 'exited' at once, as before" || bad "exit: rc=$RC stamps=$ST"
case_ 0 0 "$never" 50 log
[ "$RC" = 0 ] && [ "$ST" = "0 d logging|0 d ready|" ] && [ "$ASKED" = 1 ] &&
	ok "already up: one question, no wait" || bad "already up: rc=$RC stamps=$ST asked=$ASKED"
grep -q "ready bluetoothd /tmp/bluetoothd.log 'has_name org.bluez' 50 log$" "$SVC" &&
	grep -q "ready avahi /tmp/avahi-daemon.log 'has_name org.freedesktop.Avahi' 50 log$" "$SVC" &&
	ok "start bt waits for bluetoothd and avahi this way" || bad "start bt does not use the log gate"
[ "$fails" = 0 ] && echo "all checks pass" || echo "$fails check(s) failed"
exit "$fails"
