#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# flash-census-test.sh K612_DIR - offline checks of the flash marks (fm_note in p2000-autostart, openp2000-services
# and openp2000-carplay; the first-picture watcher of the autostart), on a fake /proc in a temporary directory.
# The diag.sh side (flash-marks.txt, flash-reads.txt, page-census.txt) is in wifi-test.sh, the census tool in
# tools/pagecensus-test.sh. TESTSH=busybox-sh runs the shell under test (default sh). Prints "ok:"/"FAIL:"
# lines; exit status = failures.
set -u
K=$1
SH=$(command -v ${TESTSH:-sh})
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
fails=0
ok() { echo "ok: flash marks: $*"; }
bad() { echo "FAIL: flash marks: $*"; fails=$((fails + 1)); }
AS=$K/install/p2000-autostart SV=$K/rootfs/files/usr/local/sbin/openp2000-services CP=$K/rootfs/files/usr/local/sbin/openp2000-carplay
blk() { sed -n '/^# ---- flash marks begin/,/^# ---- flash marks end/p' "$1"; }

# the same text in the three scripts
blk "$AS" > "$T/b1"; blk "$SV" > "$T/b2"; blk "$CP" > "$T/b3"
[ -s "$T/b1" ] && cmp -s "$T/b1" "$T/b2" && cmp -s "$T/b1" "$T/b3" && ok "the fm_note block is the same text in the install autostart, openp2000-services and openp2000-carplay ($(wc -l < "$T/b1" | tr -d ' ') lines)" || bad "the three copies differ"
# mark() of the install autostart: no flash-mark code inside it (the shared one stays as it is)
sed -n '/^mark() {/,/^}/p' "$AS" | grep -q 'fm_note\|flash' && bad "mark() has flash-mark code" || ok "mark() is untouched: no flash-mark code inside it"

# the fake /proc
P=$T/proc; mkdir -p "$P"
echo "12.34 40.00" > "$P/uptime"
printf '   8       0 sda 1 0 2 3 4 0 5 6\n  31       6 mtdblock6 120 0 9600 40 0 0 0 0\n 252       0 ubiblock0_0 33 0 9000 33 0 0 0 0\n' > "$P/diskstats"
printf 'cpu  1000 0 1500 3000 300 5 40 0 0 0\ncpu0 1000 0 1500 3000 300 5 40 0 0 0\n' > "$P/stat"
{ echo "nr_free_pages 9"; echo "pgpgin 4200"; echo "pgpgout 90"; echo "pgfault 12345"; echo "pgmajfault 77"; echo "pgsteal_kswapd 5"; } > "$P/vmstat"
pst() { mkdir -p "$P/$1"; echo "$1 ($2) S $3 1 1 0 -1 4194560 10 0 0 0 $4 $5 0 0 20 0 1 0 100 1000 100" > "$P/$1/stat"; }
pst 2 kthreadd 0 99 99; pst 10 kworker/u2:1 2 5 7; pst 11 kworker/0:1 2 50 50; pst 12 ubiblock0_0 2 3 1; pst 13 livi-core 1 400 400
SUB="s#/proc#$P#g"
run() {	# run LABEL ...: the block (paths of /proc moved to the fake) and then the commands
	{ sed "$SUB" "$T/b1"; echo "$2"; } > "$T/run.sh"
	FM=$T/fm.txt PATH=${3:-$PATH} $SH -c ". $T/run.sh; $1"
}
rm -f "$T/fm.txt" "$T/fm.pids"
run 'fm_note first' ''
[ "$(cat "$T/fm.txt")" = "12.34 first 9000 33 4200 77 1500 300 16" ] && ok "one line: uptime, what, ubiblock sectors and ms, pgpgin, pgmajfault, system and iowait ticks, kernel-thread ticks (only kworker/u*, ubi*, mtd*, kswapd* of ppid 2: 16)" || bad "line: $(cat "$T/fm.txt" 2>&1)"
[ "$(cat "$T/fm.pids")" = " 10 12" ] && ok "the kernel threads are listed once ($(cat "$T/fm.pids"))" || bad "pid list '$(cat "$T/fm.pids" 2>&1)'"
# a new reader thread: not in the cached list at an ordinary mark, in it after "livi-started"
pst 15 kworker/u2:3 2 10 10
run 'fm_note again' ''
tail -n 1 "$T/fm.txt" | grep -q ' again .* 16$' && ok "an ordinary mark uses the cached list (no scan)" || bad "cached: $(tail -n 1 "$T/fm.txt")"
run 'fm_note livi-started' ''
tail -n 1 "$T/fm.txt" | grep -q ' livi-started .* 36$' && ok "livi-started lists the kernel threads again (a new reader, 16 + 20 ticks)" || bad "rescan: $(tail -n 1 "$T/fm.txt")"
# no ubiblock device, no stat: the fields say "-"
grep -v ubiblock "$P/diskstats" > "$P/d.new"; mv "$P/d.new" "$P/diskstats"; rm -f "$T/fm.pids"
run 'fm_note nodisk' ''
tail -n 1 "$T/fm.txt" | grep -q '^12.34 nodisk - - 4200 77 1500 300 ' && ok "no ubiblock device: sectors and ms are -" || bad "nodisk: $(tail -n 1 "$T/fm.txt")"
# no program is started: the function works with an empty PATH (builtins only)
n0=$(wc -l < "$T/fm.txt" | tr -d ' ')
run 'fm_note nopath' '' /nonexistent
[ "$(wc -l < "$T/fm.txt" | tr -d ' ')" = $((n0 + 1)) ] && ok "works with PATH empty: only shell builtins, no program is started" || bad "needs a program"
# without FM it does nothing; into an unwritable place it fails quietly and returns 0
{ sed "$SUB" "$T/b1"; } > "$T/run2.sh"
out=$(FM= $SH -c ". $T/run2.sh; fm_note x; echo rc=\$?" 2>&1); [ "$out" = "rc=0" ] && ok "FM empty: nothing written, no output, exit 0" || bad "FM empty: $out"
out=$(FM=/nonexistent/dir/fm.txt $SH -c ". $T/run2.sh; fm_note x; echo rc=\$?" 2>&1); [ "$out" = "rc=0" ] && ok "an unwritable file: no output, exit 0" || bad "unwritable: $out"
out=$(FM=$T/fm.txt $SH -c "set -u; . $T/run2.sh; fm_note underset; echo rc=\$?" 2>&1); [ "$out" = "rc=0" ] && ok "runs under set -u (as the scripts do)" || bad "set -u: $out"

# the stamps of the two root scripts call it at the right steps, and only there
for w in SV CP; do
	eval f=\$$w
	sed -n '/^stamp() {/,/^}/p' "$f" > "$T/stamp-$w.sh"
done
sk() {	# sk WHICHSCRIPT STAMP...
	rm -f "$T/t.times" "$T/fm.txt" "$T/fm.pids"
	sc=$1; shift
	{ sed "$SUB" "$T/b1"; cat "$T/stamp-$sc.sh"; for a in "$@"; do echo "stamp \"$a\""; done; } > "$T/s.sh"
	TIMES=$T/t.times FM=$T/fm.txt $SH -c ". $T/s.sh"
}
sk SV "bt start" "bt up" "web start" "audio start" "audio up"
[ "$(awk '{print $2}' "$T/fm.txt" | tr '\n' ' ')" = "services-bt-up audio-up " ] && [ "$(wc -l < "$T/t.times" | tr -d ' ')" = 5 ] && ok "openp2000-services: marks at bt up and audio up only; the timing record has all 5 lines" || bad "services stamps: $(cat "$T/fm.txt" 2>&1)"
sk CP "start" "core start" "core running, socket up" "web scheduled"
[ "$(awk '{print $2}' "$T/fm.txt" | tr '\n' ' ')" = "carplay-start core-running " ] && [ "$(wc -l < "$T/t.times" | tr -d ' ')" = 4 ] && ok "openp2000-carplay: marks at start and core running only; the timing record has all 4 lines" || bad "carplay stamps: $(cat "$T/fm.txt" 2>&1)"
grep -q '^FM=${OPENP2000_FLASH_MARKS:-${TIMES%/\*}/flash-marks.txt}$' "$SV" && grep -q '^FM=${OPENP2000_FLASH_MARKS:-${TIMES%/\*}/flash-marks.txt}$' "$CP" && ok "both scripts write beside the timing record (the root's /run/flash-marks.txt)" || bad "FM default"

# the first-picture watcher of the autostart
{ sed "$SUB" "$T/b1"; sed -n '/^FM_PICTURE_STEPS=/,/^}/p' "$AS"; } > "$T/w.sh"
[ -s "$T/w.sh" ] && grep -q '^fm_picture_watch() {' "$T/w.sh" || bad "watcher not found"
W=$T/wroot; mkdir -p "$W"; rm -f "$T/fm.txt" "$T/fm.pids"
wr() { FM=$T/fm.txt ROOT=$W FM_PICTURE_STEPS=${S:-1800} FM_PICTURE_AFTER=${A:-1} $SH -c ". $T/w.sh; $1"; }
# no runtime directory: no loop at all
out=$(wr 'fm_picture_watch; mkdir -p "$ROOT/run/user/0/livi"; echo 1 > "$ROOT/run/user/0/livi/picture-main"; sleep 1.5; echo "end"' 2>&1); [ ! -s "$T/fm.txt" ] && [ "$out" = end ] && ok "without LIVI's runtime directory the watcher does not start (a picture file made afterwards gets no mark)" || bad "no dir: $out $(cat "$T/fm.txt" 2>&1)"
rm -f "$W/run/user/0/livi/picture-main"
# the picture appears after ~1 s: two marks, the second A seconds later; the call returns at once and holds no output
t0=$(date +%s)
out=$(wr '( sleep 1; echo 21560 > "$ROOT/run/user/0/livi/picture-main" ) > /dev/null 2>&1 & fm_picture_watch; echo returned' 2>&1)
t1=$(date +%s)
[ "$out" = returned ] && [ $((t1 - t0)) -le 1 ] && ok "fm_picture_watch returns at once and the command substitution is not held open by it" || bad "held: '$out' after $((t1 - t0)) s"
sleep 4
[ "$(awk '{print $2}' "$T/fm.txt" | tr '\n' ' ')" = "first-picture picture-plus-10s " ] && ok "the picture file shows up: marks first-picture and, A seconds later, picture-plus-10s" || bad "picture marks: $(cat "$T/fm.txt" 2>&1)"
# the picture never comes: the loop ends by itself after its steps
rm -f "$T/fm.txt" "$W/run/user/0/livi/picture-main"
cat > "$T/n.sh" <<EOT
. $T/w.sh
fm_picture_watch
pid=\$!
sleep 0.2; kill -0 \$pid 2>/dev/null && echo alive
sleep 2; kill -0 \$pid 2>/dev/null && echo still || echo gone
EOT
out=$(FM=$T/fm.txt ROOT=$W FM_PICTURE_STEPS=3 $SH "$T/n.sh" 2>&1 | tr '\n' ' ')
[ "$out" = "alive gone " ] && [ ! -s "$T/fm.txt" ] && ok "no picture: the loop ends by itself after FM_PICTURE_STEPS steps and writes nothing" || bad "never: '$out' $(cat "$T/fm.txt" 2>&1)"
grep -q 'sleep 0.5' "$AS" && grep -q 'FM_PICTURE_STEPS:-1800' "$AS" && ok "the real watcher polls every 0.5 s and gives up after 1800 steps (15 minutes)" || bad "watcher constants"
# main(): the marks and the watcher are called at the milestones
grep -q 'fm_note autostart-start' "$AS" && grep -q 'fm_note livi-started; fm_picture_watch' "$AS" && grep -q 'fm_note autostart-done' "$AS" && ok "main() marks autostart-start, livi-started (and starts the watcher) and autostart-done" || bad "main marks"
echo "$fails failed"
exit "$fails"
