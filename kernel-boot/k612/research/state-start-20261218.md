# Loading the state at start: what was made cheaper, what was not (2026-12-18)

Offline work only; nothing here has run on the car. Labels as in
[boot-kernel-next-20261218.md](boot-kernel-next-20261218.md): **[H]** car logs,
**[V]** source or offline test, **[I]** inference.

## 1. The flash carry's userdata read (0.43 s of CPU per start) [changed]

`install/flash-carry.sh` mounts userdata (ubi1, read-only UBIFS, journal replay in RAM)
at every cold start to look for three files of a unit provisioned under the stock
system. On the owner's unit it finds none (`SSH identity from nowhere (none in
userdata)`, run3 bootlog) [H].

Now the result "nothing" is kept in the flash state (`/r/state/carry/userdata.none`,
outside `root/`, 0600 in 0700) with a fingerprint; while the fingerprint is equal the
mount is skipped. The fingerprint is a SHA-256 over the memo's version and file list,
the UBI device's and volume's sysfs numbers (PEBs, bad PEBs, max/mean erase counter,
reserved LEBs, data bytes, LEB size), the first 4 KiB of LEB 0 (UBIFS superblock, with
the file system's UUID) and all of LEB 1 (the master node area), read through
`/dev/ubi1_0` (read-only UBI device; about 64 page reads, nothing mounted).

Why that is enough: every read-write mount of UBIFS writes a new master node (with a
new sequence number) before any other write (`fs/ubifs/super.c` `mount_ubifs`; the same
code in the stock 3.4 kernel) [V], so any change a stock start makes to a file also
changes LEB 1. A new file system (format, factory image) changes the superblock. What
it does not see: a raw writer that changes LEBs 2 and up but leaves LEB 0's first
4 KiB and LEB 1 byte for byte as they were (no UBIFS writer does that). The cost of a
stale memo would be a missing SSH identity from userdata, not a safety problem: SSH
then works as on a unit without one (Settings > SSH access). Only "nothing" is ever
remembered; nothing private is copied into the state.

Invalidated by: any byte of those areas, any of those sysfs numbers, another memo
version or file list (a test checks that the list equals the `fc_copy` lines), a memo
that is cut short, empty or a link (a power cut while it is written: new file, sync,
rename, sync), a flash state that is not mounted read-write (then neither read nor
written). Userdata (mtd7) is never written: the checks that it is attached read-only
on a non-writeable MTD come first, and the memo path mounts nothing at all.

Expected: about 0.35 s of CPU at every start after the first (0.43 s mount [H] minus
~64 page reads and a SHA-256 of 128 KiB [I]); the carry runs beside the autostart, so
this is CPU handed back to the start, not a step off a serial path.

## 2. p2000-statefs's check (0.22 s) [changed, same verdict]

`p2000-statefs up` classifies the 25 blocks of p2000-state before attaching. Every
block with an erase-counter header and an empty VID header ("UBI header only", the free
PEBs: 9 on the car [H]) was read whole (63 more pages each) to prove it erased. That
read only decides between blank-ubi (an interrupted first format, whose header-only
blocks are then erased) and foreign; with a valid layout volume the verdict is ours,
ours-novol or foreign from the volume table alone, whatever such blocks hold [V,
`classify`]. The whole-block reads now run after the scan and only when no layout
volume was found: the same verdict in every case, about 570 page reads (~0.18 s at the
5,4 timing [I]) fewer at every start. The verdict line says how many were not read.

## 3. Copying the state files in (part of 0.17 s) [changed]

The 12 files were copied with a subshell, a `mkdir` and a `cp` each (36 processes, a
few ms each on the A5 [I]); now one `mkdir` and one `cp` per directory (3 of each); a
directory whose `cp` fails is copied file by file as before. `df` lost its three-step
pipe. Expected ~0.1 s [I]. Reads the flash state only; nothing written.

## 4. UBIFS recovery of p2000-state (0.22 s) [not changed]

Power is cut, never unmounted, so every read-write mount recovers (and commits). The
cheaper forms all change when the state becomes writable: a read-only mount first with
`remount,rw` later moves the work but bind mounts made from a read-only mount stay
read-only (`MNT_READONLY` is copied), and writers (bluetoothd, usbmuxd's lockdown
records, WirePlumber) would meet `EROFS` until then; a clean unmount needs an ACC-off
signal the system does not handle. A smaller journal (fewer buds to scan) would need a
new format of the state. Left as it is.

## 5. Checks

- `install/nand-test.sh`: 171 ok (148 before), 23 new for the memo.
- `nand/state-nandsim-test.sh` (QEMU, nandsim): new scenarios `blankdata` (an EC
  header with data behind it, no layout volume: foreign, nothing erased) and `oursfree`
  (free PEBs not read whole; data behind one: still ours), and a copy-in check (a file
  that cannot be copied costs only itself): 79 ok, 0 FAIL. Two earlier runs had
  failures outside these changes: a power-cut cycle whose master-node cut UBIFS
  logged as `ubifs_scan: bad node` before recovering (the test counts any error
  line), and a restart that could not unmount because the guest's BusyBox has no
  `pgrep`/`pkill`, so `stop_sync` never stopped flash-sync (now `ps` and `kill`).
- On the car: `state: ours ...; N of the header-only blocks not read whole`, the
  interval `p2000-statefs up` → `ubi2: attaching`, and at the second start `flash
  carry: no SSH identity from userdata (userdata: unchanged since it was last read ...)`
  with no `ubi1:userdata` UBIFS mount line.
