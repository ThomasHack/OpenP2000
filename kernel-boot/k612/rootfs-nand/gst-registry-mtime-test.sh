#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# gst-registry-mtime-test.sh - offline test (host python3 only) of gst-registry-mtime.py on made-up
# registry bytes shaped like the real ones: plugin paths, a 64-bit time per plugin, device plugins
# with a small word after the time, and text that happens to read as a time.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
pass=0 fail=0
python3 -I - "$HERE/gst-registry-mtime.py" <<'PY' || fail=1
import importlib.util, struct, sys
spec = importlib.util.spec_from_file_location("m", sys.argv[1]); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
P = b"/usr/lib/arm-linux-gnueabihf/gstreamer-1.0/libgst%s.so\0"
def reg(names, t, dev=(), noise=b""):
    d = b"GstRegistry\0\0\0\0\0"
    for i, n in enumerate(names):
        d += P % n + b"\0" * (-len(P % n) % 4)
        d += struct.pack("<II", t, 1 if i in dev else 0) + struct.pack("<I", 1234 * (i + 1))
    return d + noise
bad = 0
def check(name, cond):
    global bad
    print(("ok   " if cond else "FAIL ") + name)
    bad += not cond
names = [b"a%d" % i for i in range(5)]
check("finds the time", m.mtime(reg(names, 1797646115)) == 1797646115)
check("device plugins (small word after the time) count", m.mtime(reg(names, 1797646115, dev=(1, 3))) == 1797646115)
check("ASCII text that reads as a time is ignored", m.mtime(reg(names, 1797646115, noise=b"description=" * 50)) == 1797646115)
for nm, d in (("no plugin names", b"\0" * 400), ("a plugin whose time differs", reg(names, 1797646115)[:-12] + reg([b"zz"], 1797646116)[16:] ),
              ("two times", reg(names, 1797646115) + reg(names, 1797646116))):
    try:
        m.mtime(d); check("refuses " + nm, False)
    except SystemExit:
        check("refuses " + nm, True)
sys.exit(1 if bad else 0)
PY
# the committed unit-made registry: one plugin file time, plausible (2026), for every plugin it names
U=$HERE/gst-registry-unit.dat
t=$(python3 -I "$HERE/gst-registry-mtime.py" "$U") && [ "$t" -gt 1790000000 ] && [ "$t" -lt 1900000000 ] &&
	echo "ok   the committed gst-registry-unit.dat records the plugin file time $t" || { echo "FAIL the committed gst-registry-unit.dat has no single plugin file time"; fail=1; }
[ "$fail" = 0 ] && echo "gst-registry-mtime-test: all ok" || { echo "gst-registry-mtime-test: FAILED" >&2; exit 1; }
