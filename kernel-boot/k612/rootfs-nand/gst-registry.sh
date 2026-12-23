#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# gst-registry.sh make ROOT MTIME | check ROOT - the NAND root's own GStreamer plugin registry.
#
# Runs in an armhf container (build.sh step 2, the image's own binaries under qemu) on the
# unpacked root ROOT, before mksquashfs. Without a registry in the image, every process that
# initialises GStreamer at boot (first livi-gst-host, at core's start) loads all ~39 plugins
# and their libraries in gst-plugin-scanner: ~39 MB of files mapped (measured under qemu on the
# 0.5.0 root), read from NAND while Bluetooth comes up. ~/.cache is in the RAM overlay, so this
# happened at every boot (research/hostready-20261218.md).
#
# make: the registry is written by the image's own gst-inspect-1.0 into
# root/.cache/gstreamer-1.0/registry.<cpu>.bin, WITHOUT every plugin that declares an external
# dependency (gst_plugin_add_dependency: device nodes, environment). Those register their
# features from what the machine has: v4l2codecs registers v4l2slh264dec only where the
# decoder's /dev/media node exists, video4linux2 probes /dev/video*. A registry made here with
# them in would describe the build container, not the unit. Left out, they are new to
# GStreamer on the unit, so it loads exactly those (and only those) at the first GStreamer start
# of a boot, on the unit, with its devices, and keeps the result in RAM as before. A plugin
# file whose size or mtime differs from the registry is rescanned by GStreamer itself, so the
# file can at worst cost what no registry costs. mksquashfs -all-time MTIME gives every file
# the same time; the plugin files get it here first so that the registry matches the image.
# v4l2codecs must be among the plugins left out, or the build stops.
#
# checkunit ROOT MTIME: for GST_REGISTRY=<file> (a registry made on the unit, which names the device
# plugins with their real features and so is accepted as it is on the unit: no rescan, none of the
# ~1.8 s the image registry costs for those two). Gives the plugin files the image's time, then a
# start in the container with a copy of the file may rescan only the device plugins (their
# dependency check differs without the devices); any other plugin loaded means the file does not
# match this root (size or time), and the build stops instead of shipping a registry that is
# rescanned at every boot. GStreamer compares only size and time, and libgstlibav.so is the same
# file whatever decoders the slim FFmpeg has: so the elements the registry lists for it are compared
# with those the plugin really registers. Without that a new decoder would silently be missing.
#
# check: GStreamer started on ROOT with (a copy of) the registry loads exactly the plugins left
# out and nothing else: the registry is valid for this image. Nothing in ROOT changes.
set -eu
die() { echo "gst-registry: $*" >&2; exit 1; }
[ $# -ge 2 ] || die "usage: gst-registry.sh make ROOT MTIME | checkunit ROOT MTIME | check ROOT"
mode=$1 R=${2%/}
[ -n "$R" ] && [ -d "$R" ] || die "ROOT must be a directory other than /"
PD=usr/lib/arm-linux-gnueabihf/gstreamer-1.0
SD=usr/lib/arm-linux-gnueabihf/gstreamer1.0
RD=root/.cache/gstreamer-1.0
# the one plugin whose absence from the image's registry is required (the hardware decoder)
MUST_OUT=libgstv4l2codecs.so
[ -x "$R/usr/bin/gst-inspect-1.0" ] || die "no usr/bin/gst-inspect-1.0 in $R"
[ -d "$R/$PD" ] || die "no $PD in $R"
# GStreamer in ROOT with a clean environment: the paths livi-gst-host uses on the unit
# (HOME=/root, no GST_PLUGIN_PATH: livi-core finds no bundled GStreamer, resources.rs).
gst() { chroot "$R" /usr/bin/env -i HOME=/root PATH=/usr/bin:/bin LC_ALL=C GST_DEBUG_NO_COLOR=1 "$@"; }
# the plugin files a GStreamer start loaded (scanner log on stdin): basenames, sorted
loaded() { sed -n 's/.*attempt to load plugin "\([^"]*\)".*/\1/p' | sed 's|.*/||' | sort -u; }
# the element names in gst-inspect-1.0's page of a plugin (stdin), sorted
features() { sed -n 's/^  \([a-z0-9_]*\): .*/\1/p' | sort; }
# Work files under ROOT/tmp; on any exit the plugins moved aside go back and the files go.
W=$R/tmp/gst-registry
cleanup() {
	for f in "$W"/aside/*; do [ ! -f "$f" ] || mv "$f" "$R/$PD/"; done
	rm -rf "$W"
}
trap cleanup EXIT

case $mode in
make)
	t=$3
	case $t in '' | *[!0-9]*) die "MTIME is seconds since the epoch" ;; esac
	[ ! -e "$R/root/.cache" ] || die "root/.cache already in the root"
	find "$R/$PD" "$R/$SD" -exec touch -h -d "@$t" {} +
	# 1. a full scan, logged, to learn which plugins declare external dependencies (in one
	# process: the scanner child and the parent would interleave their log lines)
	mkdir -p "$R/tmp/gst-registry"
	gst env GST_REGISTRY=/tmp/gst-registry/full.bin GST_DEBUG=GST_PLUGIN_LOADING:5 GST_REGISTRY_FORK=no \
		gst-inspect-1.0 --version > /dev/null 2> "$R/tmp/gst-registry/full.log" || die "full scan failed"
	deps=$(awk '/attempt to load plugin "/ { f = $0; sub(/.*attempt to load plugin "/, "", f); sub(/".*/, "", f); sub(/.*\//, "", f) }
		/gst_plugin_add_dependency.* added dependency:/ && f != "" { print f }' "$R/tmp/gst-registry/full.log" | sort -u)
	nfull=$(loaded < "$R/tmp/gst-registry/full.log" | grep -c .) || true
	[ "$nfull" -gt 0 ] || die "the full scan loaded no plugin (log unreadable?)"
	printf '%s\n' "$deps" | grep -qx "$MUST_OUT" || die "$MUST_OUT declares no device dependency in the scan log: refused (it must stay out of the image's registry)"
	# 2. the image's registry: the same scan with those plugins moved aside (mv keeps size and time)
	mkdir -p "$R/tmp/gst-registry/aside"
	for p in $deps; do mv "$R/$PD/$p" "$R/tmp/gst-registry/aside/"; done
	rc=0
	gst gst-inspect-1.0 --version > /dev/null 2>&1 || rc=$?
	for p in $deps; do mv "$R/tmp/gst-registry/aside/$p" "$R/$PD/"; done
	[ "$rc" = 0 ] || die "scan without the device plugins failed ($rc)"
	set -- "$R/$RD"/registry.*.bin
	[ $# = 1 ] && [ -s "$1" ] || die "GStreamer wrote no single registry in /$RD"
	reg=$1
	for p in $deps; do ! grep -q "$p" "$reg" || die "the registry names $p"; done
	chmod 0700 "$R/root/.cache" "$R/$RD"; chmod 0600 "$reg"
	echo "gst-registry: /${reg#"$R"/} made ($(wc -c < "$reg") B, $((nfull - $(printf '%s\n' $deps | grep -c .))) plugins; left to the unit: $(echo $deps))"
	;;
checkunit)
	t=$3
	case $t in '' | *[!0-9]*) die "MTIME is seconds since the epoch" ;; esac
	find "$R/$PD" "$R/$SD" -exec touch -h -d "@$t" {} +
	set -- "$R/$RD"/registry.*.bin
	[ $# = 1 ] && [ -s "$1" ] || die "no single registry in /$RD"
	reg=$1
	grep -q "$MUST_OUT" "$reg" || die "the unit-made registry does not name $MUST_OUT"
	mkdir -p "$R/tmp/gst-registry"
	cp "$reg" "$R/tmp/gst-registry/check.bin"
	gst env GST_REGISTRY=/tmp/gst-registry/check.bin GST_DEBUG=GST_PLUGIN_LOADING:5 GST_REGISTRY_FORK=no \
		gst-inspect-1.0 --version > /dev/null 2> "$R/tmp/gst-registry/check.log" || die "GStreamer start failed"
	got=$(loaded < "$R/tmp/gst-registry/check.log" | tr '\n' ' ')
	for p in $got; do
		case $p in libgstv4l2codecs.so | libgstvideo4linux2.so) ;;
		*) die "a start with the unit-made registry rescanned $p: the file does not match this root (plugin size or time), it would be rescanned at every boot" ;; esac
	done
	if [ -f "$R/$PD/libgstlibav.so" ]; then
		mkdir -p "$R/tmp/gst-registry/libav"
		cp -p "$R/$PD/libgstlibav.so" "$R/tmp/gst-registry/libav/"
		listed=$(gst env GST_REGISTRY=/tmp/gst-registry/check.bin gst-inspect-1.0 libav 2>/dev/null | features)
		real=$(gst env GST_REGISTRY=/tmp/gst-registry/libav.bin GST_PLUGIN_SYSTEM_PATH_1_0=/tmp/gst-registry/libav \
			gst-inspect-1.0 libav 2>/dev/null | features)
		[ -n "$real" ] || die "libgstlibav.so does not load"
		[ "$listed" = "$real" ] || die "the unit-made registry lists other elements of libgstlibav.so ($(echo $listed)) than it has ($(echo $real))"
	fi
	echo "gst-registry: /${reg#"$R"/} matches this root (a start in the container scans only: ${got:-none})"
	;;
check)
	set -- "$R/$RD"/registry.*.bin
	[ $# = 1 ] && [ -s "$1" ] || die "no single registry in /$RD"
	reg=$1
	! grep -q "$MUST_OUT" "$reg" || die "the registry names $MUST_OUT (it would hide the hardware decoder)"
	mkdir -p "$R/tmp/gst-registry"
	cp "$reg" "$R/tmp/gst-registry/check.bin"
	gst env GST_REGISTRY=/tmp/gst-registry/check.bin GST_DEBUG=GST_PLUGIN_LOADING:5 GST_REGISTRY_FORK=no \
		gst-inspect-1.0 --version > /dev/null 2> "$R/tmp/gst-registry/check.log" || die "GStreamer start failed"
	got=$(loaded < "$R/tmp/gst-registry/check.log" | tr '\n' ' ')
	# exactly the plugins with device dependencies (v4l2codecs among them), nothing the registry holds
	case " $got" in *" $MUST_OUT "*) ;; *) die "a start with the registry did not scan $MUST_OUT (loaded: ${got:-none})" ;; esac
	for p in $got; do
		grep -q "$p" "$reg" && die "a start with the registry rescanned $p: the registry does not match this image"
	done
	echo "gst-registry: /${reg#"$R"/} valid for this root (a start scans only: $got)"
	;;
*) die "usage: gst-registry.sh make ROOT MTIME | checkunit ROOT MTIME | check ROOT" ;;
esac
