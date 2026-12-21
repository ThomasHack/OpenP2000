# SPDX-License-Identifier: GPL-3.0-or-later
"""Panel macros of the device trees, checked on the preprocessed source."""

import re
import shutil
import subprocess
import unittest
from pathlib import Path

K612 = Path(__file__).resolve().parents[1] / "kernel-boot" / "k612"
CC = shutil.which("clang") or shutil.which("gcc") or shutil.which("cc")


def preprocess(name):
    out = subprocess.run(
        [CC, "-E", "-P", "-nostdinc", "-undef", "-x", "assembler-with-cpp",
         "-I", str(K612), "-I", str(K612 / "install"), "-I", str(K612 / "nand"),
         str(K612 / name)],
        check=True, capture_output=True, text=True).stdout
    return re.sub(r"\s+", " ", out)


@unittest.skipUnless(CC, "no C preprocessor")
class PanelVariants(unittest.TestCase):
    def has(self, text, *wanted):
        for w in wanted:
            self.assertIn(w, text)

    def test_cic_is_the_default(self):
        t = preprocess("install/ark1668-p2000-install-nand-mcutx.dts")
        self.assertNotIn("P2000_PANEL", t)
        self.has(t, "clock-frequency = <40500000>; hactive = <1280>; vactive = <480>; "
                    "hfront-porch = <60>; hback-porch = <10>; hsync-len = <16>; "
                    "vfront-porch = <5>; vback-porch = <4>; vsync-len = <5>; "
                    "hsync-active = <1>; vsync-active = <0>;",
                 "p2000,splash = <0x0b400000 1280 480 5120>;",
                 "<0x054 0x00f807ff 0x00c00095>", "<0x080 0xffffffff 0x0b400000>",
                 "<0x078 0xffffffff 0x001e0500>", "<0x170 0xffffffff 0x001e0500>",
                 "width = <1280>; height = <480>; stride = <5120>;")

    def test_pcm30(self):
        t = preprocess("install/ark1668-p2000-install-nand-mcutx-pcm30.dts")
        self.assertNotIn("P2000_PANEL", t)
        self.has(t, "hactive = <400>; vactive = <240>; hfront-porch = <480>; "
                    "hback-porch = <92>; hsync-len = <47>; vfront-porch = <2>; "
                    "vback-porch = <14>; vsync-len = <4>; hsync-active = <0>; vsync-active = <0>;",
                 "<0x054 0x00000000 0x00000000>",
                 "<0x080 0xffffffff 0x0b658000>",
                 "<0x078 0xffffffff %#010x>" % (240 << 12 | 400),
                 "width = <400>; height = <240>; stride = <1600>;")
        # nothing of the 1280x480 panel is left
        for gone in ("1280", "<480>;", "5120", "0x001e0500", "p2000,splash"):
            self.assertNotIn(gone, t.replace("hfront-porch = <480>;", ""))


if __name__ == "__main__":
    unittest.main()
