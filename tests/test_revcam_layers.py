# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
"""The camera driver's layer order puts the UI over the camera in every reading of the
LCD controller's order registers (0x60, 0x64) that fits what was seen, see display_take()."""
import re
import unittest
from itertools import permutations
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[1] / "kernel-boot/k612/src/revcam/ark-revcam.c"
UI, OSD2, GAUGES, CAMERA, PHONE = LAYERS = ("OSD1", "OSD2", "OSD3", "VIDEO1", "VIDEO2")
# the layers the fields are named after, in register order
FIELDS = (CAMERA, UI, OSD2, GAUGES, PHONE)


def fields(p0, p1):
    return tuple(p0 >> s & 7 for s in (0, 8, 16, 24)) + (p1 & 7,)


def by_height(f):
    """Each field is its layer's height. Bottom to top."""
    return [layer for _, layer in sorted(zip(f, FIELDS))]


def readings():
    """The same, and: the fields are places, from the bottom up or from the top
    down, and hold layer numbers, given to the layers in any way."""
    yield by_height
    for number in permutations(LAYERS):
        yield lambda f, n=number: [n[i] for i in f]
        yield lambda f, n=number: [n[i] for i in reversed(f)]


def over(order, a, b):
    return order.index(a) > order.index(b)


FIRMWARE = fields(0x03000204, 0x00033001)
FIRST_SWAP = fields(0x03000402, 0x00033001)


def fits(read):
    """Seen on the car: the phone's picture under the UI and under the gauges; with
    the first driver's swap the camera over the UI."""
    order = read(FIRMWARE)
    return over(order, UI, PHONE) and over(order, GAUGES, PHONE) and over(read(FIRST_SWAP), CAMERA, UI)


def define(name):
    return int(re.search(r"#define %s\s+(0x[0-9a-f]+)" % name, SOURCE.read_text()).group(1), 16)


class Layers(unittest.TestCase):
    def test_height_does_not_fit(self):
        self.assertFalse(fits(by_height))

    def test_the_ui_is_over_the_camera_in_all_that_fit(self):
        f = fields(define("PRIO0_CAMERA"), define("PRIO1_CAMERA"))
        self.assertEqual(sorted(f), [0, 1, 2, 3, 4])
        left = [r for r in readings() if fits(r)]
        self.assertEqual(len(left), 30)
        self.assertTrue(all(over(r(f), UI, CAMERA) for r in left))
        # and if the camera over the UI had another cause
        self.assertTrue(over(by_height(f), UI, CAMERA))


if __name__ == "__main__":
    unittest.main()
