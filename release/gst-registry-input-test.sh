#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# release/gst-registry-input-test.sh - offline test that build-release.sh checks GST_REGISTRY=<file> before it
# starts any work (no clone, no Docker build): a missing or empty file and GST_REGISTRY=none stop it at once.
# The default is auto (the committed unit-made registry, with a fallback to the one made in the build): checked here
# on the script text and on the committed file, because running it would start the build.
set -eu
R=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d "${TMPDIR:-/tmp}/gstreg-input.XXXXXX"); trap 'rm -rf "$T"' EXIT
: > "$T/empty.bin"
fail=0
t() {	# t NAME EXPECTED_TEXT VALUE
	out=$(GST_REGISTRY=$3 RELEASE_WORK="$T/work" RELEASE_OUT="$T/out" RELEASE_CACHE="$T/cache" sh "$R/build-release.sh" 2>&1) && rc=0 || rc=$?
	if [ "$rc" != 0 ] && printf '%s' "$out" | grep -q "$2" && [ ! -e "$T/work" ]; then echo "ok   $1"; else echo "FAIL $1 (rc $rc): $out" | head -3; fail=1; fi
}
t "a missing registry file stops the build" "GST_REGISTRY .* is missing or empty" "$T/nothing.bin"
t "an empty registry file stops the build" "GST_REGISTRY .* is missing or empty" "$T/empty.bin"
t "GST_REGISTRY=none is refused" "not a release setting" none
c() {	# c NAME COMMAND...
	n=$1; shift
	if "$@"; then echo "ok   $n"; else echo "FAIL $n"; fail=1; fi
}
U=$R/../kernel-boot/k612/rootfs-nand/gst-registry-unit.dat
c "the default GST_REGISTRY is auto" grep -q '^GSTREG=${GST_REGISTRY:-auto}$' "$R/build-release.sh"
c "auto and image are accepted without a file" grep -q '^auto | image) ;;$' "$R/build-release.sh"
c "the committed unit-made registry is there" test -s "$U"
c "it names the hardware decoder (made on a unit)" sh -c "tr -c '[:print:]' '\\n' < '$U' | grep -qx v4l2slh264dec"
c "it names no unit identifier (MAC address, serial number, SSID, IP address)" sh -c "! tr -c '[:print:]' '\\n' < '$U' | grep -aEiq '([0-9a-f]{2}:){5}[0-9a-f]{2}|serial|ssid|passphrase|[0-9]{1,3}[.][0-9]{1,3}[.][0-9]{1,3}[.][0-9]{1,3}'"
c "it records one plugin file time" sh -c "python3 -I \"$R/../kernel-boot/k612/rootfs-nand/gst-registry-mtime.py\" \"$U\" > /dev/null"
c "no workflow names a registry file outside the repository" sh -c "! grep -rq 'GST_REGISTRY' '$R/../.github'"
[ "$fail" = 0 ] && echo "gst-registry-input-test: all ok" || { echo "gst-registry-input-test: FAILED" >&2; exit 1; }
