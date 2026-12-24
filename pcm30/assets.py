#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Thomas Hack
"""The owner's own pictures, icons and font from pcm30/assets/ (never in this repository).

  assets.py check ASSETS                 the files there have the right names, kinds and sizes
  assets.py install ASSETS OPENP2000 LIVI   check, then put them where the build reads them

What is not in ASSETS is the public version's: OpenP2000's start picture, and in the interface
its own icons and pictures and Roboto. Without the folder everything is.
The build calls `install` on its own copies of the two repositories.
"""
import hashlib
import os
import shutil
import struct
import subprocess
import sys

KERNEL = "kernel-boot/k612/branding/local"
PUBLIC_SPLASH = "kernel-boot/k612/branding/bootlogo.png"
UI = "native/crates/livi-ui/ui/assets/local"
# name: (width, height), or the kind of another file; which repository, target
PICTURES = {
    "splash.png": ((400, 240), "openp2000", KERNEL + "/splash.oms"),
    "carplay.png": ((60, 60), "livi", UI + "/carplay.png"),
    "android-auto.png": ((60, 60), "livi", UI + "/android-auto.png"),
    "carplay-icon-120.png": ((120, 120), "livi", UI + "/carplay-icon-120.png"),
    "carplay-icon-180.png": ((180, 180), "livi", UI + "/carplay-icon-180.png"),
    "carplay-icon-256.png": ((256, 256), "livi", UI + "/carplay-icon-256.png"),
    "home-summer.png": ((400, 186), "livi", UI + "/home-summer.png"),
    "home-winter.png": ((400, 186), "livi", UI + "/home-winter.png"),
    # The font's weights; the lines are checked by livi-ui/build.rs
    "theme.conf": ("theme", "livi", UI + "/theme.conf"),
}
# The icons livi-ui/build.rs puts in place of LIVI's (LOCAL_ICONS, BAR_ICONS)
ICONS = """adjust android arrow-head-down arrow-head-left arrow-head-right arrow-head-up bluetooth camera check configurate coupe
delete external globe home information lock logo-android-auto logo-apple-carplay microphone mobile mobile-status music-note north-arrow pause phone
play radar refresh reset return road skip-backward skip-forward steering-wheel stopwatch switch theme
tire trigger-finger usb view volume-up wifi""".split()
PICTURES.update({"icons/%s.svg" % n: ("icon", "livi", UI + "/icons/%s.svg" % n) for n in ICONS})


# Each of these is used only if all of its files are there.
TOGETHER = [("home-summer.png", "home-winter.png"), ("carplay.png", "android-auto.png"),
            ("carplay-icon-120.png", "carplay-icon-180.png", "carplay-icon-256.png")]


def own_files(src):
    """What is in src, and what is wrong with it: a name nothing reads, half a set."""
    names = [n for n in os.listdir(src) if not n.startswith(".") and n != "icons"]
    if os.path.isdir(os.path.join(src, "icons")):
        names += ["icons/" + n for n in os.listdir(os.path.join(src, "icons")) if not n.startswith(".")]
    known = {**PICTURES, **{n: ("font", "livi", UI + "/" + n) for n in names if n.endswith(".ttf") and "/" not in n}}
    bad = ["%s is not one of the names" % os.path.join(src, n) for n in sorted(names)
           if n not in known and not n.endswith((".md", ".txt"))]
    for group in TOGETHER:
        missing = [n for n in group if n not in names]
        if missing and len(missing) < len(group):
            bad.append("%s is missing, it goes with %s" % (" and ".join(os.path.join(src, n) for n in missing),
                                                          " and ".join(n for n in group if n in names)))
    return {n: known[n] for n in known if n in names}, bad


def problem(path, size):
    try:
        head = open(path, "rb").read(24)
    except OSError:
        return "is missing"
    if size == "theme":
        return None if b"font-weight-" in open(path, "rb").read() else "has no font-weight- line"
    if size == "font":
        return None if head[:4] == b"\0\1\0\0" else "is not a TrueType font"
    if size == "icon":
        return None if head[:4] == b"<svg" else "is not an SVG"
    if head[:8] != b"\x89PNG\r\n\x1a\n" or head[12:16] != b"IHDR":
        return "is not a PNG"
    got = struct.unpack(">II", head[16:24])
    return None if got == size else "is %dx%d, not %dx%d" % (got + size)


def install_splash(path, openp2000):
    out = os.path.join(openp2000, KERNEL, "splash.oms")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    tool = os.path.join(openp2000, "kernel-boot/k612/branding/make-brand.py")
    subprocess.run([sys.executable, "-I", tool, "png-to-oms", path, out], check=True, stdout=subprocess.DEVNULL)


def install_public_splash(openp2000):
    path = os.path.join(openp2000, PUBLIC_SPLASH)
    if p := problem(path, (400, 240)):
        sys.exit("%s %s" % (path, p))
    install_splash(path, openp2000)


def main(argv):
    if len(argv) not in (3, 5) or argv[1] != {3: "check", 5: "install"}[len(argv)]:
        print(__doc__.strip())
        return 2
    src = argv[2]
    if not os.path.lexists(src):
        if argv[1] == "install":
            install_public_splash(argv[3])
        print("none, the public version")
        return 0
    files, bad = own_files(src)
    bad += ["%s %s" % (os.path.join(src, n), p) for n, (size, _, _) in files.items()
           if (p := problem(os.path.join(src, n), size))]
    if bad:
        print("\n".join(bad) + "\n(pcm30/README.md lists the files)", file=sys.stderr)
        return 1
    for name, (_, repo, target) in files.items():
        path = os.path.join(src, name)
        if argv[1] == "install":
            out = os.path.join(argv[3] if repo == "openp2000" else argv[4], target)
            if out.endswith(".oms"):
                install_splash(path, argv[3])
            else:
                os.makedirs(os.path.dirname(out), exist_ok=True)
                shutil.copyfile(path, out)
        print("%s %s" % (hashlib.sha256(open(path, "rb").read()).hexdigest()[:16], name))
    if argv[1] == "install" and "splash.png" not in files:
        install_public_splash(argv[3])
    public = [n for n in PICTURES if n not in files] + ["*.ttf"] * (not any(n.endswith(".ttf") for n in files))
    if public:
        print("the public version's: " + " ".join(public))
        print("not in %s, the public version's instead: %s" % (src, " ".join(public)), file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
