#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
"""gst-registry-drop.py REGISTRY OUT PLUGIN...: a GStreamer registry without some plugins' records.

For a trim that only removes plugin files (trim-nand.list): the unit-made registry stays good for
every other plugin, but gst-registry-select.sh refuses a file that names a plugin the root lacks.
PLUGIN is the file's middle part (soup for libgstsoup.so).

A 32-bit registry is a 72-byte header (magic, 64 bytes version, environment hash) and one record
per plugin, 4-byte aligned: file size, file time, dependency and feature counts (4 words), then the
strings name, description, file path, ... Records do not point at each other, so one can be cut
out. Nothing else is changed; a file that does not look like this is refused. The proof that the
result is good is the build's gst-registry.sh checkunit (the root's own GStreamer reads it).
"""
import re
import struct
import sys

MAGIC = 0x0DF0DEC0
HEADER = 72


def records(data):
    """[(plugin, start, end)] of every record; SystemExit when the layout is another one."""
    if len(data) < HEADER or struct.unpack_from("<I", data)[0] != MAGIC:
        raise SystemExit("gst-registry-drop: not a 32-bit GStreamer registry")
    out = []
    times = set()
    for m in re.finditer(rb"/usr/lib/[^\0]*/gstreamer-1\.0/libgst([A-Za-z0-9_]+)\.so\0", data):
        desc = data.rindex(b"\0", 0, m.start() - 1) + 1
        i = desc - 1
        while i and 32 <= data[i - 1] < 127:
            i -= 1
        # the last word before the name (the feature count) is small: its high byte is 0, so the
        # printable run ends at the record's 4 words
        start = i - 16
        if start < HEADER or start % 4:
            raise SystemExit("gst-registry-drop: no record in front of %s" % m.group(1).decode())
        size, mtime, ndeps, nfeat = struct.unpack_from("<4I", data, start)
        if not (0 < size < 1 << 26 and ndeps < 64 and nfeat < 4096):
            raise SystemExit("gst-registry-drop: implausible record of %s" % m.group(1).decode())
        times.add(mtime)
        out.append((m.group(1).decode(), start))
    if not out or out[0][1] != HEADER or len(times) != 1:
        raise SystemExit("gst-registry-drop: the records do not start after the header, or have several file times")
    ends = [s for _, s in out[1:]] + [len(data)]
    return [(n, s, e) for (n, s), e in zip(out, ends)]


def drop(data, names):
    recs = records(data)
    missing = sorted(set(names) - {n for n, _, _ in recs})
    if missing:
        raise SystemExit("gst-registry-drop: not in the registry: " + " ".join(missing))
    return data[:HEADER] + b"".join(data[s:e] for n, s, e in recs if n not in names)


if __name__ == "__main__":
    if len(sys.argv) < 4:
        raise SystemExit("usage: gst-registry-drop.py REGISTRY OUT PLUGIN...")
    src = open(sys.argv[1], "rb").read()
    new = drop(src, sys.argv[3:])
    open(sys.argv[2], "wb").write(new)
    print("gst-registry-drop: %d of %d records kept, %d of %d bytes" % (len(records(new)), len(records(src)), len(new), len(src)))
