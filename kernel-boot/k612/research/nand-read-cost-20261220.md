# Where a NAND page read goes, and a cheaper read path (2026-12-20)

Built and tested offline; **nothing here has run on the unit**. Labels: **[H]** measured on the unit
or read from its logs, **[V]** verified in a file, a compiled object or an offline test, **[I]**
inference or estimate, **[U]** unknown. Follows [nand-read-timing-20261217.md](nand-read-timing-20261217.md).

## What the unit does now (speedtest14, runs 26 and 27)

- The driver already reads ECC pages at 5,4 with a 35 us delay after 30h (ONFI tR 25 + 10), both
  after their self-checks: `read timing: 5,4 ... (self-check: 4 pages equal ...)`, `read delay:
  35 us ...; ready bit: busy 4/4, late 0, ready <= 26 us; pairs: 4 pages equal` [H]. No fallback
  line, `corrected_bits 0` on mtd6 [H].
- 45.4 / 46.2 MB read from the root through ubiblock by 49 / 51 s, 7.87 / 8.06 s of disk I/O time:
  **355 us per 2 KiB page** [H]. That figure includes queueing and preemption. The NAND kworkers
  used 5.58 / 5.77 s of CPU, **about 252-256 us of CPU per page** [H, divided]. The UBI attach of
  mtd6 (688 blocks, two page reads each) took 321 ms: **233 us per page** read [H, divided].
- So the busy-wait CPU to save is about 5.6-5.8 s per boot, not 7-8 s [I]. Every 10 us per page is
  about 0.22 s of CPU.

## Per page at 5,4 (2048 data bytes, 2 x 13 ECC bytes clocked as 2 x 16) [I unless marked]

| Part | Cost | How it is waited for |
|---|---:|---|
| READ0, 5 address bytes, 30h | 2-3 us | `writeb` to CLE/ALE, write fields of `NAND_CR` at stock |
| tR | 35 us | `udelay(35)`, then one look at the ready bit [V] |
| 520 word reads of `NAND_DATA` | ~150-175 us | each `readl` stalls the CPU while the controller clocks 4 bytes (RD_TRP/RD_TREH); the 12-17 sweep gives ~13 us per page per count step [H] |
| a `dsb sy` after every word | 520 x [U] | `readl` = load + DSB on this kernel [V: objdump of the built driver] |
| 3 column changes (05h, 2 address bytes, E0h) | 2-3 us | no tCCS wait (`NAND_WAIT_TCCS` not set) [V] |
| BCH: decoder start (4 read-modify-writes), status poll, idle, per 1024-byte step | 2-4 us | hardware decoder; software only applies error positions (none on the car) [V] |
| MTD core, UBI, ubiblock | ~10 us | 233 us per page at attach vs ~252 us kworker CPU per page [H] |

ECC is the controller's hardware BCH, 7 bits per 1024 bytes (`ecc_strength 7`, `ecc_step_size
1024`); software BCH is not built in [V]. The chip is the one READID `01 f1 80 1d` names in the
driver (S34ML01G2); its datasheet timings are not recorded in this repository [U], so no margin is
claimed from them.

## Savings, ranked

| Change | Estimate per page | Risk | Here |
|---|---:|---|---|
| 5,4 -> 4,3 | ~26 us (~11 %), ~0.55 s CPU | clean on the unit once, one temperature, 4 x 512 pages; it is the floor tried, margin below [U] | run-time A/B only, not the default |
| no DSB per word (`readsl`) | 3-15 us [U] | same reads, order and count; never run on the unit | default on, inside fast reads only |
| poll the ready bit instead of 35 us | <= 9 us | trusts the ready bit alone | not done |
| fewer BCH register read-modify-writes | 1-2 us | changes stock's register sequence | not done |
| below 4,3 (the chip maker's U-Boot uses 2,1) | up to ~50 us more | never measured on this board | needs `nand-timing sweep --floor 2,1` first |
| DMA | CPU, not latency | `rNAND_DMA_CTRL` never used anywhere [V nand-driver-port.md] | not attempted |
| reading less (45 MB read, ~33-36 MB of files started) | largest | the page census decides | another task |

## What this branch adds (offline only)

- `read_burst` (on built in): fast ECC page reads copy with `readsl`, one barrier per copy.
- `read_timing` and `read_burst` writable by root at run time: stock at once (the way back), a
  checked timing at once, a faster one only after a self-check on the probe's four pages.
- A fast read whose worst step corrected 2 or more bits is read again at stock; fewer bits at stock
  is a fallback. Every end of the fast timing is one line: `ark_nand: fast read off: <reason>`.
- `stats` (`/sys/module/ark_nand_ro/parameters/stats`): reads, time, us per read, fast, short and
  burst pages, corrected bits, failed steps, fallbacks, what is in force; `flash-reads.txt` records
  it as `== ark_nand_ro ...`.
- Where it is built: `install/inner.sh` copies `nand/ark_nand_ro.c` into the install-nand kernel
  only (`CONFIG_MTD_NAND_ARK_RO=y`, `install/nand.fragment`). The pinned spike image (`BASE` in
  `install/build.sh`) has no MTD and does not contain it, and it is not a module of the root image.
  The pin does not change [V].

## First car test (each step with the owner's approval)

1. Flash the test build as usual (stick: kernel mtd5, root mtd6). Boot with the stick for the dump.
2. Expect in `kmsg`: `read timing: 5,4 for ECC page reads (self-check: 4 pages equal ...); ... word
   copy burst`, the `read delay: 35 us` line as before, and **no** `ark_nand: fast read off`.
   In `flash-reads.txt`: `== ark_nand_ro reads=... us_per_read=... fallbacks=0 timing=fast(5,4)
   delay_us=35 burst=on`, `failed_steps=0`. Compare the mtd6 attach (`ubi0: attaching mtd6` to
   `scanning is finished`, 321 ms in speedtest14) and the time to the first picture.
3. Only if the owner wants a same-boot A/B (SSH, car parked, no CarPlay): write
   `read_burst` 0 and 1, `read_timing` 4,3 and stock in `/sys/module/ark_nand_ro/parameters/`,
   each followed by `dd if=/dev/mtd5ro of=/dev/null bs=128k count=30` (3.75 MiB of the installed zImage, no blank pages, no page cache) and
   the `stats` line; `us_per_read` of each step is the answer. A reboot returns to the defaults.
4. Revert (next build with `read_burst` off, or the previous build) on: any `fast read off` line,
   `failed_steps` or `timeouts` above 0, `corrected_bits` above 0 where it was 0, or no gain.
5. If the root did not read at all: the boot loaders, the U-Boot environment and the updater are
   untouched and U-Boot reads the kernel at its own timing; the stick reflashes mtd5 and mtd6 with
   the previous build. The fast timing needs a passed self-check at every boot and falls back on
   the first bad read, so this is not expected [I].

Only the unit can tell: the real cost of a DSB here, whether 4,3 holds warm and cold, and whether
the default build is measurably faster.
