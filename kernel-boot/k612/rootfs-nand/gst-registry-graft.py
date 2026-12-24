#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
"""gst-registry-graft.py UNIT IMAGE OUT PLUGIN...: the unit-made GStreamer registry with some plugins'
records taken from a registry made in the build.

For a change that adds plugins or changes plugin files that do not look at the machine (a parser, a
software audio decoder): their records say the same wherever they are made, so the unit's file can be
brought up to date without a unit. UNIT is gst-registry-unit.dat, IMAGE the registry that
GST_REGISTRY=image put into the new root. PLUGIN... names every plugin that is new or changed
(ogg for libgstogg.so); they get the file time of UNIT, all other records stay the unit's.

Refused: a PLUGIN with an external dependency (v4l2codecs, video4linux2: only a unit can say what
they have); a plugin of IMAGE that UNIT lacks or has with another size and that is not named; one
UNIT has and IMAGE lacks, other than those two device plugins. The proof that the result is good is
the build's gst-registry.sh checkunit (the root's own GStreamer: no rescan, the features of a full scan).
"""
import importlib.util
import os
import struct
import sys

spec = importlib.util.spec_from_file_location(
    "drop", os.path.join(os.path.dirname(os.path.abspath(__file__)), "gst-registry-drop.py"))
drop = importlib.util.module_from_spec(spec)
spec.loader.exec_module(drop)
DEVICE = {"v4l2codecs", "video4linux2"}


def table(data):
    return {n: data[s:e] for n, s, e in drop.records(data)}


def graft(unit, image, names):
    u, i = table(unit), table(image)
    if unit[:drop.HEADER] != image[:drop.HEADER]:
        raise SystemExit("gst-registry-graft: the two registries have different headers (GStreamer version or environment)")
    word = lambda rec, n: struct.unpack_from("<I", rec, 4 * n)[0]
    time = word(next(iter(u.values())), 1)
    for n in names:
        if n not in i:
            raise SystemExit("gst-registry-graft: %s is not in the image's registry" % n)
        if word(i[n], 2):
            raise SystemExit("gst-registry-graft: %s depends on the machine: only a unit can make its record" % n)
    odd = sorted(n for n in i if n not in names and (n not in u or word(u[n], 0) != word(i[n], 0)))
    if odd:
        raise SystemExit("gst-registry-graft: new or of another size, but not named: " + " ".join(odd))
    gone = sorted(set(u) - set(i) - DEVICE)
    if gone:
        raise SystemExit("gst-registry-graft: not in the image any more (gst-registry-drop.py): " + " ".join(gone))
    for n in names:
        rec = bytearray(i[n])
        struct.pack_into("<I", rec, 4, time)
        u[n] = bytes(rec)
    out = unit[:drop.HEADER] + b"".join(r + b"\0" * (-len(r) % 4) for r in u.values())	# the file's last record is not padded
    if [n for n, _, _ in drop.records(out)] != list(u):
        raise SystemExit("gst-registry-graft: the result does not read back")
    return out


if __name__ == "__main__":
    if len(sys.argv) < 5:
        raise SystemExit("usage: gst-registry-graft.py UNIT IMAGE OUT PLUGIN...")
    unit = open(sys.argv[1], "rb").read()
    new = graft(unit, open(sys.argv[2], "rb").read(), sys.argv[4:])
    open(sys.argv[3], "wb").write(new)
    print("gst-registry-graft: %d records before, %d now, %d -> %d bytes" % (
        len(drop.records(unit)), len(drop.records(new)), len(unit), len(new)))
