# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Thomas Hack
import pathlib
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
BRANDING = "kernel-boot/k612/branding"
UI = "native/crates/livi-ui/ui/assets/local"


def png(width, height):
    return b"\x89PNG\r\n\x1a\n" + struct.pack(">I4sII", 13, b"IHDR", width, height)


class Pcm30Assets(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = pathlib.Path(tmp.name)
        self.src, self.system, self.livi = self.dir / "assets", self.dir / "system", self.dir / "livi"
        (self.system / BRANDING).mkdir(parents=True)
        for name in ("make-brand.py", "make-bootlogo.py", "bootlogo.png"):
            shutil.copy(ROOT / BRANDING / name, self.system / BRANDING)

    def install(self, **files):
        for name, data in files.items():
            path = self.src / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        return subprocess.run([sys.executable, "-I", str(ROOT / "pcm30/assets.py"), "install", str(self.src),
                               str(self.system), str(self.livi)], capture_output=True, text=True)

    def installed(self):
        base = self.livi / UI
        return sorted(str(p.relative_to(base)) for p in base.rglob("*") if p.is_file())

    def splash(self):
        return (self.system / BRANDING / "local/splash.oms").read_bytes()[:8]

    def test_no_folder_is_the_public_version(self):
        r = self.install()
        self.assertEqual((r.returncode, self.installed()), (0, []), r.stderr)
        self.assertEqual(self.splash(), b"OMS1" + struct.pack("<HH", 400, 240))

    def test_one_file_alone_is_enough(self):
        r = self.install(**{"My Font.ttf": b"\0\1\0\0", "icons/home.svg": b"<svg/>"})
        self.assertEqual((r.returncode, self.installed()), (0, ["My Font.ttf", "icons/home.svg"]), r.stderr)
        self.assertEqual(self.splash()[:4], b"OMS1")
        self.assertIn("splash.png", r.stderr)

    def test_a_wrong_name_size_or_half_a_set_stops(self):
        for files, says in (({"splahs.png": png(400, 240)}, "not one of the names"),
                            ({"icons/house.svg": b"<svg/>"}, "not one of the names"),
                            ({"splash.png": png(800, 480)}, "is 800x480, not 400x240"),
                            ({"home-summer.png": png(400, 186)}, "home-winter.png is missing")):
            with self.subTest(says):
                shutil.rmtree(self.src, ignore_errors=True)
                r = self.install(**files)
                self.assertEqual(r.returncode, 1)
                self.assertIn(says, r.stderr)
                self.assertEqual(self.installed(), [])


if __name__ == "__main__":
    unittest.main()
