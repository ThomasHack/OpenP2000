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

[ "$fails" = 0 ] && echo "all checks pass" || echo "$fails check(s) failed"
exit "$fails"
