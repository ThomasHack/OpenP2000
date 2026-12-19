#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
"""gst-registry-mtime.py FILE: the plugin file time a GStreamer registry was made against.

A registry records, for each plugin file it names, the file's size and modification time;
GStreamer rescans a plugin whose file differs in either. A registry made on the unit by the
image with SOURCE_DATE_EPOCH=E (every file in the squashfs has time E) therefore records E for
every plugin. This prints that E: the one 32-bit little-endian value in a plausible time range,
followed by a zero or small word (a 64-bit time_t), that the file holds at least once per
plugin file it names (aligned, as the records are). It
exits 1 with a message when there is no such value (a file of another format). build.sh uses it
to give the NAND root's files that time (mksquashfs -all-time), and gst-registry.sh checkunit
proves the result with the root's own GStreamer.
"""
import collections, struct, sys

def mtime(data):
    n = data.count(b"/gstreamer-1.0/libgst")
    if n == 0:
        raise SystemExit("gst-registry-mtime: the file names no plugin file")
    c = collections.Counter()
    for i in range(0, len(data) - 7, 4):
        v = struct.unpack_from("<I", data, i)[0]
        # a time_t is 64 bits: the next word is its (zero) high half, or a small count; text
        # that happens to read as a time is followed by more text
        if 1_400_000_000 <= v <= 2_300_000_000 and struct.unpack_from("<I", data, i + 4)[0] < 0x10000:
            c[v] += 1
    ok = [v for v, k in c.items() if k >= n]
    if len(ok) != 1:
        raise SystemExit("gst-registry-mtime: no single plugin time found in the file (%d plugins, candidates %s)"
                         % (n, sorted(ok) or "none"))
    return ok[0]

if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: gst-registry-mtime.py FILE")
    print(mtime(open(sys.argv[1], "rb").read()))
