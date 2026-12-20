#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# gst-registry-select.sh ROOT WORK - which GStreamer registry the NAND root gets (build.sh step 2, in the armhf
# container, after ldconfig). ROOT is the unpacked root, WORK the build's work directory with mkfs-time (the
# image time) and files-time (the time of every file; this script may change it). Environment:
#   GST_MODE   image | none | file | auto
#   GST_UNIT   auto only: the committed unit-made registry (gst-registry-unit.dat)
#   GST_UNIT_TIME  auto only: the plugin file time that registry records (gst-registry-mtime.py, made by the host)
#   GST_SH     gst-registry.sh (default: next to this script)
# image: make the registry in the build and check it. none: nothing. file: GST_REGISTRY=<file> put there by the
# build already: checkunit, and a mismatch stops the build. auto: the committed file goes into the root, the files
# get its time, checkunit; if anything about it is wrong (file, plugin files, check) the build goes on exactly as
# GST_REGISTRY=image, with a warning and the reason. The check itself is gst-registry.sh's and is not changed.
# Result: WORK/gst-used (mode=unit|image|image-fallback|file|none, sha256=, files_time=, reason=), and in
# ROOT/etc/p2000-root-nand the gst_registry lines.
set -eu
R=${1:-} W=${2:-}
R=${R%/}
[ $# = 2 ] && [ -d "$R" ] && [ -d "$W" ] || { echo "usage: gst-registry-select.sh ROOT WORK" >&2; exit 1; }
GST_SH=${GST_SH:-$(dirname "$0")/gst-registry.sh}
REG=$R/root/.cache/gstreamer-1.0/registry.armv8l.bin
INFO=$R/etc/p2000-root-nand
mkfs=$(cat "$W/mkfs-time")
# the printable runs of a file, one per line (no binutils in the armhf container)
words() { tr -c "[:print:]" "\n" < "$1"; }
sum() { sha256sum < "$1" | cut -d' ' -f1; }
used() { printf 'mode=%s\nsha256=%s\nfiles_time=%s\nreason=%s\n' "$1" "$2" "$3" "$4" > "$W/gst-used"; }
image() {	# image MODE REASON
	sh "$GST_SH" make "$R" "$mkfs"
	sh "$GST_SH" check "$R"
	echo "$mkfs" > "$W/files-time"
	s=$(sum "$REG")
	{ echo gst_registry=image; echo "gst_registry_sha256=$s"; } >> "$INFO"
	used "$1" "$s" "$mkfs" "$2"
}
case ${GST_MODE:-image} in
none) used none none "$(cat "$W/files-time")" "no registry (GST_REGISTRY=none)" ;;
image) image image "made in the build (GST_REGISTRY=image)" ;;
file)
	sh "$GST_SH" checkunit "$R" "$(cat "$W/files-time")"
	used file "$(sum "$REG")" "$(cat "$W/files-time")" "a unit-made registry given as GST_REGISTRY=<file>"
	;;
auto)
	why=
	if [ ! -s "${GST_UNIT:-}" ]; then why="the committed unit-made registry is missing or empty"
	elif ! words "$GST_UNIT" | grep -qx v4l2slh264dec; then why="the committed unit-made registry names no v4l2slh264dec (not made on the unit with the decoder)"
	else
		case ${GST_UNIT_TIME:-} in '' | *[!0-9]*) why="the file time of the committed unit-made registry could not be read" ;; esac
	fi
	if [ -z "$why" ]; then
		n=0
		for f in $(words "$GST_UNIT" | grep -E "^/usr/lib/.*/gstreamer-1\.0/libgst[A-Za-z0-9_]*\.so$" | sort -u); do
			[ -f "$R$f" ] || { why="the committed unit-made registry names $f, which is not in this root"; break; }
			n=$((n + 1))
		done
		[ -n "$why" ] || [ "$n" -gt 0 ] || why="the committed unit-made registry names no plugin file"
	fi
	if [ -z "$why" ]; then
		[ ! -e "$R/root/.cache" ] || { echo "gst-registry-select: root/.cache already in the root" >&2; exit 1; }
		install -d -m 0700 -o 0 -g 0 "$R/root/.cache" "$R/root/.cache/gstreamer-1.0"
		install -m 0600 -o 0 -g 0 "$GST_UNIT" "$REG"
		if sh "$GST_SH" checkunit "$R" "$GST_UNIT_TIME"; then
			echo "$GST_UNIT_TIME" > "$W/files-time"
			s=$(sum "$REG")
			{ echo gst_registry=unit; echo "gst_registry_sha256=$s"; } >> "$INFO"
			used unit "$s" "$GST_UNIT_TIME" "the committed unit-made registry matches this root"
			exit 0
		fi
		why="the committed unit-made registry does not match this root's plugin files (see the check above)"
		rm -rf "$R/root/.cache"
	fi
	echo "gst-registry-select: WARNING: $why." >&2
	echo "gst-registry-select: WARNING: falling back to the registry made in the build (GST_REGISTRY=image): the unit rescans the two device plugins at every boot (about 1-2 s of CPU more)." >&2
	image image-fallback "$why"
	;;
*) echo "gst-registry-select: GST_MODE must be image, none, file or auto" >&2; exit 1 ;;
esac
