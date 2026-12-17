#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# read-timing-test.sh - host test of ark_nand_ro.c's read timing (touches no unit):
#
#   rtk proxy sh kernel-boot/k612/nand/read-timing-test.sh [DRIVER.c]
#
# The block between ARK-RTIMING-BEGIN and ARK-RTIMING-END of ark_nand_ro.c is
# extracted unchanged, with the driver's ARK_PAGE_SIZE, ARK_OOB_SIZE and
# ARK_NAND_CR_STOCK, and compiled with gcc -Wall -Wextra -Werror (and with
# ASan/UBSan) into read-timing-test.c, which runs it against a simulated
# controller. install/inner.sh runs the same test in every NAND kernel build.
# Runs in the build image p2000-k419:0.3. Output and log:
# kernel-boot/build/k612/nand-state/read-timing-test.txt (ignored).
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
DRV=${1:-$HERE/ark_nand_ro.c}
DRV=$(cd "$(dirname "$DRV")" && pwd)/$(basename "$DRV")
OUT=$HERE/../../build/k612/nand-state
mkdir -p "$OUT"
docker run --rm --network none -v "$HERE":/nand:ro -v "$DRV":/drv.c:ro -v "$OUT":/out p2000-k419:0.3 sh -euc '
cd /tmp
n=$(grep -c "ARK-RTIMING-\(BEGIN\|END\)" /drv.c)
[ "$n" = 2 ] || { echo "ark_nand_ro.c: the read timing markers are missing" >&2; exit 1; }
sed -n "/ARK-RTIMING-BEGIN/,/ARK-RTIMING-END/p" /drv.c > rtiming.inc
grep -E "^#define (ARK_PAGE_SIZE|ARK_OOB_SIZE|ARK_NAND_CR_STOCK)[[:space:]]" /drv.c > rtiming-defs.inc
[ "$(wc -l < rtiming-defs.inc)" = 3 ] || { echo "ark_nand_ro.c: constants not found" >&2; exit 1; }
cp /nand/read-timing-test.c .
W="-std=gnu11 -O2 -Wall -Wextra -Werror -Wno-unused-function -fno-strict-aliasing"
gcc $W -o rt-test read-timing-test.c
gcc $W -fsanitize=address,undefined -fno-sanitize-recover=all -o rt-test-san read-timing-test.c
set +e
{
  echo "== read timing: $(wc -l < rtiming.inc) lines extracted from ark_nand_ro.c (sha256 $(sha256sum rtiming.inc | cut -c1-16))"
  ./rt-test; rc1=$?
  echo "== the same under ASan/UBSan"
  ./rt-test-san > san.txt 2>&1; rc2=$?
  [ $rc2 = 0 ] && tail -n 1 san.txt || cat san.txt
  [ $rc1 = 0 ] && [ $rc2 = 0 ]
} > /out/read-timing-test.txt 2>&1; rc=$?
cat /out/read-timing-test.txt
exit $rc'
