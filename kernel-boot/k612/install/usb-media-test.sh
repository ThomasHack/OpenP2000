#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# usb-media-test.sh - offline test of the USB drive mounter (install/p2000-usbmedia.c)
# under QEMU with real hot plugging:
#
#   rtk proxy sh kernel-boot/k612/install/usb-media-test.sh
#
# A 6.12.118 kernel from the spike's sources (read-only; built in a volume of its
# own) for qemu "virt", with xHCI, a USB hub, usb-storage, FAT and exFAT (a module,
# as on the unit). usb-media-qmp.py plugs and unplugs drives when the guest
# (usb-media-guest.sh) asks for it. The program under test is the unit's binary
# (nolibc, ARM). Covered: a drive there at the start and one plugged in later;
# behind a hub; two partitions; an EFI System Partition; no partition table; no
# label, equal labels, odd labels; UTF-8 names on FAT and exFAT; the exFAT module
# loaded on demand; NTFS left alone; read-only, nosuid, nodev, noexec; the image
# files unchanged; pulled while a file is read; pulled and plugged in again; init's
# read-write stick at /mnt at the same time; a restart of the mounter; no CPU time
# while idle; /dev/bus/usb inside the root. NOT covered: the unit's MUSB port and
# its timing, real drives.
# Needs docker images p2000-k419:0.3 and p2000-emulation:0.1, and the network once
# for mkfs (dosfstools, exfatprogs, gdisk). Output: kernel-boot/build/k612/usb-media/.
# Touches no unit.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
K612=$(cd "$HERE/.." && pwd)
OUT=$K612/../build/k612/usb-media
SRC=${K612_SRC_VOLUME:-p2000-k612-src}
SCRATCH=${K612_USBMEDIA_SCRATCH:-p2000-k612-usbmedia-scratch}
TOOLS=p2000-usbmedia-mkfs:1
rm -rf "$OUT/work" && mkdir -p "$OUT/work"
docker volume create "$SCRATCH" > /dev/null
docker image inspect "$TOOLS" > /dev/null 2>&1 || docker build -q -t "$TOOLS" - > /dev/null <<'DF'
FROM debian:trixie-slim
RUN apt-get update -q && apt-get install -y -q --no-install-recommends dosfstools exfatprogs gdisk fdisk && rm -rf /var/lib/apt/lists/*
DF

# ---- 1. kernel, the program ----------------------------------------------------------
docker run --rm -v "$SRC":/orig:ro -v "$SCRATCH":/q -v "$K612":/k612:ro -v "$OUT/work":/w p2000-k419:0.3 sh -euc '
export ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf-
export KBUILD_BUILD_TIMESTAMP="2026-12-23 00:00:00 UTC" KBUILD_BUILD_USER=p2000 KBUILD_BUILD_HOST=k612-usbmedia
S=/orig/linux-6.12.118 O=/q/out
mkdir -p $O
if [ ! -f $O/.config ]; then
make -s -C $S O=$O allnoconfig
C="$S/scripts/config --file $O/.config"
for s in ARCH_MULTI_V7 ARCH_VIRT AEABI MMU PRINTK PRINTK_TIME TTY SERIAL_AMBA_PL011 SERIAL_AMBA_PL011_CONSOLE BLK_DEV_INITRD RD_GZIP \
         DEVTMPFS PROC_FS SYSFS TMPFS SHMEM BINFMT_ELF BINFMT_SCRIPT MULTIUSER FUTEX FILE_LOCKING POSIX_TIMERS EPOLL BLOCK MODULES MODULE_UNLOAD \
         HIGH_RES_TIMERS COMPAT_32BIT_TIME NET PCI PCI_HOST_GENERIC USB_SUPPORT USB USB_PCI USB_XHCI_HCD SCSI BLK_DEV_SD USB_STORAGE \
         PARTITION_ADVANCED MSDOS_PARTITION EFI_PARTITION VFAT_FS NLS NLS_CODEPAGE_437 NLS_ISO8859_1; do $C --enable $s; done
make -s -C $S O=$O olddefconfig
$C --module EXFAT_FS; $C --set-str FAT_DEFAULT_IOCHARSET iso8859-1
make -s -C $S O=$O olddefconfig
fi
for s in PCI_HOST_GENERIC USB_XHCI_HCD USB_STORAGE BLK_DEV_SD VFAT_FS EFI_PARTITION MSDOS_PARTITION NLS_ISO8859_1 NET DEVTMPFS; do
  grep -q "^CONFIG_$s=y" $O/.config || { echo "test kernel: CONFIG_$s not built in" >&2; exit 1; }
done
grep -q "^CONFIG_EXFAT_FS=m" $O/.config || { echo "test kernel: exFAT is not a module" >&2; exit 1; }
make -s -C $S O=$O -j$(nproc) zImage modules > /w/kbuild.log 2>&1 || { tail -30 /w/kbuild.log >&2; exit 1; }
cp $O/arch/arm/boot/zImage $O/fs/exfat/exfat.ko /w/
NL=$S/tools/include/nolibc
arm-linux-gnueabihf-gcc -Os -static -nostdlib -fno-asynchronous-unwind-tables -fno-ident -Wall -Wextra -Werror \
  -I $NL -include $NL/nolibc.h -DP2000_NOLIBC -o /w/p2000-usbmedia /k612/install/p2000-usbmedia.c -lgcc
arm-linux-gnueabihf-strip /w/p2000-usbmedia
cd /w && rm -rf ir && mkdir -p ir/bin ir/proc ir/sys ir/dev ir/mnt ir/tmp ir/newroot
cp /opt/busybox-armel/bin/busybox p2000-usbmedia ir/bin/; cp exfat.ko ir/; cp /k612/install/usb-media-guest.sh ir/init; cp /k612/install/usb-media.sh ir/
chmod 755 ir/bin/* ir/init
(cd ir && find . | sort | cpio -o -H newc 2>/dev/null) | gzip -9 > initramfs.cpio.gz
'
# ---- 2. the drives -----------------------------------------------------------------------
docker run --rm -e LC_ALL=C.UTF-8 -v "$OUT/work":/w "$TOOLS" sh -euc '
cd /w
part() { dd if="$2" of="$1" bs=512 seek="$3" conv=notrunc status=none; rm -f "$2"; }	# part DISK FS SECTOR
fat() { rm -f "$1"; truncate -s "$2" "$1"; shift 2; mkfs.vfat "$@" > /dev/null; }
exf() { rm -f "$1"; truncate -s "$2" "$1"; shift 2; mkfs.exfat "$@" > /dev/null; }
mbr() { rm -f "$1"; truncate -s "$2" "$1"; printf "label: dos\n2048,,%s\n" "$3" | sfdisk -q "$1" > /dev/null; }
mbr music.img 80M c;  fat p 79M -F 32 -n MUSIC p; part music.img p 2048
mbr own.img 40M c;    fat p 39M -F 32 -n P2000 p; part own.img p 2048
# a Mac-like GPT drive: an EFI System Partition, exFAT, and a FAT16 with a label used before
rm -f gpt.img; truncate -s 120M gpt.img
sgdisk -n 1:2048:+4M -t 1:ef00 -c 1:"EFI System Partition" -n 2:16384:+50M -t 2:0700 -n 3:131072:+40M -t 3:0700 gpt.img > /dev/null
fat p 4M -n EFI p; part gpt.img p 2048
exf p 50M -L "Jürgen ♫ 1" p; part gpt.img p 16384
fat p 40M -F 16 -n music p 2>/dev/null; part gpt.img p 131072
# no partition table; no label
fat bare.img 40M -F 32 bare.img
exf bareex.img 40M bareex.img
# labels that are no directory name: ".. " and "a/b" (written into the image: mkfs refuses them)
fat odd.img 40M -F 32 -n "ODDLABELXYZ" odd.img
perl -0777 -i -pe "s/ODDLABELXYZ/..\/a\/b \x81   /g" odd.img
[ $(stat -c %s odd.img) = 41943040 ]
# not ours to read
rm -f ntfs.img; truncate -s 20M ntfs.img; printf "\353R\220NTFS    " | dd of=ntfs.img conv=notrunc status=none
printf "\125\252" | dd of=ntfs.img bs=1 seek=510 conv=notrunc status=none
'
# ---- 3. the boot -----------------------------------------------------------------------------
docker run --rm --entrypoint python3 -v "$OUT/work":/w -v "$HERE":/i:ro p2000-emulation:0.1 -I /i/usb-media-qmp.py /w > "$OUT/boot.log" 2>&1 || true
grep '^RESULT' "$OUT/boot.log" | tr -d '\r' > "$OUT/results.txt"
cat "$OUT/results.txt"
n=$(grep -c '^RESULT FAIL' "$OUT/results.txt" || true)
grep -q '^RESULT all done' "$OUT/results.txt" || { echo "RESULT host: the guest did not finish (see $OUT/boot.log)"; exit 1; }
echo "RESULT host: $(grep -c '^RESULT ok' "$OUT/results.txt") ok, $n FAIL; log $OUT/boot.log"
[ "$n" = 0 ]
