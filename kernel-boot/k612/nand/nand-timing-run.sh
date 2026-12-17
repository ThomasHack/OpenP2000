#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# Run nand-timing on the unit over one SSH login (the owner types the password;
# ssh asks for it, this script never sees it). Flashes nothing. Order: copy to
# the unit's RAM, compare the hash, `check`, and only if that shows the expected
# register and speed, `sweep`; then the driver's status, and the copy is removed.
#
#   sh kernel-boot/k612/nand/nand-timing-run.sh KNOWN_HOSTS
#
# KNOWN_HOSTS: the verified pin (ssh/config/known_hosts). Waits up to 10 minutes
# for the unit's network. Output also goes to build/k612/nand-timing/run-*.txt.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
BIN=$HERE/../../build/k612/nand-timing/nand-timing
IP=192.168.43.1 R=/tmp/nand-timing
[ $# = 1 ] && [ -s "$1" ] || { echo "usage: $0 KNOWN_HOSTS (the verified pin)"; exit 2; }
[ -s "$BIN" ] || { echo "build it first: nand-timing-test.sh"; exit 1; }
D=$(mktemp -d /tmp/nt.XXXXXX) || exit 1
cp "$1" "$D/pin"	# a path without spaces for ssh
LOG=$(dirname "$BIN")/run-$(date +%Y%m%d-%H%M%S).txt
S() { ssh -F /dev/null -o StrictHostKeyChecking=yes -o UserKnownHostsFile="$D/pin" -o ControlPath="$D/c" "$@"; }
trap 'S -O exit root@$IP 2>/dev/null; rm -rf "$D"' EXIT
say() { echo "$*" | tee -a "$LOG"; }
# on CMD: run it on the unit, show and log the output, return its exit status
on() { { S -o BatchMode=yes root@$IP "$1"; echo $? > "$D/rc"; } 2>&1 | tee -a "$LOG"; return "$(cat "$D/rc")"; }

echo "Join the unit's Wi-Fi now (car parked, phone's CarPlay not running). Waiting..."
i=0
until nc -z -G 2 $IP 22 2>/dev/null; do
	i=$((i + 1)); [ $i -lt 200 ] || { say "the unit did not answer on port 22: nothing done"; exit 1; }
	sleep 1
done
echo "The unit answers. Type its SSH password when asked."
S -o ControlMaster=yes -o ControlPersist=yes -f -N root@$IP || { say "login failed: nothing done"; exit 1; }

want=$(shasum -a 256 "$BIN" | cut -d' ' -f1)
S -o BatchMode=yes root@$IP "cat > $R && chmod 700 $R" < "$BIN" || { say "copy failed: nothing done"; exit 1; }
got=$(S -o BatchMode=yes root@$IP "sha256sum $R" | cut -d' ' -f1)
[ "$got" = "$want" ] || { say "the copy's hash differs: not run"; on "rm -f $R"; exit 1; }
say "copied, hash matches"

rc=0
say "== check"
on "$R check" || rc=$?
us=$(sed -n 's/^trp=15 treh=15 *\([0-9]*\)\..* stock$/\1/p' "$LOG" | tail -n 1)
if [ $rc != 0 ] || ! grep -q '^NAND_CR 0x006fffff,' "$LOG" || [ "${us:-0}" -lt 400 ] || [ "${us:-0}" -gt 1200 ]; then
	say "check is not as expected (exit $rc, ${us:-no} us/page): the sweep was NOT run"
	rc=1
else
	say "== sweep"
	rc=0; on "$R sweep" || rc=$?
	say "sweep exit $rc (0 clean to the floor, 3 stopped at a bad step)"
fi
say "== driver status"
on "grep -E '^(now_regs|mtd_ecc_stats|failed_steps|timeouts|max_bitflips)=' /sys/kernel/debug/ark_nand_ro/status; rm -f $R"
grep -q 'now_regs=NAND_CR 0x006fffff' "$LOG" && say "original timing confirmed" || say "ORIGINAL TIMING NOT CONFIRMED: power cycle the unit"
echo "Saved: $LOG"
echo "Finished. Switch the Mac back to your normal Wi-Fi."
exit $rc
