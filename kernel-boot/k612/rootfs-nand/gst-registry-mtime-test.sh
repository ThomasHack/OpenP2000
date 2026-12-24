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
# gst-registry-drop.py on the committed file: one record goes, every other byte stays
python3 -I - "$HERE/gst-registry-drop.py" "$U" <<'PY' || fail=1
import importlib.util, sys
spec = importlib.util.spec_from_file_location("d", sys.argv[1]); d = importlib.util.module_from_spec(spec); spec.loader.exec_module(d)
data = open(sys.argv[2], "rb").read()
recs = d.records(data)
bad = 0
def check(name, cond):
    global bad
    print(("ok   " if cond else "FAIL ") + "drop: " + name)
    bad += not cond
check("one record for each plugin file the registry names", len(recs) == data.count(b"/gstreamer-1.0/libgst") > 20)
n, s, e = recs[len(recs) // 2]
new = d.drop(data, [n])
check("only the asked record goes (%s)" % n, new == data[:s] + data[e:] and [r[0] for r in d.records(new)] == [r[0] for r in recs if r[0] != n])
for what, args in (("a plugin that is not there", (data, ["nosuchplugin"])), ("a file of another format", (b"\0" * 4096, [n]))):
    try:
        d.drop(*args); check("refuses " + what, False)
    except SystemExit:
        check("refuses " + what, True)
sys.exit(1 if bad else 0)
PY
# gst-registry-graft.py on the committed file (which also stands for the image's registry, with another file time)
python3 -I - "$HERE/gst-registry-graft.py" "$U" <<'PY' || fail=1
import importlib.util, struct, sys
spec = importlib.util.spec_from_file_location("g", sys.argv[1]); g = importlib.util.module_from_spec(spec); spec.loader.exec_module(g)
d = g.drop
unit = open(sys.argv[2], "rb").read()
bad = 0
def check(name, cond):
    global bad
    print(("ok   " if cond else "FAIL ") + "graft: " + name)
    bad += not cond
image = bytearray(d.drop(unit, sorted(g.DEVICE)))
for _, s, _ in d.records(bytes(image)):
    struct.pack_into("<I", image, s + 4, 1800000001)
image = bytes(image)
check("a named plugin gets the unit's file time: the same file back", g.graft(unit, image, ["opus"]).rstrip(b"\0") == unit.rstrip(b"\0"))
less = d.drop(unit, ["opus"])
new = g.graft(less, image, ["opus"])
check("a new plugin's record is added, the others stay", new.startswith(less) and [r[0] for r in d.records(new)] == [r[0] for r in d.records(less)] + ["opus"])
size = bytearray(image); s = [s for n, s, _ in d.records(image) if n == "opus"][0]; struct.pack_into("<I", size, s, 4711)
for what, args in (("a new plugin that is not named", (less, image, ["app"])), ("a changed plugin that is not named", (unit, bytes(size), ["app"])),
                   ("a device plugin", (unit, unit, ["v4l2codecs"])), ("a plugin that is not in the image", (unit, d.drop(image, ["opus"]), ["opus"])),
                   ("a plugin gone from the image", (unit, d.drop(image, ["opus"]), ["app"]))):
    try:
        g.graft(*args); check("refuses " + what, False)
    except SystemExit:
        check("refuses " + what, True)
sys.exit(1 if bad else 0)
PY
[ "$fail" = 0 ] && echo "gst-registry-mtime-test: all ok" || { echo "gst-registry-mtime-test: FAILED" >&2; exit 1; }
