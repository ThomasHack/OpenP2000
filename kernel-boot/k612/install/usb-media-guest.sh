#!/bin/busybox sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# usb-media-guest.sh - /init of usb-media-test.sh's guest. Lines beginning with "@"
# are requests to usb-media-qmp.py; "RESULT ok|FAIL text" are the results.
/bin/busybox --install -s /bin
export PATH=/bin
mount -t proc proc /proc; mount -t sysfs sysfs /sys; mount -t devtmpfs devtmpfs /dev
mount -t tmpfs tmpfs /newroot; mkdir -p /newroot/dev /newroot/media
mount -o bind /dev /newroot/dev
M=/newroot/media/usb
ok() { echo "RESULT ok $*"; }
bad() { echo "RESULT FAIL $*"; }
t() { d=$1; shift; if "$@"; then ok "$d"; else bad "$d"; echo "  mounts:"; grep usb /proc/mounts; ls -la $M; fi; }
# until CMD holds, at most 15 s
until_() { u=0; until "$@" 2>/dev/null; do u=$((u + 1)); [ $u -lt 150 ] || return 1; sleep 0.1; done; }
mounted() { grep -q " $M/$1 " /proc/mounts; }
gone() { ! mounted "$1" && [ ! -e "$M/$1" ]; }
disks() { [ "$(ls /sys/block | grep -c '^sd')" = "$1" ]; }
plug() { echo "@plug $1 $2"; }
pull() { echo "@pull $1"; }
kill_mounter() { kill "$PID"; wait "$PID" 2>/dev/null; }
start() { /bin/p2000-usbmedia $M /mnt "${1:-0}" /bin/helper & PID=$!; }
printf '#!/bin/sh\necho "$*" >> /tmp/helper\ninsmod /exfat.ko\n' > /bin/helper; chmod 755 /bin/helper
SONG='Größe – Песня 漢字.mp3'

# files on the drives, written by the guest's own drivers
until_ test -b /dev/sda1
insmod /exfat.ko
fill() { mount -t "$1" ${3:+-o $3} "$2" /mnt && { mkdir -p /mnt/Album; echo song > "/mnt/Album/$SONG"; dd if=/dev/zero of=/mnt/big.bin bs=1M count=12 2>/dev/null; umount /mnt; }; }
fill vfat /dev/sda1 utf8=1 || bad "test setup: music"
pull music; until_ disks 0
for x in gpt bare bareex own odd; do
	plug $x 3; until_ disks 1; sleep 1
	case $x in gpt) fill exfat /dev/sda2 && fill vfat /dev/sda3 utf8=1 ;; own) mount -t vfat /dev/sda1 /mnt && echo x > /mnt/p2000-ssh.on && umount /mnt ;;
	bareex) fill exfat /dev/sda ;; *) fill vfat /dev/sda utf8=1 ;; esac || bad "test setup: $x"
	pull $x; until_ disks 0
done
rmmod exfat; sync
for x in music gpt bare bareex odd ntfs; do echo "@sum $x"; done; sleep 2

# ---- there at the start, not before the given uptime
plug music 1; until_ test -b /dev/sda1
up=$(cut -d. -f1 /proc/uptime); start $((up + 4)); sleep 1.5
t "a drive present at the start is not touched before the given uptime" gone MUSIC
t "then it is mounted under its label" until_ mounted MUSIC
now=$(cut -d. -f1 /proc/uptime); t "not early" test "$now" -ge $((up + 4))
o=$(awk -v m=$M/MUSIC '$2 == m { print $4 }' /proc/mounts)
echo "  options: $o"
case "$o" in ro,nosuid,nodev,noexec,*utf8*) ok "read-only, nosuid, nodev, noexec" ;; *) bad "options $o" ;; esac
t "FAT: UTF-8 file names" test -f "$M/MUSIC/Album/$SONG"
t "writing is refused" sh -c "! touch $M/MUSIC/x 2>/dev/null"
t "in the root: the same drive through a chroot's /media, and /dev/bus/usb with a node per device" \
	sh -c "[ -c /newroot/dev/bus/usb/001/001 ] && [ \$(ls /newroot/dev/bus/usb/*/* | wc -l) -ge 4 ]"

# ---- a second drive behind the hub: two partitions, an ESP, exFAT on demand, the same label
[ ! -e /tmp/helper ] && ok "exFAT is not loaded for a FAT drive" || bad "exFAT loaded early"
t0=$(cut -d. -f1 /proc/uptime); plug gpt 2.1
t "a drive plugged in later, behind a hub: exFAT, a UTF-8 label" until_ mounted 'Jürgen\\040♫\\0401'
t1=$(cut -d. -f1 /proc/uptime); echo "  plug to mount: about $((t1 - t0)) s"; t "within a few seconds" test $((t1 - t0)) -le 6
t "exFAT: UTF-8 file names" test -f "$M/Jürgen ♫ 1/Album/$SONG"
t "the exFAT module was loaded once, on demand" test "$(cat /tmp/helper)" = usbfs
t "the second partition: a label in use (in another case) gets a number" until_ sh -c "[ -d $M/music-2/Album ] || [ -d $M/MUSIC-2/Album ]"
t "the EFI System Partition is not mounted" sh -c "[ \$(ls $M | wc -l) = 3 ] && ! grep -q ' $M/EFI ' /proc/mounts"

# ---- pulled while a file is read
dd if="$M/MUSIC/big.bin" of=/dev/null bs=4k 2>/dev/null & R=$!
exec 7< "$M/MUSIC/big.bin"; dd bs=4k count=10 <&7 > /dev/null 2>&1
pull music
t "pulled while a file is open: unmounted, directory gone" until_ gone MUSIC
wait $R; dd bs=1M count=20 <&7 > /dev/null 2>/tmp/dd; t "the reader gets an error or an end, not a hang" true
t "the other drive stays" test -f "$M/Jürgen ♫ 1/Album/$SONG"
# the old file is still open: the disk has another name now
plug music 1; t "plugged in again with the old file still open" until_ test -f "$M/MUSIC/Album/$SONG"
exec 7<&-
pull gpt; t "both partitions go with their drive" until_ sh -c "[ \$(ls $M | wc -l) = 1 ]"
# out and in again before the mounter looks
kill -STOP $PID; pull music; until_ disks 0; plug music 1; until_ test -b /dev/sda1; kill -CONT $PID
t "pulled and plugged in again unnoticed: mounted anew, readable" until_ sh -c "echo 3 > /proc/sys/vm/drop_caches; cat '$M/MUSIC/big.bin' > /dev/null && [ \$(grep -c '$M/MUSIC ' /proc/mounts) = 1 ]"
pull music; until_ gone MUSIC

# ---- odd drives
plug bare 1; t "no partition table, no label: USB" until_ test -f "$M/USB/Album/$SONG"
plug bareex 3; t "a second drive without a label (exFAT): USB-2" until_ test -f "$M/USB-2/Album/$SONG"
pull bare; pull bareex; t "both gone" until_ sh -c "[ -z \"\$(ls $M)\" ]"
plug odd 1; until_ sh -c "[ -n \"\$(ls $M)\" ]"; echo "  odd label became: $(ls $M)"
t "a label with .. and / and an OEM character is one plain directory name" sh -c "[ \"\$(ls $M)\" = '_a_b _' ] && [ -d $M/_a_b\ _/Album ]"
pull odd; until_ sh -c "[ -z \"\$(ls $M)\" ]"
plug ntfs 1; until_ test -b /dev/sda; sleep 2; t "NTFS: not mounted" sh -c "[ -z \"\$(ls $M)\" ]"
dmesg | grep -q 'usb-media: sda: no FAT or exFAT file system' && ok "NTFS: the kernel log says why" || bad "NTFS: nothing in the log"
pull ntfs; until_ disks 0

# ---- OpenP2000's own stick, which init has read-write at /mnt at that moment
kill_mounter
plug own 1; until_ test -b /dev/sda1; sleep 0.5
mount -t vfat -o ro,utf8=1 /dev/sda1 /mnt && mount -o remount,rw,sync /dev/sda1 /mnt || bad "init's mount"
start; t "a stick init has mounted read-write is mounted too" until_ mounted P2000
t "read-only there, writable for init" sh -c "! touch $M/P2000/x 2>/dev/null && touch '/mnt/$SONG' && [ -f '$M/P2000/$SONG' ]"
mount -o remount,async /dev/sda1 /mnt && echo y > /mnt/y && mount -o remount,ro /dev/sda1 /mnt && ok "init's remounts (async, then read-only) still work" || bad "init's remounts"
kill_mounter; umount /mnt; start; t "started again: the mounts of the run before are replaced" until_ sh -c "[ \$(grep -c ' $M/P2000 ' /proc/mounts) = 1 ]"
# the other order: the mounter first, then init (its hot plug look comes up to 5 s later)
mount -t vfat -o ro,utf8=1 /dev/sda1 /mnt && mount -o remount,rw,sync /dev/sda1 /mnt && echo z > /mnt/z && mount -o remount,ro /dev/sda1 /mnt && [ -f "/mnt/$SONG" ] &&
	ok "init takes a stick the mounter had first (read-write, UTF-8 names)" || bad "init after the mounter"
USBMEDIA_DIR=$M; . /usb-media.sh
stick_ours && ok "stick_ours: a stick with a p2000-* file" || bad "stick_ours own"
pull own; t "init's stick pulled: gone from the media directory although /mnt still holds it" until_ gone P2000
umount -l /mnt
plug music 1; until_ mounted MUSIC; mount -o bind $M/MUSIC /mnt; stick_ours && bad "stick_ours: a music drive" || ok "stick_ours: not a music drive"; umount /mnt
stick_key /dev/sda1; echo "  key $sk"; case $sk in sda1:[0-9]*) ok "a drive's key has its sequence number" ;; *) bad "key $sk" ;; esac

# ---- idle cost
c0=$(cut -d' ' -f14,15 /proc/$PID/stat); sleep 5; c1=$(cut -d' ' -f14,15 /proc/$PID/stat); s0=$(grep ctxt /proc/$PID/status)
sleep 3; [ "$c0" = "$c1" ] && [ "$s0" = "$(grep ctxt /proc/$PID/status)" ] && ok "idle: no CPU time, not woken once" || bad "idle: $c0 / $c1"
echo "  memory: $(grep VmRSS /proc/$PID/status)"
pull music; until_ gone MUSIC
for x in music gpt bare bareex odd ntfs; do echo "@sum $x"; done; sleep 3
dmesg | grep usb-media | tail -n 40
echo "RESULT all done"
sleep 1; poweroff -f
