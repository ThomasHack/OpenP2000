#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# gst-registry-select-test.sh - offline test of gst-registry-select.sh (which registry the NAND root gets) with a
# stand-in for gst-registry.sh, in the build image (root, no emulation). It checks the choice and its fallback, not
# GStreamer: gst-registry.sh's own check is tested by gst-registry-test.sh on a root image.
#   sh kernel-boot/k612/rootfs-nand/gst-registry-select-test.sh
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
if [ "${1:-}" != --inside ]; then
	exec docker run --rm --network none -v "$HERE":/t:ro p2000-k419:0.3 sh /t/gst-registry-select-test.sh --inside
fi
HERE=/t SEL=/t/gst-registry-select.sh
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
pass=0 fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
cat > "$T/stub.sh" <<'EOS'
#!/bin/sh
# stand-in for gst-registry.sh: logs the call; checkunit passes only with STUB_CHECKUNIT=pass
echo "$1 ${3:-}" >> "$STUB_LOG"
R=${2%/}
case $1 in
make) mkdir -p "$R/root/.cache/gstreamer-1.0"; echo made-in-the-build > "$R/root/.cache/gstreamer-1.0/registry.armv8l.bin" ;;
check) [ -s "$R/root/.cache/gstreamer-1.0/registry.armv8l.bin" ] ;;
checkunit) echo "stub checkunit at $3"; [ "${STUB_CHECKUNIT:-pass}" = pass ] ;;
esac
EOS
PLUG=/usr/lib/arm-linux-gnueabihf/gstreamer-1.0/libgstfoo.so
# the unit file: NUL-separated text like the real one
printf 'GstRegistry\0\0%s\0v4l2slh264dec\0' "$PLUG" > "$T/unit.dat"
printf 'GstRegistry\0\0%s\0' "$PLUG" > "$T/nodec.dat"
printf 'GstRegistry\0\0/usr/lib/arm-linux-gnueabihf/gstreamer-1.0/libgstmissing.so\0v4l2slh264dec\0' > "$T/missingplug.dat"
: > "$T/empty.dat"
# setup NAME: a fresh root and work directory
setup() {
	rm -rf "$T/r" "$T/w"; mkdir -p "$T/r/etc" "$T/r/usr/lib/arm-linux-gnueabihf/gstreamer-1.0" "$T/w"
	: > "$T/r/usr/lib/arm-linux-gnueabihf/gstreamer-1.0/libgstfoo.so"; echo "variant=nand" > "$T/r/etc/p2000-root-nand"
	echo 1700000000 > "$T/w/mkfs-time"; echo 1700000000 > "$T/w/files-time"; : > "$T/log"
}
# run MODE UNIT UNITTIME CHECKUNIT: sets rc, err
run() {
	STUB_LOG="$T/log" STUB_CHECKUNIT=$4 GST_MODE=$1 GST_UNIT=$2 GST_UNIT_TIME=$3 GST_SH="$T/stub.sh" sh "$SEL" "$T/r" "$T/w" > "$T/out" 2> "$T/err" && rc=0 || rc=$?
}
used() { sed -n "s/^$1=//p" "$T/w/gst-used"; }
REG=$T/r/root/.cache/gstreamer-1.0/registry.armv8l.bin
sum() { sha256sum < "$1" | cut -d' ' -f1; }
UNITSUM=$(sum "$T/unit.dat")

setup; run auto "$T/unit.dat" 1797646115 pass
[ $rc = 0 ] && [ "$(used mode)" = unit ] && [ "$(cat "$T/w/files-time")" = 1797646115 ] && cmp -s "$REG" "$T/unit.dat" && [ "$(used sha256)" = "$UNITSUM" ] &&
	[ "$(cat "$T/log")" = "checkunit 1797646115" ] && grep -qx gst_registry=unit "$T/r/etc/p2000-root-nand" && grep -qx "gst_registry_sha256=$UNITSUM" "$T/r/etc/p2000-root-nand" && [ ! -s "$T/err" ] &&
	ok "auto, the file matches: the unit-made registry is in the root, the files get its time, no warning, BUILDINFO data say unit + sha256" || bad "auto, match: rc $rc, used $(cat "$T/w/gst-used"), log $(cat "$T/log"), err $(cat "$T/err")"
[ "$(stat -c %a "$REG")" = 600 ] && [ "$(stat -c %a "$T/r/root/.cache")" = 700 ] && ok "auto: registry 0600, directories 0700" || bad "auto: modes"

setup; run auto "$T/unit.dat" 1797646115 fail
[ $rc = 0 ] && [ "$(used mode)" = image-fallback ] && [ "$(cat "$T/w/files-time")" = 1700000000 ] && [ "$(cat "$REG")" = made-in-the-build ] &&
	[ "$(cat "$T/log")" = "checkunit 1797646115
make 1700000000
check " ] && grep -q "WARNING.*does not match this root" "$T/err" && grep -q "WARNING: falling back" "$T/err" &&
	grep -qx gst_registry=image "$T/r/etc/p2000-root-nand" && ! grep -qx gst_registry=unit "$T/r/etc/p2000-root-nand" && [ "$(used sha256)" != "$UNITSUM" ] &&
	ok "auto, the check fails: warning, the build's registry, the normal file time (the image time), recorded as image-fallback with the reason" || bad "auto, check fails: rc $rc, used $(cat "$T/w/gst-used"), log $(cat "$T/log"), err $(cat "$T/err")"
[ -n "$(used reason)" ] && ok "auto fallback: the reason is recorded: $(used reason | cut -c1-80)" || bad "no reason recorded"

setup; run auto "$T/nothing.dat" 1797646115 pass
[ $rc = 0 ] && [ "$(used mode)" = image-fallback ] && ! grep -q checkunit "$T/log" && grep -q WARNING "$T/err" && ok "auto, the committed file is missing: fallback, checkunit not called" || bad "auto, missing: rc $rc, used $(cat "$T/w/gst-used")"
setup; run auto "$T/empty.dat" 1797646115 pass
[ $rc = 0 ] && [ "$(used mode)" = image-fallback ] && ok "auto, an empty file: fallback" || bad "auto, empty: $(cat "$T/w/gst-used")"
setup; run auto "$T/nodec.dat" 1797646115 pass
[ $rc = 0 ] && [ "$(used mode)" = image-fallback ] && ! grep -q checkunit "$T/log" && ok "auto, a file that names no v4l2slh264dec: fallback" || bad "auto, no decoder: $(cat "$T/w/gst-used")"
setup; run auto "$T/missingplug.dat" 1797646115 pass
[ $rc = 0 ] && [ "$(used mode)" = image-fallback ] && ! grep -q checkunit "$T/log" && ok "auto, a file naming a plugin that is not in the root: fallback" || bad "auto, missing plugin: $(cat "$T/w/gst-used")"
setup; run auto "$T/unit.dat" "" pass
[ $rc = 0 ] && [ "$(used mode)" = image-fallback ] && ! grep -q checkunit "$T/log" && ok "auto, the file time could not be read: fallback" || bad "auto, no time: $(cat "$T/w/gst-used")"
# a fallback leaves no trace of the unit file: the files get the image time, nothing of the unit registry stays
setup; run auto "$T/unit.dat" 1797646115 fail
! cmp -s "$REG" "$T/unit.dat" && [ "$(cat "$T/w/files-time")" = "$(cat "$T/w/mkfs-time")" ] && ok "a fallback leaves nothing of the unit file in the root and the file time is the image time" || bad "fallback traces"

# explicit file: strict (a failed check stops the build), no fallback
setup; mkdir -p "$T/r/root/.cache/gstreamer-1.0"; cp "$T/unit.dat" "$REG"; echo 1797646115 > "$T/w/files-time"; run file "" "" fail
[ $rc != 0 ] && [ ! -e "$T/w/gst-used" ] && ! grep -q make "$T/log" && ok "GST_REGISTRY=<file>: a failed check stops the build, no fallback" || bad "file, fail: rc $rc"
setup; mkdir -p "$T/r/root/.cache/gstreamer-1.0"; cp "$T/unit.dat" "$REG"; echo 1797646115 > "$T/w/files-time"; run file "" "" pass
[ $rc = 0 ] && [ "$(used mode)" = file ] && [ "$(used files_time)" = 1797646115 ] && [ "$(used sha256)" = "$UNITSUM" ] && ok "GST_REGISTRY=<file>: a passing check is recorded as file with its sha256" || bad "file, pass: rc $rc $(cat "$T/w/gst-used")"
# image: made in the build, even when a unit file exists; none: nothing
setup; run image "$T/unit.dat" 1797646115 pass
[ $rc = 0 ] && [ "$(used mode)" = image ] && [ "$(cat "$REG")" = made-in-the-build ] && [ "$(cat "$T/w/files-time")" = 1700000000 ] && ! grep -q checkunit "$T/log" && ! grep -q WARNING "$T/err" && ok "GST_REGISTRY=image: always the build's registry, the unit file is not looked at" || bad "image: rc $rc"
setup; run none "" "" pass
[ $rc = 0 ] && [ "$(used mode)" = none ] && [ ! -s "$T/log" ] && [ ! -e "$T/r/root/.cache" ] && ok "GST_REGISTRY=none: no registry, nothing called" || bad "none: rc $rc"
setup; run bogus "" "" pass
[ $rc != 0 ] && ok "an unknown mode is refused" || bad "bogus mode accepted"
echo "gst-registry-select-test: $pass ok, $fail failed"
[ "$fail" = 0 ]
