#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# Test of video-summary.sh and of the [vstats] lines it reads.
# usage: sh tools/video-summary-test.sh [<k612 directory>]
K=${1:-$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)}
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "ok: $1"; }
bad() { echo "FAIL: $1"; fail=1; }

mkdir "$T/run"
cat > "$T/run/video-stats.txt" <<'EOF'
[12:00:01.100] [vstats] first picture on the layer up=21.834 n=1 arrival_to_show=52ms 1280x480
[12:00:11.200] [vstats] up=32.0 win=10.0 rx=300 shown=300 drop=0 fps=30.0 act=10.0 gapmax=48 pauses=0 lat_p50=1.25 lat_p95=3.50 lat_max=7.90 held=2 heldmax=2
[12:00:21.200] [vstats] up=42.0 win=10.0 rx=120 shown=119 drop=1 fps=24.0 act=5.0 gapmax=210 pauses=2 lat_p50=1.50 lat_p95=9.00 lat_max=31.00 held=2 heldmax=3
EOF
out=$(sh "$K/tools/video-summary.sh" "$T/run") || bad "script failed"
echo "$out" | sed 's/^/    /'
echo "$out" | grep -q 'first picture on the display layer: up=21.834 s (start 1, first arrival to layer enabled 52 ms)' && ok "time to the first picture" || bad "first picture line"
echo "$out" | grep -q '2 summary windows, up 32..42 s; 420 pictures received, 419 shown, 1 dropped (0.24%)' && ok "totals" || bad "totals"
echo "$out" | grep -q 'frame rate while pictures flowed: 28.0 fps over 15 s; 2 pauses' && ok "fps weighted by flowing time" || bad "fps"
echo "$out" | grep -q 'longest gap between shown pictures: 210 ms (at up=42 s)' && ok "longest gap" || bad "gap"
echo "$out" | grep -q 'worst p95 9.00 ms (up=42 s), max 31.00 ms (up=42 s); layer held at most 3' && ok "latency" || bad "latency"

# the same lines inside a whole host log, between other output
{ echo "[12:00:00.000] [arkfb] /dev/fb4 is layer 4, screen 1280x480"; cat "$T/run/video-stats.txt"; echo "[12:00:30.000] [arkfb] closed: 419 shown"; } > "$T/output.log"
[ "$(sh "$K/tools/video-summary.sh" "$T/output.log")" = "$out" ] && ok "reads output.log directly" || bad "output.log"

# no video: say so, no error
: > "$T/empty.txt"
sh "$K/tools/video-summary.sh" "$T/empty.txt" | grep -q 'no \[vstats\] lines' && ok "an empty record says no video" || bad "empty"

# diag.sh puts the host's [vstats] lines into the dump (video-stats.txt), masked like the other LIVI logs
R=$T/diag; mkdir -p "$R/newroot/root/.config/LIVI/log" "$R/run" "$R/logs" "$R/tmp" "$R/mnt"
{ echo "[12:00:00.000] gst: unrelated line"; cat "$T/run/video-stats.txt"; echo "[12:00:22.000] gst: wifiPassword=hunter2hunter2"; } > "$R/newroot/root/.config/LIVI/log/output.log"
if [ -f "$K/install/diag.sh" ]; then
	( DIAG_DIR=$R/d DIAG_RUN=$R/run DIAG_CARRY=$R/carry DIAG_LOGS=$R/logs DIAG_TMPROOT=$R/tmp DIAG_ROOT=$R/newroot DIAG_MNT=$R/mnt DIAG_SYS=$R/sys
	  export DIAG_DIR DIAG_RUN DIAG_CARRY DIAG_LOGS DIAG_TMPROOT DIAG_ROOT DIAG_MNT DIAG_SYS
	  . "$K/install/diag.sh" && diag_init >/dev/null 2>&1; diag_save "$R/out" >/dev/null 2>&1 )
	if [ "$(grep -c 'vstats' "$R/out/video-stats.txt" 2>/dev/null)" = 3 ] && ! grep -q unrelated "$R/out/video-stats.txt"; then ok "diag: video-stats.txt holds the [vstats] lines only"; else bad "diag: video-stats.txt $(ls "$R/out" 2>&1 | tr '\n' ' ')"; fi
	grep -q 'unrelated' "$R/out/output.log" && ! grep -q hunter2 "$R/out/output.log" && ok "diag: output.log is in the dump and masked" || bad "diag: output.log"
	sh "$K/tools/video-summary.sh" "$R/out" | grep -q '2 summary windows' && ok "the summary reads a dump directory" || bad "dump dir"
fi
exit $fail
