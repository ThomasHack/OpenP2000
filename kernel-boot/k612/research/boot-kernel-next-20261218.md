# Power-on to autostart: where the kernel's time goes after 0.5.0 (2026-12-18)

Offline work only: no unit was contacted. Labels: **[H]** read from the car's logs,
**[V]** verified in source, a build or an offline test, **[I]** inference, **[U]** unknown.

Logs: two cold starts of the 0.5.0-alpha first candidate (kernel `32a59159…`, the same
kernel as the release) with a USB stick in (`run2`, `run3` of the 2026-12-17 stick dumps,
kept outside the repository): `kmsg-now.txt`, `boot-times.txt`, `summary.txt`.

## 1. Timeline, power-on to `autostart start` (run3; run2 within 10 ms unless noted)

| t (s) | Gap | What [label] |
| --- | --- | --- |
| ? | ? | Nboot, U-Boot, `nand read` of the zImage (3,979,253 B), xz decompression: **not measured** [U] |
| 0.000-0.072 | | early kernel, cold-boot fixups and splash (drawn at 0.028) [H] |
| 0.104 → 0.481 | **0.377** | initcalls between squashfs (fs/) and af_alg (crypto/): the Jitter RNG's power-up health test (`jent_mod_init`, built in because BT=y → ECDH → DRBG → JITTERENTROPY) is the likely one; it is the only expensive initcall in that range [I, link order crypto/Makefile:165-175 V] |
| 0.481 → 0.597 | 0.116 | rest of crypto/, block/, early drivers/ before simplefb; not attributed [U] |
| 0.621 → 0.881 | **0.260** | NAND bad-block scan: 1024 blocks x 3 OOB reads (first, second and last page: `nand_amd.c:44` for Spansion SLC) at the stock timing and the fixed 65 us read delay, about 85 us per read [H+V] |
| 0.881 → 0.924 | 0.043 | rootfs split decision, partitions [H] |
| 0.946 → 1.276 | **0.313** | musb e0100000: VBUS power cycle, `mdelay(10)` + `mdelay(300)` on the init thread (`src/musb_ark.c:151-153`) [H+V] |
| 1.277 → 1.606 | **0.313** | musb e0400000: the same [H+V] |
| 1.646 → 2.034 | **0.388** | UBI attach of mtd6: 688 PEBs, two full ECC page reads each (EC header 64 B through the bounce page, VID header page), both at the fast 5,4 timing: about 271 us per page [H+V] |
| 2.036 → 2.093 | 0.057 | UBI attach of mtd7 (userdata, 48 PEBs) [H] |
| 2.106 → 2.230 | 0.124 | `kernel_init` waits before freeing init memory: either the Bluetooth UART's asynchronous probe (`h5_btrtl_open` sleeps 0.6 s from about 1.609) or the deferred initramfs unpack (`wait_for_initramfs`) [I] |
| 2.230 → 2.394 | 0.164 | /init starts, `ark_restart` loaded [H] |
| 2.403 → 2.821 | 0.418 | NAND root: ubiblock, squashfs, overlay (run2 with stick decision: 2.41 → 3.37) [H] |
| 2.854 → 3.070 | **0.217** | `p2000-statefs up` classifies mtd12 before attaching: 25 blocks, and every "UBI header only" block (9) is read whole to prove it erased: about 626 page reads (`nand/p2000-statefs.c:462`) [H+V] |
| 3.070 → 3.093 | 0.023 | UBI attach of mtd12 [H] |
| 3.150 → 3.372 | **0.222** | UBIFS recovery of p2000-state: every start (power is cut, never unmounted) [H] |
| 3.372 → 3.539 | 0.166 | state: bind mounts, 12 files copied into the root [H] |
| 3.584 / 3.73 | | `autostart: starting` (kmsg) / `autostart start` (boot-times) [H] |
| 3.600 → 4.026 | 0.426 | flash carry reads userdata (ubi1 UBIFS mounted read-only, recovery deferred) in parallel with the autostart's first steps [H] |

Still there from the older lists: the 0.38 s gap (same place, same size), the bad-block scan
(0.26 s, was 0.34 s), both musb waits (0.31 s each), the UBIFS recovery (0.22 s). The UBI
attach is down from 0.94 s to 0.39 s (the 5,4 read timing) [H].

## 2. Changes made (built, not run on the car)

- **0017 `crypto: jitterentropy: power-up test at first use`** (install builds). The test runs
  once before the first `jitterentropy_rng` instance instead of in `jent_mod_init`; with
  `fips=1` it still runs at boot and a failure still panics; without FIPS a failed test makes
  every allocation fail with -EFAULT, which `drbg_prepare_hrng` (`crypto/drbg.c:1528-1536`)
  already handles ("Continuing without Jitter RNG"), as before when a failed boot test left the
  algorithm unregistered. Only user on the unit: the default DRBG behind ECDH key generation
  (Bluetooth LE Secure Connections). Expected: up to 0.38 s off every start [I]. Kernel log
  check: the 0.104 → 0.481 gap disappears; `initcall_debug` would show `jent_mod_init` in
  microseconds.
- **0018 `usb: musb: ark1668 glue: sleep through the VBUS power-up wait`** (install builds). In
  the controller's probe (right after `ark_musb_init`, process context) the 300 ms wait sleeps;
  the `mode` sysfs path (under `musb->lock`) still busy-waits. On its own this frees the CPU
  during 2 x 0.3 s for whatever is runnable then (the deferred initramfs unpack, possibly the
  0.124 s wait at 2.106), and the Wi-Fi watcher's re-bind of usb1 no longer spins for 0.31 s.
  Expected 0-0.15 s at boot [I]. Side effect: the hub thread can now handle the first bus's
  connect while the second controller waits, so the stick (and the phone) may enumerate a few
  hundred ms earlier than before [I]; check that stick, Wi-Fi and phone still enumerate.
  If anything later instantiates the DRBG (for example a Bluetooth LE pairing), the 0.38 s
  test runs then, once.
- **Initramfs uncompressed inside the xz zImage** (`install/nand.fragment`). The gzip cpio
  (1,191,224 B for a 2,344,448 B cpio) was compressed twice. zImage-install-nand-mcutx
  3,979,253 → 3,651,005 B (-328,248 B, with 0017/0018; 412 KB to spare instead of 84 KB) [V].
  The kernel's gzip inflate at boot goes; U-Boot reads 8 % fewer bytes (`kernel_size` is the
  file size, `uboot-recovery.md:579`); xz decompresses 1.15 MB more output. Net 0.1-0.2 s [I].
  The .config changes, so the kernel id changes: the root image must carry this kernel's
  `p2000-kmod` tar.
- **Test stick only: `initcall_debug` and a 256 KiB kernel log** (`install/nand.fragment`):
  names every initcall's and probe's time (section 8). Drop for a release.

Baseline check: `install/build.sh MCU_TX=1 NAND=1` from 9ddbb6d reproduces the released
zImage byte for byte (`32a59159…`) [V], so the sizes above compare like with like.

## 3. Not changed, with the reason

- **Asynchronous musb probe** (`driver_async_probe=hci_uart_h5,musb-ark`, ~0.6 s of kernel
  time): the stick's controller (e0100000) is probed first either way, so its enumeration does
  not move, while /init would come ~0.6 s earlier. init takes one look for a mass-storage
  interface (`NAND_STICK_GRACE_S=0`); run2's stick appeared 0.61 s after the controller's
  "host mode" line and init looked 1.30 s after it. Asynchronous probing (and to a lesser
  degree every other saving before /init) eats that margin, and a missed update stick is
  renamed late or not at all. Needs an init rule first, e.g. "look until 1.0 s after the
  e0100000 `host mode` line" (dmesg timestamp); with 0017 that floor (~1.9 s) is about where
  /init lands anyway, so the asynchronous probe would add little until the rule is shorter.
- **UBI fastmap**: mtd6 is attached read-only and U-Boot writes the image raw, so no fastmap
  exists unless one is generated offline (no tool; `ubinize` cannot). The p2000-state device
  (writable) would get one written by the kernel. Saving ~0.3 s; effort and risk high.
- **VID header in page 0** (`ubinize -O 64`, `ubi.mtd=rootfs,64`): one page read per PEB
  instead of two (the NAND core's page cache serves the second header): ~0.19 s off the attach.
  Changes the root image format: kernel and root must change together; an old root with a new
  kernel does not attach. Not worth it alone.
- **p2000-statefs whole-block check** (0.2 s every start): it is a guard (a partition with data
  behind a bare EC header is refused as foreign); not weakened.
- **UBIFS recovery of p2000-state** (0.22 s every start): needs a clean unmount at ACC off (MCU
  power signal) or a read-only mount first with the read-write remount later; both change when
  state writes become possible (bluetoothd binds its directory at 7 s).
- **Flash carry from userdata** (0.43 s, parallel to the autostart's LCD start): userdata does
  not change while OpenP2000 runs; remembering "no SSH identity in userdata" in the flash state
  would skip the UBIFS mount. Script change, outside the kernel.

## 4. The NAND read path (`nand/ark_nand_ro.c`)

Chip: READID `01 f1 80 1d`, ONFI: Spansion S34ML01G2, 1 Gbit SLC, 2048 + 64 byte pages,
128 KiB blocks, 8-bit; the core asks for 4 bits/512 B, the controller gives 7 bits/1024 B [H].
Datasheet values (tR at most 25 us, tRC 25 ns, whether READ CACHE 31h/3Fh is listed) are not in
the repository [U]; the ONFI parameter page carries tR (`onfi_params.tR`) and the read-cache
bit (`ONFI_OPT_CMD_READ_CACHE`), which the driver could print at probe.

Per ECC page at 5,4 (311 us measured with `nand-timing`, 293 us at 4,3) [H]:

| Part | us | How known |
| --- | ---: | --- |
| fixed read delay after 30h (`chip_delay`, stock 65, no R/B poll) | 65 | [V driver; legacy `nand_command_lp` udelay] |
| byte transfer, 2074 bytes (2 x 1024 data + 2 x 13 ECC) at (5+1)+(4+1) clocks of ~6.6 ns | ~150 | [I: slope of the sweep, 13.6 us per count per page] |
| commands, 4 column changes, BCH start/verdict, function overhead | ~95 | [I: remainder] |
| CPU copy | 0 extra | PIO: `readl` of `NAND_DATA` stores straight into the caller's page (word stores); the CPU stalls on every word |

The CPU is busy for the whole read: the delay is `udelay`, the transfer is PIO, the waits
poll. Nothing else runs during a read.

Options, best first (none made; each is a written proposal):

1. **Shorter read delay inside the fast mode only** [I]. Set `chip_delay` to the chip's ONFI tR +
   10 us (35 us for tR 25) only while the fast timing is in force (ECC page reads), and back to
   65 us for the stock re-read of the fallback, the bad-block scan and everything else; refuse
   unless the ID is `01 f1 80 1d` and ONFI tR <= 25; add it to the probe self-check. About 30 us
   per page (10 %): ~0.04 s of the root attach and 0.15-0.4 s of squashfs reads before CarPlay.
   Risk: a read started before tR may return the previous page with valid ECC; the safety
   argument is the datasheet value from the chip itself. `rb_poll=1` (the R/B bit, used by the
   chip maker's driver, never by stock) would give ~40 us and also shorten the bad-block scan by
   ~0.12 s, but the bit is unproven on this controller: validate at probe (busy seen right after
   30h, ready within 65 us, data equal) before trusting it.
2. **`readsl` for the data words** instead of `readl` per word: removes a DSB per word (512 per
   page); a few us per page [I]. Low risk, small.
3. **Sub-page reads for UBI headers** (`NAND_SUBPAGE_READ` + `ecc.read_subpage`: only the
   1024-byte ECC step holding the EC header): ~75 us off 761 header reads, ~0.06 s [I].
4. **Cache read (31h/3Fh)**: overlaps tR (<= 25 us) with the transfer for sequential pages;
   only if the ONFI bit says it exists. Smaller than 1 and conflicts with the column changes the
   syndrome layout needs. Not recommended.
5. **DMA**: the controller has a FIFO path the chip maker's driver uses (`RDBLK_START`,
   `RX_FIFO`); stock uses PIO. Would free ~150 us per page for other work, but readers wait
   for their data; unknown hardware behaviour. Research only.

## 5. CPU, caches, configuration [V config of the release kernel]

- CPU: Cortex-A5 r0p1 at 690 MHz (Nboot's PLL; 4.19 read it, `cold-boot-contract.md:73`);
  `lpj` 2297856 = 3 cycles per delay loop at 690 MHz. Same rate as stock; not raised.
- SCTLR `0x10c53c7d`: MMU, D-cache, I-cache, branch prediction on. L2 (PL310 r3p3, 128 KiB)
  enabled with instruction prefetch and 1-cycle RAM latencies as stock
  (`l2-cache-cold-boot.md`); data prefetch and double linefill off as stock.
- `HZ=100` periodic, `PREEMPT_NONE`: right for start-up throughput.
- Spectre options: built, but the Cortex-A5 is not on the affected lists, so nothing runs [I].
  No function tracer, no SLUB debugging at run time (only compiled), no hardened usercopy, crypto
  self-tests off. `INIT_STACK_ALL_ZERO` and `CPU_SW_DOMAIN_PAN` cost little.
- `CC_OPTIMIZE_FOR_SIZE`: with the 0.5.0 image (84 KB to spare) -O2 did not fit. On top of the
  uncompressed initramfs it does: a throwaway build with `CC_OPTIMIZE_FOR_PERFORMANCE=y`
  (everything else as the last commit) gave zImage-install-nand-mcutx 3,961,453 B, +314,408 B,
  101,779 B to spare, VERIFIED [V]. Not committed: the speed gain on the A5 (kernel paths of
  Wi-Fi, TCP, USB, squashfs/zstd, UBI) is unmeasured, and U-Boot then reads 0.3 MB more at every
  start (~0.1 s at the stock NAND timing [I]). Worth an A/B on the car with a CPU profile.

## 6. Kernel compression and the U-Boot + decompression time

- Partition limit 0x3E0000 (4,063,232 B). `Image` 12,066,200 B, xz piggy 3,934,860 B [V]. LZ4,
  LZO and gzip would be about 1.5-2 x xz's size: they do not fit. ARM has no zstd kernel
  compression in 6.12 [I]. xz stays.
- Measuring: no counter survives from power-on (the ARK timer is 24 bits at 81 MHz and
  restarted by the kernel; the PMU cycle counter is off at reset). Practical method: a 60 or
  240 fps video of ACC on → U-Boot's boot logo → the kernel splash (drawn at 0.028 s kernel
  time). The splash minus the logo is the `nand read` plus the decompression.

## 7. Bluetooth UART (`e4800000.serial`)

61,804 interrupts by 57 s [H]: receive trigger 1 (`ARK1668 receive: interrupt mode, RX
trigger 1`), one interrupt per received byte unless bytes pile up, chosen after the receive
losses of 2026-11-22 (`bt-uart-rx-loss.md` section 8). At a few us each that is about 0.2-0.4 s
of CPU over the whole minute, spread over the Bluetooth traffic [I]. The RTL8761B firmware
download (31,189 B) runs 2.366 → 2.832 s at 1.5 Mbaud, in the background before /init's
work [H]. Trigger 8 or the receive DMA (`imx.ark_rx_dma=1`, built, untested on the car) would
cut the interrupts, but this is not on the start-up path: leave it until a CPU profile shows it.

## 8. Lines that would settle the open questions

- `initcall_debug` on the command line (KERN_DEBUG lines, not on the console): `jent_mod_init`,
  the 0.116 s after af_alg, `ubi_init`, every probe's time (`probe of … returned … after … usecs`).
- With 0017: no 0.38 s gap before `NET: Registered PF_ALG`; no `DRBG: Continuing without
  Jitter RNG` or `jitterentropy: Initialization failed` line unless something pairs over LE.
- With 0018: the time from `e0100000.usb: host mode` to `usb-storage 1-1:1.0` (stick) and the
  init line `USB storage present` still after it.
- `/sys/kernel/debug/ark_nand_ro/status` `read_timing*` counters after a boot.
- A video of ACC on → splash for U-Boot + decompression.
