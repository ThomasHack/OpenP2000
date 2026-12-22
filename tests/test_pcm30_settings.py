# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Thomas Hack
import pathlib
import subprocess
import sys
import unittest

TOOL = pathlib.Path(__file__).resolve().parents[1] / "pcm30" / "settings.py"


class Pcm30Settings(unittest.TestCase):
    def test_every_value_is_in_place(self):
        r = subprocess.run([sys.executable, "-I", str(TOOL), "check"], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)


if __name__ == "__main__":
    unittest.main()
