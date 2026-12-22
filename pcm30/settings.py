#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Thomas Hack
"""The Porsche PCM 3.0's values in files that otherwise belong to upstream.

  settings.py check   every value of settings.txt is in place (exit 1 if not)
  settings.py out     put upstream's values back, before a merge
  settings.py in      put ours in, after a merge

settings.txt holds blocks of whole lines, upstream's and ours. Every text must
be in its file exactly once. If one is not, nothing is written and the block is
named: upstream changed that place, so read it and update the block.
How to sync: README.md in this folder.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
MARKS = ("--- upstream", "--- ours", "--- end")


def blocks(path):
    out, name, why, part, texts = [], None, "", None, {}
    for n, line in enumerate(open(path, encoding="utf-8"), 1):
        bare = line.rstrip("\n")
        if bare in MARKS:
            want = MARKS[(MARKS.index(part) + 1) if part else 0]
            if bare != want or name is None:
                raise SystemExit("%s:%d: expected %r" % (path, n, want))
            if bare == MARKS[2]:
                out.append((name, why, texts[MARKS[0]], texts[MARKS[1]], n))
                part, texts = None, {}
            else:
                part = bare
                texts[part] = ""
        elif part:
            texts[part] += line
        elif bare.startswith("=== "):
            name = bare[4:]
        elif bare.startswith("# "):
            why = bare[2:]
        elif bare:
            raise SystemExit("%s:%d: outside a block: %s" % (path, n, bare))
    if part:
        raise SystemExit("%s: the last block has no end" % path)
    return out


def count(text, part):
    """How often part stands in text as whole lines."""
    return ("\n" + text).count("\n" + part)


def main(argv):
    if len(argv) != 2 or argv[1] not in ("check", "out", "in"):
        print(__doc__.strip())
        return 2
    mode, files, bad = argv[1], {}, []
    todo = blocks(os.path.join(HERE, "settings.txt"))
    for name, why, theirs, ours, line in todo:
        path = os.path.join(REPO, name)
        if name not in files:
            if not os.path.isfile(path):
                bad.append("%s: file is gone" % name)
                continue
            files[name] = open(path, encoding="utf-8", newline="").read()
        old, new = (ours, theirs) if mode == "out" else (theirs, ours)
        if mode == "check":
            old = ours
        if count(files[name], old) != 1:
            state = "is there %d times" % count(files[name], old)
            bad.append("%s (settings.txt, block ending at line %d, %s): the text %s" % (name, line, why, state))
        elif mode != "check":
            files[name] = ("\n" + files[name]).replace("\n" + old, "\n" + new)[1:]
    if bad:
        print("\n".join(bad), file=sys.stderr)
        print("%d of %d blocks do not fit; nothing written" % (len(bad), len(todo)), file=sys.stderr)
        return 1
    if mode != "check":
        for name, text in files.items():
            with open(os.path.join(REPO, name), "w", encoding="utf-8", newline="") as f:
                f.write(text)
    print("%s: %d blocks in %d files" % (mode, len(todo), len(files)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
