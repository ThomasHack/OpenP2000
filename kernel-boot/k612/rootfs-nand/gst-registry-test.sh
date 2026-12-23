#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# gst-registry-test.sh SQUASHFS - offline test of gst-registry.sh on a root image (the NAND
# root's squashfs, e.g. the ubireader extraction of rootfs.img, or build/k612/rootfs-nand/
# p2000-root-nand.sqsh). Unpacks it into a private docker volume, runs the image's own
# GStreamer under qemu (armhf), removes the volume. Touches no hardware.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
[ $# = 1 ] && [ -f "$1" ] || { echo "usage: gst-registry-test.sh SQUASHFS" >&2; exit 1; }
IMG=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
TOOLS=p2000-k419:0.3
ARMBASE=debian:trixie-20261104-slim@sha256:a72b4433de1cf7d6bae0c4cee74d0547f58601a643b3375f070c51600d63b6b2
VOL=p2000-gstreg-test-$$
trap 'docker volume rm -f "$VOL" >/dev/null 2>&1 || true' EXIT
docker volume create "$VOL" >/dev/null
docker run --rm -v "$VOL":/w -v "$(dirname "$IMG")":/in:ro "$TOOLS" sh -ec \
	"unsquashfs -no-progress -d /w/root /in/$(basename "$IMG") >/dev/null
	 python3 -I -c 'import struct,sys; print(struct.unpack(\"<I\", open(sys.argv[1],\"rb\").read()[8:12])[0])' /in/$(basename "$IMG") > /w/mkfs-time"
docker run --rm --platform linux/arm/v7 -v "$VOL":/w -v "$HERE":/t:ro "$ARMBASE" sh -c '
R=/w/root T=$(cat /w/mkfs-time) G="sh /t/gst-registry.sh"
P=$R/usr/lib/arm-linux-gnueabihf/gstreamer-1.0 REG=$R/root/.cache/gstreamer-1.0/registry.armv8l.bin
pass=0 fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
gst() { chroot $R /usr/bin/env -i HOME=/root PATH=/usr/bin:/bin "$@"; }
# GStreamer started on the root with registry file $1 (a copy): exit status, then the plugin count
start_with() { cp "$1" $R/tmp/t.bin; gst env GST_REGISTRY=/tmp/t.bin gst-inspect-1.0 > /tmp/out 2>&1; s=$?; rm -f $R/tmp/t.bin; echo "$s $(sed -n "s/^Total count: \([0-9]*\) plugin.*/\1/p" /tmp/out)"; }
# the image as built: no registry in it
[ ! -e $R/root/.cache ] && ok "the image has no registry yet" || bad "the image already has root/.cache"
n_all=$(($(ls $P/*.so | wc -l) + 1))  # + staticelements

# make + check
if $G make $R $T > /tmp/m1 2>&1 && $G check $R > /tmp/c1 2>&1; then ok "make + check: $(cat /tmp/m1 | cut -c1-160)"; else bad "make/check failed: $(cat /tmp/m1 /tmp/c1)"; fi
grep -q "left to the unit: libgstv4l2codecs.so libgstvideo4linux2.so" /tmp/m1 && ok "v4l2codecs and video4linux2 (device dependencies) left out" || bad "left out: $(cat /tmp/m1)"
grep -q "v4l2codecs" $REG && bad "the registry names v4l2codecs" || ok "the registry does not name v4l2codecs"
[ "$(stat -c %a $REG)" = 600 ] && [ "$(stat -c %a $R/root/.cache)" = 700 ] && ok "modes 0600 / 0700" || bad "modes"
[ ! -e $R/tmp/gst-registry ] && ok "no work files left in the root" || bad "work files left in /tmp/gst-registry"
cp $REG /w/good.bin; s1=$(sha256sum < $REG)
rm -r $R/root/.cache; $G make $R $T > /dev/null 2>&1
[ "$(sha256sum < $REG)" = "$s1" ] && ok "two builds give the same registry (reproducible)" || bad "registry differs between two builds"
# make refuses an existing registry
$G make $R $T > /dev/null 2>&1 && bad "make over an existing root/.cache accepted" || ok "make refuses an existing root/.cache"

# a start with the good registry: all plugins, the two device plugins scanned on top
set -- $(start_with /w/good.bin); [ "$1" = 0 ] && [ "$2" = "$n_all" ] && ok "start with the image registry: $2 of $n_all plugins" || bad "start with the image registry: exit $1, $2 of $n_all plugins"
# corrupt, truncated, empty: GStreamer rejects the file and scans everything (as without one)
head -c 4096 /w/good.bin > /w/trunc.bin; : > /w/empty.bin
cp /w/good.bin /w/corrupt.bin; printf "\377\377\377\377\377\377\377\377" | dd of=/w/corrupt.bin bs=1 seek=40000 conv=notrunc 2>/dev/null
head -c 64 /dev/urandom > /w/junk.bin
for f in trunc empty corrupt junk; do
	set -- $(start_with /w/$f.bin); [ "$1" = 0 ] && [ "$2" = "$n_all" ] && ok "start with a $f registry: rescans, $2 of $n_all plugins" || bad "start with a $f registry: exit $1, $2 of $n_all"
done
# check refuses: a registry that names v4l2codecs (a full scan in a container), a stale one, a truncated one
gst env GST_REGISTRY=/tmp/full.bin gst-inspect-1.0 --version > /dev/null 2>&1; cp $R/tmp/full.bin $REG; rm -f $R/tmp/full.bin
$G check $R > /tmp/c 2>&1 && bad "check accepted a registry naming v4l2codecs" || ok "check refuses a registry naming v4l2codecs: $(cat /tmp/c)"
cp /w/good.bin $REG; touch -d @$((T + 1)) $P/libgstopus.so
$G check $R > /tmp/c 2>&1 && bad "check accepted a stale registry" || ok "check refuses a stale registry (one plugin time differs): $(cat /tmp/c)"
touch -d @$T $P/libgstopus.so
cp /w/trunc.bin $REG
$G check $R > /tmp/c 2>&1 && bad "check accepted a truncated registry" || ok "check refuses a truncated registry: $(cat /tmp/c | cut -c1-120)"
cp /w/good.bin $REG; $G check $R > /dev/null 2>&1 && ok "check accepts the good one again" || bad "check refuses the good one"
# a stale plugin at run time: only that one is rescanned, the rest stays valid
touch -d @$((T + 1)) $P/libgstopus.so
cp /w/good.bin $R/tmp/t.bin; gst env GST_REGISTRY=/tmp/t.bin GST_REGISTRY_FORK=no GST_DEBUG=GST_PLUGIN_LOADING:5 gst-inspect-1.0 --version 2>&1 >/dev/null |
	sed -n "s/.*attempt to load plugin \"\([^\"]*\)\".*/\1/p" | sed "s|.*/||" | sort | tr "\n" " " > /tmp/l; rm -f $R/tmp/t.bin
[ "$(cat /tmp/l)" = "libgstopus.so libgstv4l2codecs.so libgstvideo4linux2.so " ] && ok "a changed plugin file is rescanned (and only it): $(cat /tmp/l)" || bad "changed plugin: loaded $(cat /tmp/l)"
touch -d @$T $P/libgstopus.so
# make refuses a root whose v4l2codecs declares no device dependency (here: no v4l2codecs at all)
rm -r $R/root/.cache; mv $P/libgstv4l2codecs.so /w/
$G make $R $T > /tmp/m 2>&1 && bad "make accepted a root without the v4l2codecs dependency" || ok "make refuses when v4l2codecs is not seen with its device dependency: $(cat /tmp/m)"
mv /w/libgstv4l2codecs.so $P/
[ ! -e $R/root/.cache/gstreamer-1.0/registry.armv8l.bin ] && ok "nothing kept after the refusal" || bad "a registry was kept after the refusal"
# checkunit: a registry from a full scan in the root (stands for the unit-made one) matches it; a plugin of another size does not
rm -rf $R/root/.cache; mkdir -p $R/root/.cache/gstreamer-1.0; touch -d @$T $P/*.so
gst env GST_REGISTRY=/root/.cache/gstreamer-1.0/registry.armv8l.bin gst-inspect-1.0 --version > /dev/null 2>&1
$G checkunit $R $T > /tmp/u 2>&1 && ok "checkunit accepts a registry of the root: $(cut -c1-140 /tmp/u)" || bad "checkunit refused: $(cat /tmp/u)"
cp $P/libgstopus.so /w/opus.keep; printf x >> $P/libgstopus.so
$G checkunit $R $T > /tmp/u 2>&1 && bad "checkunit accepted a registry for a changed plugin" || ok "checkunit refuses a registry that does not match: $(cut -c1-140 /tmp/u)"
cp /w/opus.keep $P/libgstopus.so
# the staleness risk: the registry records the plugin file time of the image that made it. A root whose files
# carry another time (a later commit) must be refused by checkunit; build.sh then gives the files the recorded time
$G checkunit $R $((T + 1)) > /tmp/u 2>&1 && bad "checkunit accepted a root whose plugin time differs from the registry" || ok "checkunit refuses a root with another file time than the registry records: $(cut -c1-110 /tmp/u)"
$G checkunit $R $T > /tmp/u 2>&1 && ok "checkunit accepts the recorded time again" || bad "checkunit refused the recorded time: $(cat /tmp/u)"
cp $REG /w/unitlike.bin
# the same plugin file, another feature list (what a changed libavcodec under libgstlibav.so does)
LC_ALL=C sed "s/opusdec/opusdex/g" /w/unitlike.bin > $REG
$G checkunit $R $T > /tmp/u 2>&1 && bad "checkunit accepted a registry with another feature" || ok "checkunit refuses a registry whose features are not the root'"'"'s: $(cut -c1-140 /tmp/u)"
cp /w/unitlike.bin $REG
echo "gst-registry-test: $pass ok, $fail failed"
[ "$fail" = 0 ]' || armfail=1
# gst-registry-mtime.py reads the file time out of a registry (here one made in the root, standing for the unit-made one)
mt=$(docker run --rm -v "$VOL":/w -v "$HERE":/t:ro "$TOOLS" python3 -I /t/gst-registry-mtime.py /w/unitlike.bin 2>&1) || mt="error: $mt"
want=$(docker run --rm -v "$VOL":/w "$TOOLS" cat /w/mkfs-time)
if [ "$mt" = "$want" ]; then echo "ok   gst-registry-mtime.py finds the recorded file time $mt"; else echo "FAIL gst-registry-mtime.py: $mt, expected $want"; armfail=1; fi
[ "${armfail:-0}" = 0 ]
