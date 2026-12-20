# ARK1668 NAND for Linux 6.12: the driver (read-only except p2000-state) and tools

This directory is OpenP2000's NAND flash driver for the ARK1668 on Linux 6.12, with its
host tools and tests. The driver reads the unit's flash and writes only inside the project's
own state and addon partitions; the boot loaders and the rest of the flash are never written
by Linux.

Offline work of 2026-11-23 (read path, since proven on the unit) and
2026-12-06 (write path for the state partition: NOT run on the unit yet).
Analysis and evidence: [`../research/nand-driver-port.md`](../research/nand-driver-port.md)
section 6 (read path), [`../research/persistent-state.md`](../research/persistent-state.md)
(the state partition, its write path, tests and the on-unit rehearsal).
`../install/inner.sh` builds the driver into the NAND install kernels
(`MTD_NAND_ARK_RO=y`) and `p2000-statefs` into their initramfs; the spike
build does not use this directory.

| File | Purpose |
| --- | --- |
| `ark_nand_ro.c`, `Kbuild` | Controller driver for 6.12.118: read-only everywhere, program/erase only inside `p2000-state` (`state_rw`) and `p2000-addon`, each behind its own switch; built in by the NAND install kernels, also an out-of-tree module |
| `p2000-statefs.c` | The state partition's tool (check, up, wipe, detach, blocktest), static with the kernel's nolibc |
| `wguard-test.c`, `write_model_test.py`, `write-path-test.sh` | Host tests of the write path: the guard block extracted from the driver, the on-flash format against every programmed page of the stock raw dumps |
| `read-timing-test.c`, `read-timing-test.sh` | Host test of the read timing: the `ARK-RTIMING` block extracted from the driver, against a simulated controller (also run by every NAND kernel build) |
| `state-nandsim-test.sh`, `state-guest.sh` | QEMU + nandsim test of the state partition: formatting rules, refusals, binds, power cuts, bad blocks |
| `ark-nand-ro.dtsi` | Device tree fragment (optional: `nodt=1` creates the device from the module) |
| `build-scratch.sh` | Builds the module (W=1, `-Werror`) and `mtd_rawdump` in a private copy of the spike tree |
| `check_dump.py` | Host: verifies partition images, writes a per-block manifest, compares two dumps |
| `mtd_rawdump.c` | Stock 3.4: static read-only dump of pages with OOB |
| `decode_rawdump.py` | Host: checks such a dump against the ECC model |

## Build

```
rtk proxy sh kernel-boot/k612/nand/build-scratch.sh
```

It mounts the spike's volume `p2000-k612-src` read-only, copies the kernel
tree and build tree once into its own volume `p2000-k612-nand-scratch`, turns
on `MTD`, `MTD_RAW_NAND`, `MTD_UBI`, `UBIFS_FS`, `MTD_BLOCK` and
`MTD_CMDLINE_PARTS` as modules there (the spike has `CONFIG_MTD` off), and
builds. Output in `kernel-boot/build/k612/nand/` (ignored): `ark_nand_ro.ko`,
`mtd.ko`, `nandcore.ko`, `nand.ko`, `ubi.ko`, `ubifs.ko`, `crc16.ko`,
`load-order.txt`, `mtd_rawdump`, `SHA256SUMS`, and an empty
`w1-ark_nand_ro.log`.

The script prints the `Image` and `zImage` hashes before and after the
configuration change. They were equal on 2026-11-23, so the modules load into
the spike kernel as built that day without rebuilding it. Re-run the script
after any spike rebuild; if the spike is to carry MTD permanently,
`../verify.sh` (which requires `CONFIG_MTD` off) has to change too.

## Driver

Load order: `mtd.ko`, `nandcore.ko`, `nand.ko`, `ark_nand_ro.ko`.

| Parameter | Default | Meaning |
| --- | --- | --- |
| `register_mtd` | 0 | 0: READID and register report only; no reset, no scan, no MTD. 1: scan and register the MTD |
| `state_rw` | 1 built in, 0 as a module | 1: the write path for `p2000-state` (mtd12, 0x7c60000, 25 blocks) exists, closed until `state_write=1`; 0: read-only everywhere, no switch |
| `addon_split` | 1 | 1: rootfs (mtd6) ends at 0x5ba0000 (688 blocks) and `p2000-addon` (mtd14, the last 160 blocks of the stock rootfs range) is appended, unless a tail block carries the root image's UBI sequence number; 0: stock rootfs, no mtd14 (`research/ota-updates.md`, "Implementation (offline)") |
| `addon_write` | 0 at every boot | as `state_write`, for mtd14 alone and independent of it; refused without the split |
| `state_write` | 0 at every boot | run time only, root (0600): 1 adds `MTD_WRITEABLE` to mtd12 alone and opens the guard, 0 closes both; a command-line value is refused (the MTD is not registered yet); logged. Init sets it only with an opt-in (`install/nand-root.sh`) |
| `state_verify` | 1 | read every programmed page back through the decoder; a mismatch fails the write and switches writing off until the next boot |
| `nodt` | 0 | 1: create the platform device at `0xec000000` from the module (the spike device tree has no NAND node) |
| `rb_poll` | 0 | 0: fixed delay after a read command, as stock (65 us). 1: poll the ready bit as the P305 project's driver does, bounded at 400 ms |
| `chip_delay_us` | 65 | the delay for `rb_poll=0` |
| `init_regs` | 0 | 1: write stock's `NAND_CR = 0x006fffff` and `BCH_INT_MASK = 0xf` at probe; 0: keep what the previous kernel left and warn if `NAND_CR` differs |
| `read_timing` | `5,4` built in, `stock` as a module | `RD_TRP,RD_TREH` for ECC page reads, from `4,3` to `15,15`, or `stock` (= `15,15`); anything else is refused and means stock. Writable by root at run time (0644; see "Run-time switches" below). Used only if `NAND_CR` is exactly `0x006fffff` at probe and the self-check passes; see "Read timing" below. Not on the install-nand command line: the built-in default applies |
| `read_delay` | `onfi` built in, `stock` as a module | the delay after the read command for ECC page reads at the fast read timing: `onfi` = the chip's ONFI tR + 10 us (35 us for tR 25), only for READID `01 f1 80 1d` with tR 1..25, `rb_poll=0`, `chip_delay_us=65`, and after its own self-check; `stock` = 65 us. Anything else is refused and means stock. See "Read delay" below |
| `read_burst` | off (writable at run time; gained nothing measurable on the car) | inside a fast ECC page read only: copy the words with `readsl` instead of `readl` per word (no read barrier, a DSB on this kernel, after each of the ~520 words of a page). Same register reads in the same order; checked by the read timing's self-check; ends with the fast timing. See "Word copy" below |

Results: kernel log, and `/sys/kernel/debug/ark_nand_ro/status` (ID, register
values at probe and now, geometry, `mtd->ecc_stats`, and the driver's own
counters: `pages_read`, `dirty_pages`, `corrected_bits`, `ecc_area_flips`,
`failed_steps`, `last_failed_page`, `erased_steps`, `erased_bitflips`,
`max_bitflips`, `timeouts`, `blocked_cmds`, `blocked_data_out`; and for the
read timing `read_timing` (the same line as in the kernel log),
`read_timing_asked`, `read_timing_in_force` (`fast` or `stock`, for ECC page
reads), `read_timing_state`, `read_timing_selfcheck` (pages compared, blank,
skipped, the failing page and why, its duration in us),
`read_timing_fallbacks` (0 or 1, with the page, the fast read's return value
and its uncorrectable steps), `read_timing_fast_pages`, `read_timing_cr_writes`; for the read
delay `read_delay` (the kernel log's line), `read_delay_asked`, `read_delay_state`,
`read_delay_us` (short, stock, ONFI tR, the delay in force now: 65 at rest),
`read_delay_ready_bit` (the timing self-check's look at the ready bit: reads, busy at 1 us, late,
slowest ready in us), `read_delay_selfcheck` (pages compared, blank, skipped, pairs refused as
too similar, the failing page and why, us), `read_delay_short_pages`, `read_delay_writes`).
Also, without debugfs, the read-only parameter `stats`
(`/sys/module/ark_nand_ro/parameters/stats`): one line with the ECC page reads the MTD core asked
for (`reads`), the time spent in them (`read_us`, fallback re-reads included, and `us_per_read`),
`pages`, `fast_pages`, `short_pages`, `burst_pages`, `corrected_bits`, `failed_steps`, `timeouts`,
`fallbacks` and what is in force (`timing=fast(5,4)` or `stock(...)`, `delay_us`, `burst`). The
diagnostic dump records it in `flash-reads.txt` (`== ark_nand_ro ...`); debugfs `status` has
`read_calls` and `read_us` too. The page counters count only reads whose result is returned: a fast read
that was discarded and repeated at the stock timing is in none of them, nor in
`mtd->ecc_stats`.

Partitions: mtd0-mtd11 the stock table, mtd12 `p2000-state` (0x7c60000,
0x320000), mtd13 `stock-bbt` (0x7f80000 to the end: stock 3.4's flash
bad-block table), and with the split mtd14 `p2000-addon` (0x5ba0000,
0x1400000; mtd6 `rootfs` is then 0x5600000 long). The guard holds the two
areas with their own switches; `wguard-test.c` checks all pages and blocks
for every combination of the two (offline only: neither the split nor the
addon write path has run on the unit). Until 2026-12-06 mtd12 was `tail` (both): the split
changes no other number.

Write path (`state_rw=1`, open only after `state_write=1`; research/persistent-state.md sections 2.1 and 3): stock
3.4's sequence (SEQIN; per 1024-byte step encoder reset/enable, 256 words to
`NAND_DATA`, encoder off, FSM wait, 4 result words; 64 OOB bytes with the two
13-byte codes at 3 and 16 and 29..31 = ff; PAGEPROG; status), the core's
erase (ERASE1, 2 row cycles, ERASE2, status) and OOB program (bad-block
markers). Guarded three times: MTD flags (only mtd12 has `MTD_WRITEABLE`,
the master has not), the master's erase/write/markbad wrappers (range), and
the command latch (SEQIN/ERASE1 held until their address is complete, sent
only for a row inside `p2000-state`; PAGEPROG/ERASE2/data-out only after
that). Bounded waits; read-back of every programmed page; counters in
debugfs `status` (`pages_written`, `blocks_erased`, `verify_ok`,
`verify_failed`, `range_refused`, `guard_refused`, `enc_tail_nonff`, ...).

Read-only (everything but mtd12 always; mtd12 too until `state_write=1`) by construction:

- with `state_rw=0` the write hooks are stubs returning EROFS and the
  command latch sends only READ0, READSTART, RNDOUT, RNDOUTSTART, READID,
  STATUS, PARAM, GET FEATURES and RESET; any other opcode is dropped with its
  address bytes and counted in `blocked_cmds`; with `state_rw=1` program and
  erase opcodes pass only for rows inside `p2000-state` (above);
- `MTD_WRITEABLE` is cleared on the master before registration and masked on
  each of the 14 partitions, `p2000-state` included (only `state_write=1` adds it there later);
  `_panic_write`, `_lock`, `_unlock` are removed; with `state_rw=0`
  `_write_oob`, `_block_markbad` are removed and `_erase` is a stub; the
  probe fails if any partition is writeable;
- bad blocks: **in-memory table only**, built by the core's scan of the
  factory markers (OOB reads). `NAND_BBT_USE_FLASH` is forced off, no flash
  node is attached (so `nand-on-flash-bbt` cannot switch it on), and the core
  therefore neither searches for nor writes a flash table. `NAND_SKIP_BBTSCAN`
  and `NAND_BBT_NO_OOB_BBM` are not used;
- no partition is treated differently from another.

Waits: the BCH decoder wait is bounded at 20 ms and fails the read with
`-ETIMEDOUT`; with `rb_poll=1` the ready wait is bounded at 400 ms and fails
the read. With `rb_poll=0` there is no wait loop in the driver at all. The
core's own waits (reset: 250 ms status poll) are bounded.

ECC: an uncorrectable 1024-byte step is counted in `mtd->ecc_stats.failed`
(the core then returns `-EBADMSG`); corrected bits are counted in
`ecc_stats.corrected` and the worst step is returned as `max_bitflips`. A
step the decoder does not call clean is first tested as an erased chunk
(`nand_check_erased_ecc_chunk`, up to 7 zero bits).

## Read timing

Built and tested offline on 2026-12-17; **not run on the unit yet** (the measurement it rests on
was: [research/nand-read-timing-20261217.md](../research/nand-read-timing-20261217.md)).

- `NAND_CR` bits 19:16 (`RD_TRP`) and 15:12 (`RD_TREH`) are the only bits the driver changes, by
  read-modify-write; the write fields, the chip select and the rest stay as they are. It writes
  nothing if `read_timing=stock` or if `NAND_CR` was not exactly `0x006fffff` at probe (it says so).
- The fast timing is in force only during an ECC page read (set before READ0, stock again after
  the last word, about 2 us of register writes per page). At rest `NAND_CR` holds the stock value,
  so raw reads, OOB reads (the core's bad-block scan; no ECC covers OOB), status, ID, reset,
  program, erase and the read-back after a program all run at the stock timing, and
  `nand-timing check` still sees `0x006fffff`.
- Self-check, after `nand_scan` (bad-block table built) and before the rootfs split decision and
  UBI read anything: up to 16 candidate pages, the first pages of the first two blocks of mtd5
  (the installed kernel) and mtd1 (U-Boot), alternating. Pages in bad blocks, blank pages and
  pages that do not read cleanly at the stock timing are skipped. Four pages are each read at
  the stock timing and then at the fast one; data and OOB must be equal, with no uncorrectable
  step, no timeout and no more corrected bits. One difference: stock for the boot. Fewer than
  four pages: stock. About 4 ms. It never fails the probe.
- Run time: an ECC page read at the fast timing that has an uncorrectable step, a timeout or any
  error switches the fast timing off for the rest of the boot; the page is read again at the
  stock timing and only that result goes back to the MTD core and into the counters. One
  warning line names the page (`ark_nand: fast read off: page N: <why> at 5,4 ...`). A fast read
  whose worst step corrected 2 or more bits is read again at stock (an SLC chip; the car shows 0
  corrected bits); if the stock read has fewer corrected bits, that is a failed fast read too, and
  either way the stock result is returned. A single corrected bit changes nothing. A page that looks erased at
  the fast timing is read again at the stock timing too (a bus sampled too early could read as
  all 0xff); only if the two disagree does the fast timing end.
- Not covered at run time: a misread the BCH decoder does not flag (wrong data, decoded clean).
  That is what the self-check and the measured margin (clean down to 4,3, one step below the
  default) are for.
- Also in the read path: word stores into an aligned buffer (same register reads, same order),
  and no second OOB read when the core asks for no OOB (`nand_do_read_ops` passes
  `oob_required = 0` and then never reads `chip->oob_poi`; the write path refills it).

With the new driver, `nand-timing sweep` is only meaningful with `read_timing=stock` (as a module),
because the driver writes the read fields before and after each ECC page read.

## Read delay

Built and tested offline on 2026-12-18 (host simulator only); **not run on the unit yet**.
The legacy core waits `chip_delay` (stock 65 us) after the read command 30h and then clocks the
data out without looking at the chip. A transfer that starts before the chip has loaded the page
into its register does not fail: it returns what the register still holds, normally the page
read before, with valid ECC. So the delay is shortened only with these guards:

- only inside the fast read timing (ECC page reads); 65 us at rest, so raw and OOB reads (the
  bad-block scan), reset, program, erase and the read-back after a program never see it; only
  for READID `01 f1 80 1d` with an ONFI tR of 1 to 25 us; short delay = tR + 10 us;
- the ready bit (`BCH_NAND_STATUS` bit 6, used by the chip maker's driver, never by stock) must
  behave during the read timing's self-check: in each of its four fast reads it says busy 1 us
  after 30h and ready within ONFI tR + 5 us. The data of those reads is still taken no earlier
  than 65 us after 30h (counted in 1 us steps, not by the clock), so this look changes nothing
  for the read timing;
- a second self-check runs the production setting on PAIRS of pages whose two 1024-byte steps
  both differ: A at stock, B at stock, then A short, B short. Each short read follows a read of
  the other page, so a transfer that came too early returns the other page and fails the
  comparison. (A same-page check, as the read timing's, cannot see this: the register would
  already hold the right data.) Two pairs (four pages) switch it on; any difference, error or
  busy bit leaves 65 us and keeps the fast timing. About 4 ms more at probe;
- at run time the ready bit is read once after the short delay; busy fails the read (after a
  further 65 us), which then ends the fast timing and the short delay for the boot and reads the
  page again at the stock timing, as any failed fast read. A page that looks erased is read again
  at stock as before (this also catches a too-early read after an erased page);
- not detectable: a chip that becomes slower than tR + 10 us after the probe while the ready bit
  wrongly says ready at the same moment (two independent faults); the self-check proves the
  delay at the probe's temperature, the rest of the range rests on the chip's own tR (its
  worst case). The host test shows both limits.

Expected (estimate): 30 us per ECC page read at the fast timing (311 -> ~281 us, about 10 %):
~0.04 s of the root UBI attach (1,376 page reads) plus 30 us per page of whatever the start reads
from squashfs before CarPlay (research/boot-kernel-next-20261218.md: 0.15-0.4 s in all).

## Word copy

Built and tested offline on 2026-12-20 (host simulator and a target compile only); **not run on
the unit yet**. `readl` on this kernel (ARMv7, `ARM_DMA_MEM_BUFFERABLE`) is a load followed by
`dsb sy` (seen in the compiled driver): one full barrier per 32-bit word, about 520 per page. With
`read_burst` (default off since the 0.6.0 candidate: no measurable gain on the car), a fast ECC page read copies through `readsl` (`__raw_readsl`) and
issues one barrier after the copy. The controller sees the same register reads, in the same order
and number (Device memory keeps both); the barrier only orders device reads before later reads of
DMA buffers, and the driver uses no DMA. The NAND timing itself is `NAND_CR`'s and does not change.

- In force only between the fast timing's set and reset, so the self-check at probe compares the
  burst copy at the fast timing with the per-word copy at the stock timing, and a fallback ends it.
  Raw reads, OOB reads, the read-back after a program and every stock read copy word by word.
- Expected (estimate, not measured): a few to about 15 us per page, the cost of ~520 `dsb` on a
  Cortex-A5; the debugfs `status` and the `stats` parameter count `burst_pages`.

## Run-time switches

Built and tested offline on 2026-12-20; **not run on the unit yet**. The install-nand command line
is fixed (`CONFIG_CMDLINE_FORCE`), so the A/B on the unit and the way back are run-time writes, as
root, to `/sys/module/ark_nand_ro/parameters/`. Each is taken by the next ECC page read (which holds
the chip; reading a page of `/dev/mtd5ro` makes one at once) and logged in one line:

- `read_timing=stock`: the fast timing off from the next read (`ark_nand: fast read off: asked
  ...`); it can be switched on again. The short delay and the burst copy go with it.
- `read_timing=T,R` no faster in either field than a timing a self-check passed this boot (5,4 at
  probe): on at once. Faster (4,3, the measured floor): first a self-check on the four pages the
  probe compared (stock, then T,R, with the stock delay), then on; a difference there is a
  fallback, stock until reboot (`ark_nand: fast read off: self-check at 4,3 (run time): ...`).
  Refused after a fallback, or if the probe self-check did not pass.
- `read_burst=0` at once; `read_burst=1` only if a self-check passed with it this boot.
- A refused value changes nothing at run time. Nothing here touches program, erase, raw or OOB
  reads, the write guard or the write ranges.

The `stats` line (`us_per_read`, `fast_pages`, `burst_pages`) and debugfs `read_timing_runtime`
show the effect; `research/nand-read-cost-20261220.md` has the test.

## Read timing test

`nand-timing.c` measures page reads at shorter read timings on the live unit, without flashing
(`nand-timing-test.sh` builds it and tests it offline, `nand-timing-run.sh` runs it on the unit). On the unit
(2026-12-17) reads were clean and twice as fast at 4,3. Results, procedure and limits: [research/nand-read-timing-20261217.md](../research/nand-read-timing-20261217.md).

## Host tools

```
python3 kernel-boot/k612/nand/check_dump.py .local/nand-ref-20261123 \
    [--vendor-zip /path/to/vendor-update-v20221121.zip] \
    [--manifest .local/nand-ref-20261123/manifest.json] \
    [--compare DIR_WITH_A_SECOND_DUMP]
python3 kernel-boot/k612/nand/decode_rawdump.py DUMP [--ref mtdN.bin]
python3 kernel-boot/k612/nand/decode_rawdump.py --selftest
```

Both print hashes and counts only. Dumps and manifests stay in `.local/`. `--vendor-zip` is
an optional comparison with the vendor update package; the package is not in this
repository, the user supplies a copy.

## Stock dump tool

`mtd_rawdump /dev/mtdNro [first_page [page_count]] > dump`, static ARM EABI
binary (ARMv7, soft-float ABI, built like `kernel-boot/build.sh` builds
`fbinfo`). It accepts only the read-only nodes (major 90, odd minor), opens
them `O_RDONLY`, and uses `pread` plus the ioctls `MEMGETINFO`,
`ECCGETLAYOUT`, `ECCGETSTATS`, `MEMGETBADBLOCK`, `MTDFILEMODE`
(`MTD_FILE_MODE_RAW`, on a second descriptor) and `MEMREADOOB`. None of them
programs or erases; `MTDFILEMODE` changes a field of that open file in kernel
memory. Each record holds the page read with ECC, the page read raw, and the
64 OOB bytes: 4168 bytes per page.
