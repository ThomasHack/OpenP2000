#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# init-test.sh K612_DIR - offline checks of the INSTALL init (initramfs/init
# with install/init.patch): the main part of init (from 'say "init started' to
# the end) runs on the build host with every side effect stubbed, as the
# shared initramfs/quiet-test.sh does, in a temporary directory. Covers the
# install additions: the banner without a stick root, the cold-boot log on the
# stick, the update hygiene at every stick mount (autostart or not),
# p2000-diag.on, the carry archive from the stick (valid, with a seed,
# with names outside carry/, incomplete, and a kboot carry that wins), and
# when the hidden console is shown instead of the boot splash.
# Not part of the initramfs. Prints "ok:"/"FAIL:" lines; exit status =
# number of failures. Archives here are made of dummy bytes, never real keys.
set -u
export LC_ALL=C
K=$1
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
fails=0
ok() { echo "ok: install init: $*"; }
bad() { echo "FAIL: install init: $*"; fails=$((fails + 1)); }
patch -s -o "$T/init" "$K/initramfs/init" "$K/install/init.patch" > /dev/null || { echo "FAIL: install init: init.patch does not apply"; exit 1; }
sh -n "$T/init" && ok "patched init parses" || bad "patched init has a syntax error"

# newc NAME... : a newc archive on stdout; a NAME ending in / is a directory,
# other names get 8 dummy bytes.
newc() {
	python3 -I -c '
import sys
out = sys.stdout.buffer
def ent(i, name, mode, data):
    n = name.encode() + b"\0"
    h = b"070701" + b"".join(b"%08X" % v for v in (i, mode, 0, 0, 1, 0, len(data), 0, 0, 0, 0, len(n), 0))
    out.write(h + n + b"\0" * ((4 - (110 + len(n)) % 4) % 4) + data + b"\0" * ((4 - len(data) % 4) % 4))
for i, a in enumerate(sys.argv[1:], 1):
    ent(i, a.rstrip("/"), 0o40700 if a.endswith("/") else 0o100600, b"" if a.endswith("/") else b"dummy-x\n")
ent(0, "TRAILER!!!", 0, b"")
' "$@"
}
FULL="carry/ carry/dropbear carry/p2000-seed carry/authorized_keys carry/hostkey carry/hostapd.conf carry/udhcpd.conf carry/wlan0.addr"

# run SCENARIO: setup, run init's main part, trace in $T/out
run() {
	DIAGLIB=$K/install/diag.sh
	R=$T/r; rm -rf "$R"; mkdir -p "$R/dev" "$R/mnt" "$R/sys/block/sda/device" "$R/newroot/etc"
	echo running > "$R/sys/block/sda/device/state"
	MAXS=8 ROOT=1
	case "$1" in
	root) : > "$R/dev/sda1" ;;
	noroot) : > "$R/dev/sda1"; ROOT=0; MAXS=8 ;;
	nostick) ROOT=0; MAXS=64 ;;
	diagon) : > "$R/dev/sda1"; : > "$R/mnt/p2000-diag.on"; MAXS=9 ;;
	nodiaglib) : > "$R/dev/sda1"; DIAGLIB=$T/no-such-diag.sh ;;
	carry) : > "$R/dev/sda1"; newc $FULL > "$R/mnt/p2000-carry.cpio" ;;
	carryseed) : > "$R/dev/sda1"; newc $FULL carry/seed > "$R/mnt/p2000-carry.cpio" ;;
	carrybad) : > "$R/dev/sda1"; newc $FULL ../evil > "$R/mnt/p2000-carry.cpio" ;;
	carryinc) : > "$R/dev/sda1"; newc carry/ carry/dropbear carry/hostapd.conf > "$R/mnt/p2000-carry.cpio" ;;
	kboot) : > "$R/dev/sda1"; mkdir "$R/carry"; newc $FULL > "$R/mnt/p2000-carry.cpio" ;;
	esac
	{
		cat <<STUB
say() { echo "SAY \$*"; }
uptime_s() { echo 1.0; }
mirror() { :; }
irqs() { echo 0; }
collect() { echo "COLLECT \${1##*/}"; }
root_up() { echo ROOT_UP; [ $ROOT = 1 ] && : > "$R/new""root/etc/p2000-root"; [ $ROOT = 1 ]; }
autostart() { echo AUTOSTART; }
splash_console() { echo "SPLASH_CONSOLE \$*"; }
net_up() { echo NET_UP; return 0; }
stick_hygiene() { echo HYGIENE >&2; echo "renamed to update.done"; }
dmesg() { printf '%s\n' "[ 0.1] usb 1-1: new device" "[ 0.2] p2000-coldboot: sys +1ec: 00000fff -> 00000bbf (mask 00000440)" "[ 0.3] p2000-coldboot: sys: 20 of 21 as after stock Linux, 1 changed" \
	"[ 5.0] p2000-612: flash carry: SSH identity from nowhere, access point (ssid carplay_9f3a; passphrase from the flash state)" \
	"[ 8.6] p2000-612: ssh: SSH ready on 192.168.43.1:22 at 8.43 s (SHA256:FAKEfp0123456789+/abcdEFGH)" \
	"[ 9.0] wlan0: STA 11:22:33:44:55:66 IEEE 802.11: associated" "[ 9.1] usb 1-1: SerialNumber: FAKESERIAL0001" \
	"[ 9.2] p2000-612: vpu reg 0x05 = 0x1f, version 6.12.118, uptime 7.25"; }
sync() { :; }
mount() { echo "MOUNT \$*"; return 0; }
SLEEPS=0
sleep() { SLEEPS=\$((SLEEPS + 1)); echo "SLEEP \$1"; [ \$SLEEPS -ge $MAXS ] && exit 0; }
cat() { if [ "\$1" = /proc/cmdline ]; then echo "console=tty0 rdinit=/init"; else command cat "\$@"; fi; }
STUB
		# diag.sh and the masking helpers, which init sources and defines before its main part
		sed -n '/^diag_ok=$/,/^boot_mask() /p' "$T/init" | sed "s#/lib/p2000/diag.sh#$DIAGLIB#g"
		sed -n '/^say "init started/,$p' "$T/init"
	} | sed -e "s#/run/p2000-net.status#$R/net.status#g" -e "s#/run/p2000-update.status#$R/update.status#g" \
	        -e "s#/dev/sd\[a-z\]#$R/dev/sd[a-z]#g" -e "s#/sys/block/#$R/sys/block/#g" -e "s#/mnt#$R/mnt#g" \
	        -e "s#/newroot/#$R/newroot/#g" -e "s#/carry.tmp/carry#@CTC@#g" -e "s#/carry#$R/carry#g" -e "s#@CTC@#$R/carry.tmp/carry#g" -e 's#\[ -b "\$d" \]#[ -e "$d" ]#' \
	        -e 's#< /proc/kmsg#< /dev/null#' > "$T/test.sh"
	sh "$T/test.sh" > "$T/out" 2>&1
	sleep 0.3 2>/dev/null || sleep 1	# background net_up stub
}
has() { grep -q -- "$1" "$T/out"; }
banners() { grep -c '^####   USB stick with p2000-root.sqsh was not found' "$T/out"; }

run root
before() { a=$(grep -n -m1 -- "$1" "$T/out" | cut -d: -f1); b=$(grep -n -m1 -- "$2" "$T/out" | cut -d: -f1); [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]; }
before HYGIENE ROOT_UP && has "SAY stick: update renamed to update.done" && [ "$(cat "$R/update.status")" = "renamed to update.done" ] &&
	ok "update hygiene at the stick mount, before the stick root and the autostart; result in /run/p2000-update.status" || bad "hygiene: $(tr '\n' '|' < "$T/out")"
c=$R/mnt/p2000-diag/run1/coldboot.txt
[ "$(wc -l < "$c")" -eq 2 ] && ! grep -qv p2000-coldboot "$c" && has "SAY stick: cold-boot register log saved (2 lines)" &&
	ok "cold-boot register lines copied to p2000-diag/run1/coldboot.txt (kmsg.log beside it)" || bad "coldboot.txt"
[ -s "$R/mnt/p2000-diag/run1/kmsg.log" ] && ok "kernel log still saved" || bad "kmsg.log missing"
# what init writes to the stick passes diag.sh's masking (fake values in the real line formats)
k=$R/mnt/p2000-diag/run1/kmsg.log
! grep -q -E 'carplay_9f3a|FAKEfp0123456789|192\.168\.43\.1|11:22:33:44:55:66|FAKESERIAL0001' "$k" "$c" &&
	grep -q 'access point (ssid carplay_<id>; passphrase from the flash state)' "$k" && grep -q 'SSH ready on <ip4>:22 at 8.43 s (SHA256:<fp>)' "$k" &&
	grep -q 'STA <addr> IEEE 802.11: associated' "$k" && grep -q 'SerialNumber: <serial>' "$k" &&
	ok "kmsg.log: network name, SSH fingerprint, IPv4, MAC and USB serial number masked, one line per line kept" || bad "kmsg.log masking: $(grep -c . "$k") $(grep -E 'carplay|SHA256|SerialNumber|STA' "$k" | head -4 | tr '\n' '|')"
grep -q 'vpu reg 0x05 = 0x1f, version 6.12.118, uptime 7.25' "$k" && grep -q '^\[ 0.1\] usb 1-1: new device$' "$k" &&
	ok "kmsg.log: register values, versions and uptime figures untouched" || bad "kmsg.log: analysis values rewritten"
# collect() (snap-quiet.txt, snap-NNN.txt): the same masking over the whole snapshot; the commands are stubbed, the lines are planted
CT=$T/collect.sh
{	sed -n '/^diag_ok=$/,/^boot_mask() /p' "$T/init" | sed "s#/lib/p2000/diag.sh#$K/install/diag.sh#g"
	sed -n '/^collect() {/,/^}/p' "$T/init"
	cat <<'STUB'
ps() { echo "  937 root /usr/bin/avahi-publish-service -f LIVI _airplay._tcp 40431 deviceid=11:22:33:44:55:66 flags=0x4 pi=0a1b2c3d-1111-2222-3333-444455556666 pk=a1b2c3d4a1b2c3d4a1b2c3d4a1b2c3d4"; }
ifconfig() { echo "wlan0 HWaddr 00:E0:4C:AA:BB:CC inet addr:192.168.43.1 inet6 addr: fe80::1c2b:3cff:fe00:1/64 Scope:Link"; }
dumpleases() { echo "11:22:33:44:55:66 192.168.43.23 phone-host 3600"; }
dmesg() { echo "[ 8.6] p2000-612: ssh: SSH ready (SHA256:FAKEfp0123456789+/abcdEFGH) ssid carplay_9f3a"; echo "[ 9.0] vpu reg 0x05 = 0x1f"; }
netstat() { :; }
cat() { case "$1" in /proc/uptime) echo "77.50 12.00" ;; /proc/version) echo "Linux version 6.12.118" ;; /sys/class/*|/proc/*) echo "stub $1" ;; *) command cat "$@" ;; esac; }
tail() { echo "hostapd: wlan0: STA 11:22:33:44:55:66 IEEE 802.11: authenticated"; }
STUB
	echo 'mkdir -p "$1.d"; collect "$1.d/snap.txt"'
} > "$CT"
mkdir -p "$T/ct"; DIAG_DIR=$T/ct/diag sh "$CT" "$T/ct/x" > "$T/ct/out" 2>&1
s=$T/ct/x.d/snap.txt
[ -s "$s" ] && ! grep -q -E 'FAKEfp0123456789|carplay_9f3a|192\.168\.43\.|11:22:33:44:55:66|00:E0:4C|fe80::1c2b|0a1b2c3d-1111|a1b2c3d4a1b2c3d4' "$s" &&
	grep -q 'pi=<id> pk=<id>' "$s" && grep -q '(SHA256:<fp>) ssid carplay_<id>' "$s" && grep -q '<ip6>' "$s" && grep -q '^== uptime$' "$s" && grep -q '^77.50 12.00$' "$s" && grep -q 'reg 0x05 = 0x1f' "$s" &&
	ok "snapshot (snap-quiet.txt, snap-NNN.txt): addresses, fingerprint, network name, pairing id and accessory key masked; sections, uptime and register values kept" ||
	bad "snapshot masking: $(grep -c . "$s" 2>&1) $(grep -E 'pi=|SHA256|inet|STA' "$s" 2>&1 | head -4 | cut -c1-120 | tr '\n' '|')"

[ "$(banners)" = 0 ] && has AUTOSTART && has "SAY no carry archive: no Wi-Fi or SSH this boot" && [ "$(cat "$R/net.status")" = none ] &&
	ok "stick root found: no banner, autostart, no carry: network status none" || bad "root case: $(banners) banners"
has "MOUNT -o remount,ro $R/dev/sda1 $R/mnt" && [ "$(tail -n 1 "$T/out")" = "SLEEP 60" ] && ok "still goes quiet (stick read-only, sleep 60)" || bad "not quiet"

run nodiaglib
[ ! -s "$R/mnt/p2000-diag/run1/kmsg.log" ] && [ ! -s "$R/mnt/p2000-diag/run1/coldboot.txt" ] && has AUTOSTART && has "SAY stick: update renamed" && [ "$(tail -n 1 "$T/out")" = "SLEEP 60" ] &&
	ok "diag.sh missing: no unmasked line is written to the stick (kmsg.log, coldboot.txt empty), the start goes on to the autostart and quiet" || bad "no diag.sh: $(wc -c < "$R/mnt/p2000-diag/run1/kmsg.log" 2>&1) bytes; $(tail -n 2 "$T/out" | tr '\n' '|')"

run noroot
[ "$(banners)" -ge 2 ] && has "SAY stick: update renamed" && ! has AUTOSTART &&
	ok "stick without p2000-root.sqsh: banner on the screen (when quiet, then every minute), hygiene still done" || bad "noroot: $(banners) banners"
run nostick
[ "$(banners)" -ge 5 ] && ! has HYGIENE && grep -q "^####   Insert the OpenP2000 stick" "$T/out" &&
	ok "no stick at all: the banner every fifth heartbeat and at quiet ($(banners) times), nothing touched" || bad "nostick: $(banners) banners"
has "^  cold: \[ 0.2\] p2000-coldboot: sys +1ec: 00000fff -> 00000bbf" && has "^  cold: \[ 0.3\] p2000-coldboot: sys: 20 of 21 as after stock" &&
	! has "^  cold: .*usb 1-1" && ok "heartbeat shows the cold-boot fixup result lines" || bad "cold lines in the heartbeat"

run diagon
has "SAY p2000-diag.on on the stick: full diagnostics" && has "COLLECT snap-008.txt" && ! has "remount,ro" &&
	ok "p2000-diag.on: full diagnostics (snapshots, stick stays -o sync)" || bad "diag.on: $(tail -n 3 "$T/out" | tr '\n' '|')"

# The boot splash (research/boot-branding.md): the console only on request.
run root
! has SPLASH_CONSOLE && ok "splash: a normal boot never asks for the console" || bad "splash: console asked for on a normal boot: $(grep SPLASH_CONSOLE "$T/out" | head -n 1)"
run diagon
has "SPLASH_CONSOLE p2000-diag.on on the stick" && before "SPLASH_CONSOLE p2000-diag.on" ROOT_UP &&
	ok "splash: p2000-diag.on shows the console at the stick mount, before the root" || bad "splash: diag.on did not show the console"
run nostick
grep -q "^SPLASH_CONSOLE no root after" "$T/out" && [ "$(grep -n -m1 '^SPLASH_CONSOLE' "$T/out" | cut -d: -f1)" -gt "$(grep -n '^heartbeat 2:' "$T/out" | cut -d: -f1)" ] &&
	ok "splash: no root: the console from the third heartbeat (~18 s), not before" || bad "splash: no-root console timing: $(grep -n 'SPLASH_CONSOLE\|^heartbeat' "$T/out" | head -n 4 | tr '\n' '|')"
run noroot
has "SPLASH_CONSOLE no root" && ok "splash: a stick without a root: the console" || bad "splash: noroot"
grep -q 'p2000.autostart=0) say "autostart off (p2000.autostart=0)"; splash_console "autostart off"' "$T/init" &&
	grep -q 'p2000-autostart.off on the stick)"; splash_console "p2000-autostart.off"' "$T/init" &&
	ok "splash: the autostart switched off shows the console" || bad "splash: autostart off does not show the console"

run carry
has "SAY carry archive taken from the stick (p2000-carry.cpio)" && has NET_UP && [ -f "$R/carry/hostapd.conf" ] && [ ! -e "$R/carry.tmp" ] &&
	[ "$(ls -ld "$R/carry" | cut -c1-10)" = drwx------ ] && [ "$(ls -l "$R/carry/hostkey" | cut -c1-10)" = -rw------- ] &&
	[ "$(ls -l "$R/carry/dropbear" | cut -c1-10)" = -rwx------ ] && ! grep -q dummy-x "$T/out" &&
	ok "p2000-carry.cpio: unpacked to /carry (0700, files 0600, dropbear 0700), net_up started, contents never printed" || bad "carry: $(grep SAY "$T/out" | tr '\n' '|')"
before "SAY carry archive taken" ROOT_UP && ok "carry before the stick root (the autostart's LIVI config needs it)" || bad "carry order"
run carryseed
has "SAY p2000-carry.cpio holds a seed" && [ ! -e "$R/carry" ] && ! has NET_UP && [ "$(cat "$R/net.status")" = none ] &&
	ok "an archive with a seed is refused (seeds are single use)" || bad "carryseed"
run carrybad
has "SAY p2000-carry.cpio holds names outside carry/: ignored" && [ ! -e "$R/carry" ] && [ ! -e "$R/evil" ] && [ ! -e "$T/evil" ] &&
	ok "an archive with a name outside carry/ is refused before unpacking" || bad "carrybad"
run carryinc
has "SAY p2000-carry.cpio is incomplete: ignored" && [ ! -e "$R/carry" ] && [ ! -e "$R/carry.tmp" ] && ok "an incomplete archive is refused, nothing left in RAM" || bad "carryinc"
run kboot
[ "$(grep -c '^NET_UP' "$T/out")" = 1 ] && has "SAY carry archive present" && ! has "SAY carry archive taken" &&
	ok "a kboot carry (initrd) wins: net_up once, the stick archive untouched" || bad "kboot carry: $(grep -c NET_UP "$T/out") net_up"
# The cold-start carry from the flash belongs to the NAND variant only (install/init-nand.patch).
grep -q 'flash-carry\|ubifs\|carry\.started\|userdata' "$T/init" && bad "the install init reads the flash" ||
	ok "the install init has no flash carry (userdata, UBIFS): only zImage-install-nand* read it"
echo "install init checks failed: $fails"
exit "$fails"
