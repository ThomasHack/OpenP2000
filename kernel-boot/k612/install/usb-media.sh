# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# usb-media.sh (NAND-ROOT install kernel, /lib/p2000/usb-media.sh): music and
# video drives beside OpenP2000's own sticks. Sourced by init; functions only.
# research/usb-media-20261223.md.
#
#   init       keeps what it always did with a stick that is OURS (stick_ours
#              below): /mnt, the settings and switches on it, the update rule,
#              the diagnostic record. Any other drive is left alone: it is
#              looked at read-only for a moment and never written to.
#   mounter    /bin/p2000-usbmedia (p2000-usbmedia.c) mounts every FAT and exFAT
#              partition, OURS or not, read-only below /newroot/media/usb/ for
#              the media player. usbmedia_tick starts it.

USBMEDIA=${USBMEDIA:-/bin/p2000-usbmedia}
USBMEDIA_DIR=${USBMEDIA_DIR:-/newroot/media/usb}
USBMEDIA_MNT=${USBMEDIA_MNT:-/mnt}
USBMEDIA_SYS=${USBMEDIA_SYS:-/sys}
USBMEDIA_ROOT_OK=${USBMEDIA_ROOT_OK:-/newroot/etc/p2000-root}
# Not before this uptime: a drive present at power-on would otherwise be read
# (and its files indexed) while the phone sets its session up.
USBMEDIA_NOTBEFORE_S=${USBMEDIA_NOTBEFORE_S:-35}
USBMEDIA_MODHELPER=${USBMEDIA_MODHELPER:-/bin/p2000-autostart}

# stick_key DEV: DEV's name and its disk's sequence number (new for every plug-in) in $sk
stick_key() {
	sk=${1##*/}; sk_q=
	{ read -r sk_q < "$USBMEDIA_SYS/block/${sk%%[0-9]*}/diskseq"; } 2>/dev/null
	sk=$sk:$sk_q
}
# Devices init has looked at and leaves alone, until they are plugged in again.
stick_passed=
stick_pass() { stick_key "$1"; stick_passed="$stick_passed $sk"; }
stick_is_passed() { stick_key "$1"; case "$stick_passed " in *" $sk "*) return 0 ;; esac; return 1; }

# stick_esp DEV: an EFI System Partition (a GPT drive made on a Mac begins with an empty one)
stick_esp() {
	while read -r se_l; do
		case $se_l in PARTNAME=[Ee][Ff][Ii]\ [Ss]ystem\ [Pp]artition) return 0 ;; esac
	done 2>/dev/null < "$USBMEDIA_SYS/class/block/${1##*/}/uevent"
	return 1
}

# stick_ours: the file system at /mnt is a stick for the unit, not a music
# drive: its top directory has a p2000-* file or directory (switches, settings,
# images, an earlier p2000-diag), an update, a zImage or a rootfs.img, or it is
# empty (a blank stick plugged in to fetch the diagnostic record). FAT names
# match in any case.
stick_ours() {
	for so_f in update update.done zImage rootfs.img; do [ -e "$USBMEDIA_MNT/$so_f" ] && return 0; done
	so_other=
	for so_f in "$USBMEDIA_MNT"/*; do
		case ${so_f##*/} in
		[pP]2000-* | [oO][pP][eE][nN][pP]2000*) return 0 ;;
		'*' | [sS]ystem\ [vV]olume\ [iI]nformation | '$RECYCLE.BIN' | LOST.DIR) ;;
		*) so_other=1 ;;
		esac
	done
	[ -z "$so_other" ]
}

# usbmedia_other_fs: a USB disk is there whose partition is exFAT or NTFS: nothing
# init could mount, however long it waited.
usbmedia_other_fs() {
	for uo_d in "$NAND_DEV"/sd[a-z]*; do
		[ -e "$uo_d" ] || continue
		case $(dd if="$uo_d" bs=512 count=1 2>/dev/null | head -c 11 | tail -c 8 | tr -d '\0') in EXFAT* | NTFS*) return 0 ;; esac
	done
	return 1
}

# usbmedia_tick (init's main loop): the mounter runs once a root is in use; again
# if it ever ended, at most 3 starts. No program is run otherwise.
usbmedia_pid= usbmedia_starts=0
usbmedia_tick() {
	[ -f "$USBMEDIA_ROOT_OK" ] || return 0
	if [ -n "$usbmedia_pid" ]; then
		kill -0 "$usbmedia_pid" 2>/dev/null && return 0
		usbmedia_pid=
		say "usb-media: the mounter ended"
	fi
	[ "$usbmedia_starts" -lt 3 ] && [ -x "$USBMEDIA" ] || return 0
	usbmedia_starts=$((usbmedia_starts + 1))
	"$USBMEDIA" "$USBMEDIA_DIR" "$USBMEDIA_MNT" "$USBMEDIA_NOTBEFORE_S" "$USBMEDIA_MODHELPER" < /dev/null > /dev/null 2>&1 &
	usbmedia_pid=$!
}
