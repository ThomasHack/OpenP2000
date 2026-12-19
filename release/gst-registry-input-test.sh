#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# release/gst-registry-input-test.sh - offline test that build-release.sh checks GST_REGISTRY=<file> before it
# starts any work (no clone, no Docker build): a missing or empty file and GST_REGISTRY=none stop it at once.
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
[ "$fail" = 0 ] && echo "gst-registry-input-test: all ok" || { echo "gst-registry-input-test: FAILED" >&2; exit 1; }
