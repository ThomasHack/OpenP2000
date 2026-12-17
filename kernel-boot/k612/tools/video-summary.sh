#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# video-summary.sh: how smooth was CarPlay video, from a diagnostic dump.
#
#   sh tools/video-summary.sh <dump run dir | video-stats.txt | output.log>
#
# Reads the [vstats] lines the media host (livi-gst-host, LIVI patch "video
# smoothness") writes: "first picture on the layer up=<s>" (kernel uptime, the
# same clock as boot-times.txt and [uptime N] in livi-core.log) and one summary
# per window (see native/crates/openp2000-arkfb/src/vstats.rs for the fields and
# clocks). lat_* are milliseconds from the picture reaching the sink to the
# display ioctl returning (scan-out is up to one vsync later); gapmax is the
# longest gap between shown pictures shorter than 500 ms (a still screen is a
# pause, not stutter); fps counts only the time pictures were flowing (act).
# Percentiles are bucket upper edges, 0.25 ms fine up to 32 ms.
set -eu
in=${1:?usage: video-summary.sh <dump run dir | video-stats.txt | output.log>}
[ -d "$in" ] && in=$in/video-stats.txt
[ -f "$in" ] || { echo "no $in" >&2; exit 1; }
grep -a '\[vstats\]' "$in" | awk '
function v(key,   i, a) { for (i = 1; i <= NF; i++) { split($i, a, "="); if (a[1] == key) return a[2] + 0 } return -1 }
/first picture on the layer/ { seen = 1; printf "first picture on the display layer: up=%.3f s (start %d, first arrival to layer enabled %d ms)\n", v("up"), v("n"), v("arrival_to_show"); next }
/ rx=[0-9]/ {
	w++; rx += v("rx"); sh += v("shown"); dr += v("drop"); act += v("act"); fr += v("fps") * v("act"); pz += v("pauses")
	if (v("gapmax") > gmax) { gmax = v("gapmax"); gup = v("up") }
	if (v("lat_p95") > p95) { p95 = v("lat_p95"); p95up = v("up") }
	if (v("lat_p50") > p50) p50 = v("lat_p50")
	if (v("lat_max") > lmax) { lmax = v("lat_max"); lup = v("up") }
	if (v("heldmax") > hm) hm = v("heldmax")
	if (w == 1) from = v("up"); to = v("up")
	next }
/used up/ { cap = 1 }
END {
	if (!w && !seen) { print "no [vstats] lines: no video was shown, or the host has no measurement"; exit }
	printf "%d summary windows, up %.0f..%.0f s; %d pictures received, %d shown, %d dropped (%.2f%%)\n", w, from, to, rx, sh, dr, rx ? 100 * dr / rx : 0
	if (act > 0) printf "frame rate while pictures flowed: %.1f fps over %.0f s; %d pauses of 0.5 s or more (still screen or stall)\n", fr / act, act, pz
	printf "longest gap between shown pictures: %.0f ms (at up=%.0f s)\n", gmax, gup
	printf "arrival to display: worst window p50 %.2f ms, worst p95 %.2f ms (up=%.0f s), max %.2f ms (up=%.0f s); layer held at most %d\n", p50, p95, p95up, lmax, lup, hm
	if (cap) print "note: the per-process line budget ran out; later windows are missing"
}' | sed 's/^/  /'
