#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# Build and test nand-timing.c offline (touches no unit):
#
#   rtk proxy sh kernel-boot/k612/nand/nand-timing-test.sh
#
# 1. the tool against a simulated controller (nand-timing-sim.h), including
#    every kind of read fault; the simulator fails the run if a rule is broken
#    (only the read fields change, stock value back before anything else runs);
# 2. the static ARM binary for the unit, and its refusals under qemu-user (Docker's binfmt).
# Output: kernel-boot/build/k612/nand-timing/nand-timing
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=$HERE/../../build/k612/nand-timing
mkdir -p "$OUT"
docker run --rm --network none -v "$HERE":/n:ro -v "$OUT":/out p2000-k419:0.3 sh -euc '
W="-std=gnu11 -O2 -Wall -Wextra -Werror"
mkdir /t
gcc $W -DNAND_TIMING_TEST -I/n -fsanitize=address,undefined -o /t/sim /n/nand-timing.c
arm-linux-gnueabihf-gcc $W -static -march=armv7-a -mfpu=vfpv4-d16 -mfloat-abi=hard -D_FILE_OFFSET_BITS=64 -o /out/nand-timing /n/nand-timing.c
arm-linux-gnueabihf-strip /out/nand-timing
fails=0 n=0
# t NAME EXIT PATTERN [VAR=value...] -- ARGS
t() {
	name=$1 want=$2 pat=$3; shift 3; n=$((n + 1))
	envs=; while [ "$1" != -- ]; do envs="$envs $1"; shift; done; shift
	rc=0; out=$(env $envs /t/sim "$@" 2>&1) || rc=$?
	if [ $rc = "$want" ] && echo "$out" | grep -qE -- "$pat"; then echo "ok   $name"
	else echo "FAIL $name (exit $rc, wanted $want, /$pat/)"; echo "$out" | sed "s/^/     /"; fails=$((fails + 1)); fi
}
E0="end cr 0x006fffff"
t "check writes no register"            0 "$E0 writes 0 fast_reads 0"   -- check
t "sweep: clean down to the floor 4,3"  0 "$E0 .* min 7$"                -- sweep
t "sweep: floor 2,1 goes on to 2,1"     0 "$E0 .* min 3$"                -- sweep --floor 2,1
t "sweep: reports the fastest step"     0 "fastest clean step: trp=4 treh=3" -- sweep
t "wrong data stops the sweep"          3 "$E0 .* min 9$"   SIM_LIMIT=10 SIM_FAULT=data  -- sweep
t "uncorrectable stops the sweep"       3 "$E0 .* min 9$"   SIM_LIMIT=10 SIM_FAULT=ecc   -- sweep
t "extra corrected bits stop it"        3 "$E0 .* min 9$"   SIM_LIMIT=10 SIM_FAULT=flips -- sweep
t "a failed read stops it"              3 "$E0 .* min 9$"   SIM_LIMIT=10 SIM_FAULT=err   -- sweep
t "the last clean step is named"        3 "fastest clean step: trp=6 treh=6" SIM_LIMIT=10 SIM_FAULT=data -- sweep
t "uncorrectable: one burst, no more"   3 "fast_reads 8 "   SIM_LIMIT=30 SIM_FAULT=ecc   -- sweep
t "a register that does not change"     3 "did not take"    SIM_FAULT=stuck -- sweep
t "worn cells alone do not stop it"     0 "min 7$"          SIM_BASEFLIPS=1 -- sweep
t "other start value: refused"          1 "writes 0"        SIM_CR=0x00643334 -- sweep
t "unclean stock reads: refused"        1 "writes 0"        SIM_STOCKBAD=1 -- sweep
t "blank pages: refused"                1 "writes 0"        SIM_BLANK=1 -- sweep
t "restore after a kill"                0 "$E0 writes 1"    SIM_CR=0x00643fff -- restore
t "restore leaves unknown values alone" 1 "writes 0"        SIM_CR=0x00000000 -- restore
t "odd page count"                      0 "$E0"             -- sweep --pages 13 --passes 1
for a in "" "bogus" "sweep --floor 1,1" "sweep --floor 4" "sweep --pages 0" "sweep --pages 4096" "sweep --pages 5x" "sweep --mtd"; do
	t "usage: [$a]" 2 "usage:" -- $a
done
/t/sim sweep --floor 2,1
echo "== ARM binary"
arm-linux-gnueabihf-readelf -h /out/nand-timing | grep -E "Type|Machine|Flags"
arm-linux-gnueabihf-readelf -d /out/nand-timing | grep -q NEEDED && { echo "FAIL not static"; fails=$((fails + 1)); }
echo "$n tests, $fails failed"
[ $fails = 0 ]
'
# the ARM binary itself, under Docker's qemu-user (binfmt); no /dev/mem in the container
for c in "2:" "1:check" "1:sweep" "1:restore"; do
	rc=0; docker run --rm --network none -v "$OUT":/out:ro p2000-k419:0.3 /out/nand-timing ${c#*:} > /dev/null 2>&1 || rc=$?
	[ "$rc" = "${c%%:*}" ] && echo "ok   ARM binary, [${c#*:}] without the hardware: exit $rc" ||
		{ echo "FAIL ARM binary, [${c#*:}]: exit $rc"; exit 1; }
done
ls -l "$OUT/nand-timing" | awk '{print $5 " bytes"}'
shasum -a 256 "$OUT/nand-timing" | cut -d' ' -f1
