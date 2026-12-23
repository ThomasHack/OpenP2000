#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# diag-audio-test.sh K612_DIR - offline check of diag.sh's audio section (diag_audio, audio.txt):
# a fake /proc (two reads of the thread stats with a clock that advances between them), fake logs,
# ALSA PCM files, a fake pw-top and iw, and a fake core log. Checks that each part is captured, that
# Wi-Fi station addresses become sta1/sta2 and no address or planted secret reaches the text, and that
# a bare tree (nothing present) does not break it. Not part of the initramfs. Prints "ok:"/"FAIL:" lines.
set -u
export LC_ALL=C
K=$1
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
fails=0
ok() { echo "ok: $*"; }
bad() { echo "FAIL: $*"; fails=$((fails + 1)); }
R=$T/r
mkdir -p "$R/proc" "$R/newroot/tmp" "$R/newroot/run/user/0" "$R/diag" "$R/bin"
# a 52-field stat line: tid (comm) S ppid ... utime(14) stime(15) ... nice(19) ... rt_priority(40) policy(41)
pst() { # pid tid comm utime stime nice rtprio policy
	mkdir -p "$R/proc/$1/task/$2"
	echo "$2 ($3) S 1 1 1 0 -1 4194560 0 0 0 0 $4 $5 0 0 20 $6 1 0 100 1000 100 1 1 1 0 0 0 0 0 0 0 0 0 0 17 0 $7 $8 0 0 0" > "$R/proc/$1/task/$2/stat"
}
world() {
	pst 100 100 pipewire 500 100 -11 0 0; pst 100 101 data-loop.0 800 50 -11 20 1; pst 100 102 module-rt 0 0 0 0 0
	pst 200 200 wireplumber 100 10 5 0 0; pst 300 300 livi-core 900 200 0 0 0; pst 300 301 tokio-rt-worker 300 100 0 0 0
	pst 400 400 sshd 5 5 0 0 0; pst 3 3 ksoftirqd/0 50 0 0 0 0
	printf 'cpu  1000 0 500 3000 20 5 40 0 0 0\ncpu0 1000 0 500 3000 20 5 40 0 0 0\n' > "$R/proc/stat"
	mkdir -p "$R/proc/asound/card0/pcm0p/sub0" "$R/proc/net"
	echo "state: RUNNING" > "$R/proc/asound/card0/pcm0p/sub0/status"
	echo "RATE: 16000" > "$R/proc/asound/card0/pcm0p/sub0/hw_params"
	echo "avail_min: 256" > "$R/proc/asound/card0/pcm0p/sub0/sw_params"
	printf '                    CPU0\n          HI:          0\n       NET_RX:        120\n' > "$R/proc/softirqs"
	printf 'Udp: InDatagrams NoPorts InErrors OutDatagrams RcvbufErrors SndbufErrors\nUdp: 10 0 3 20 3 0\nTcp: 1\n' > "$R/proc/net/snmp"
	printf '  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode ref pointer drops\n  1: 0100007F:1F90 00000000:0000 07 00000000:00000000 00:00000000 00000000 0 0 1 2 00000000 0\n  2: 0100007F:1F91 00000000:0000 07 00000000:00000200 00:00000000 00000000 0 0 1 2 00000000 7\n' > "$R/proc/net/udp"
	echo "[pw] xrun count 3 for aa_bb_cc_dd_ee_ff" > "$R/newroot/tmp/pipewire.log"
	echo "wp line" > "$R/newroot/tmp/wireplumber.log"
	echo "pulse line" > "$R/newroot/tmp/pipewire-pulse.log"
	echo "aec line" > "$R/newroot/run/user/0/openp2000-call-aec.log"
	printf '%s\n' "[1] [cp] SETUP audio (type 2, audioType=telephony)" "[2] mic frame late, dropped 4" "[3] capture lost 12 ms" "[4] fine line" "[5] ALSA underrun on ark_dac" "[6] cid=FAKE phone connected 11:22:33:44:55:66" > "$R/newroot/tmp/livi-core.log"
	# fake pw-top and iw
	cat > "$R/bin/fakepwtop" <<'X'
#!/bin/sh
printf 'S   ID  QUANT   RATE    WAIT    BUSY   W/Q   B/Q  ERR NAME\nR   42    256  16000  10.0us   80.0us 0.01 0.10    1 ark_dac\n'
X
	cat > "$R/bin/fakeiw" <<'X'
#!/bin/sh
case "$*" in
"dev") printf 'phy#0\n\tInterface wlan0\n\t\tifindex 3\n' ;;
"dev wlan0 station dump") printf 'Station aa:bb:cc:dd:ee:01 (on wlan0)\n\tinactive time:\t120 ms\n\tsignal:  \t-52 dBm\n\ttx retries:\t55\n\ttx failed:\t2\n\ttx bitrate:\t72.2 MBit/s\n\trx bitrate:\t65.0 MBit/s\n\tauthorized:\tyes\nStation aa:bb:cc:dd:ee:02 (on wlan0)\n\tsignal:  \t-70 dBm\n' ;;
esac
X
	chmod +x "$R/bin/fakepwtop" "$R/bin/fakeiw"
	# the clock: the "sleep" between the two reads adds CPU time to two threads and to idle
	cat > "$R/bin/fakesleep" <<X
#!/bin/sh
sed -i.bak 's/ 0 0 0 0 800 50 / 0 0 0 0 1300 80 /' "$R/proc/100/task/101/stat" 2>/dev/null || true
sed -i.bak 's/^cpu0 .*/cpu0 1300 0 560 3500 20 8 50 0 0 0/; s/^cpu  .*/cpu  1300 0 560 3500 20 8 50 0 0 0/' "$R/proc/stat"
X
	chmod +x "$R/bin/fakesleep"
}
run() {
	( DIAG_DIR=$R/diag DIAG_PROC=$R/proc DIAG_ROOT=$R/newroot DIAG_AUDIO_SLEEP="$R/bin/fakesleep" DIAG_PWTOP="$R/bin/fakepwtop" DIAG_IW="$R/bin/fakeiw"
	  . "$K/install/diag.sh"; diag_up() { echo 55.5; }; diag_init; diag_audio 2>&1 | sed -E 's/[0-9A-Fa-f]{2}(_[0-9A-Fa-f]{2}){5}/<btaddr>/g' | diag_mask livi bt ) > "$T/out" 2>&1
}
world
# the fake tools use sed -i: GNU and BSD differ, the sleep stub tolerates both via the .bak suffix
run
o=$T/out
grep -q 'xrun count 3 for <btaddr>' "$o" && grep -q '^wp line' "$o" && grep -q '^pulse line' "$o" && grep -q '^aec line' "$o" &&
	ok "audio: pipewire, wireplumber, pipewire-pulse and call-aec log tails, node-name address masked" || bad "audio: logs $(head -20 "$o")"
grep -q 'card0/pcm0p/sub0/status' "$o" && grep -q 'state: RUNNING' "$o" && grep -q 'RATE: 16000' "$o" && grep -q 'avail_min: 256' "$o" &&
	ok "audio: ALSA pcm status, hw_params and sw_params" || bad "audio: alsa"
grep -q '^101 data-loop.0 policy=1 rt_priority=20 nice=-11 ticks=850 (pipewire)$' "$o" && grep -q '^100 pipewire policy=0 rt_priority=0 nice=-11 ' "$o" &&
	grep -q 'ksoftirqd/0 policy=' "$o" && grep -q 'tokio-rt-worker policy=0' "$o" && ! grep -q 'sshd' "$o" &&
	ok "audio: per-thread policy, rt_priority, nice and ticks for the audio threads only (no sshd)" || bad "audio: sched $(grep -c . "$o")"
grep -q '^total over 873 ticks x 1 cpu: .*idle 57.3%' "$o" && grep -q '^ *60.7% 530 101 data-loop.0 (pipewire)$' "$o" &&
	ok "audio: windowed CPU sample (total idle and per-thread difference)" || bad "audio: window $(grep -A4 'cpu over the window' "$o")"
grep -q 'ark_dac' "$o" && grep -q '^NET_RX:\|NET_RX' "$o" && grep -q '^Udp: 10 0 3 20 3 0$' "$o" && grep -q '^sockets 2, drops 7$' "$o" && grep -q 'port 1F91 rxq 00000200 drops 7' "$o" &&
	ok "audio: pw-top, softirqs, UDP counters and the UDP drops summary" || bad "audio: net/pw-top"
grep -q '^sta1$' "$o" && grep -q '^sta2$' "$o" && grep -q 'signal:.*-52 dBm' "$o" && grep -q 'tx retries:.*55' "$o" && grep -q 'tx failed:.*2' "$o" && grep -q 'tx bitrate' "$o" && grep -q 'inactive time' "$o" && ! grep -q 'authorized' "$o" && ! grep -q 'aa:bb:cc' "$o" &&
	ok "audio: Wi-Fi station statistics filtered, stations numbered sta1/sta2, no address" || bad "audio: stations $(grep -A12 'wifi stations' "$o")"
grep -q '^late, dropped: 1$' "$o" && grep -q '^capture lost: 1$' "$o" && grep -q '^audioType=telephony: 1$' "$o" && grep -q '^xrun/underrun: 1$' "$o" && grep -q 'ALSA underrun on ark_dac' "$o" && ! grep -q 'fine line' "$o" && ! grep -q '11:22:33' "$o" &&
	ok "audio: core log counts and the last matching lines (address masked)" || bad "audio: core counts $(grep -A8 'livi-core.log counts' "$o")"
[ ! -e "$R/diag/.aw1" ] && [ ! -e "$R/diag/.aw2" ] && [ ! -e "$R/diag/.awpw" ] && [ ! -e "$R/diag/.awcore" ] && ok "audio: scratch files removed" || bad "audio: scratch left"
# a bare tree: nothing present, tools missing; must finish and say so
rm -rf "$T/r2"; mkdir -p "$T/r2/proc" "$T/r2/newroot" "$T/r2/diag"
( DIAG_DIR=$T/r2/diag DIAG_PROC=$T/r2/proc DIAG_ROOT=$T/r2/newroot DIAG_AUDIO_SLEEP=true DIAG_PWTOP="$T/r2/nopwtop" DIAG_IW="$T/r2/noiw"; . "$K/install/diag.sh"; diag_init; diag_audio; echo "RC $?" ) > "$T/out2" 2>&1
grep -q '^RC 0$' "$T/out2" && grep -q '^iw not available$' "$T/out2" && grep -q '^== softirqs$' "$T/out2" && ok "audio: a bare tree (no logs, no /proc files, no pw-top, no iw) does not break it" || bad "audio: bare $(tail -8 "$T/out2")"
for sh in sh bash; do command -v "$sh" > /dev/null 2>&1 && "$sh" -n "$K/install/diag.sh" && ok "audio: $sh -n diag.sh"; done
command -v busybox > /dev/null 2>&1 && busybox sh -n "$K/install/diag.sh" && ok "audio: busybox sh -n diag.sh"
echo "diag-audio checks failed: $fails"
exit "$fails"
