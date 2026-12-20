# From "bluetoothd ready" to the first page (2026-12-19)

Source: car log speedtest9 run17 (`stick-20261219-speedtest9/run17`, uptime in seconds,
identifiers masked), the LIVI fork at `openp2000/wave2` and BlueZ 5.82 (the image's version).
Labels: **[M]** measured in the log, **[I]** inferred, **[S]** read in source, **[U]** unknown.
Nothing here was run on the unit.

## Where the time went

| Step | Uptime | Gap | What fills it |
| --- | --- | --- | --- |
| bluetoothd ready / avahi / services-bt ok | 7.99 / 8.17 / 8.22 | | |
| carry there / wlan0 / hostapd configuring | by 6.27 / 7.40 / 7.86 | | [M] events.log, hostapd.log |
| config written / keys / `carplay start` | 9.02 / 9.16 / 9.26 | 1.04 | **no network wait**: the carry and wlan0 were there before services-bt; carplay-config.sh took ~0.8 s and the keys 0.14 s, both only after services-bt [M]. They waited for Bluetooth only because the network part was not there yet when the UI had started (4.19) [S] |
| core `[core] up` | 10.01 | 0.71 | exec and load of an 11 MB binary with libssl/libcrypto [I] |
| `starting the helper first` | 10.88 | 0.87 | config load and correction (0.65), state files, MFi files, socket [M]. The helper's start needs the corrected config and the MFi file list (part of its settings: a later change restarts it) [S], so it cannot start sooner inside core |
| `[helperd] up` | 12.54 | 1.66 | not the dynamic linker (6.3 MB, only libc/libm/libgcc, 12,708 relative relocations) [S]. The helper had 69 major faults (22 on its main thread); the NAND reads at ~3.4 MB/s with a busy-waiting driver (kblockd workers 4.96 s of CPU by 46 s) while the media host (exec 12.62, up 14.82, GStreamer ready 16.64), core and the UI load: the CPU was 88 % busy [M]. Page faults and the run queue [I] |
| `Bluetooth starts first` | 13.49 | 0.95 | trivial code [S]; same causes [I] |
| `starting BlueZ profile` | 14.655 | 1.17 | system bus, bluetoothd's name, settings check (not split in the log [U]) beside the MFi probe and the sockets |
| profiles / power asked / powered / up / paging | 14.84 / 14.93 / 15.55 / 15.58 / 15.61 | 0.95 | registration 0.18, power-on 0.61 [M] |
| phone connected | 16.89 | 1.28 | the phone's page scan (1.0-1.3 s in every run) [M]; the helper's 1 s page timeout does not cancel BlueZ's page [S] |

## Changed

- `install/p2000-autostart`, `CONFIG_DURING_BT=1` (default): when the network part is not
  there at the UI, the autostart waits (0.1 s polls) while Bluetooth's part runs for the carry
  (all that carplay-config.sh reads) or init's network start to finish; then the configuration
  and the keys run at once, services-bt is collected, and wlan0 (core reads its address) is
  waited for before LIVI starts, as before. New boot-times line: `autostart config while
  Bluetooth starts`. Expected on run17: `carplay start` about 8.3 s instead of 9.26 s (0.6-1.0 s
  sooner; the config now shares the CPU with bluetoothd's start) [I].
- LIVI fork `perf/w8-helper`: the helper starts at nice -5 (`LIVI_HELPER_START_NICE`, `0`
  off) until its adapter is up (15 s at most), and the steps above have their own lines
  (`[core] helper process started`, `[bt] system bus connected`, `[bt] bluetoothd on the bus`,
  `[bt] bluetoothd settings checked`, `[helperd] start priority ... ended`). Gain [U]: nice
  does not speed up the NAND reads behind the faults; the next car log shows it.

## Looked at and left

- **Powering the adapter early from the system side** (AutoEnable or a step after bluetoothd):
  with the kernel's connection control BlueZ adds every bonded BR/EDR device to the kernel's
  accept list (`btd_device_set_temporary` -> `adapter_accept_list_add`) and the kernel keeps
  page scan on for accept-list entries even when the adapter is not connectable [S]. A powered
  adapter therefore takes the paired phone's connection whatever `Connectable` says; between
  the power-on (~8.5 s) and the profiles (~14.8 s) a phone that reconnects on its own (a quick
  restart of the car) would find no iAP2 record in SDP. The ordering in the helper is needed;
  the gain would be the 0.61 s power-on at most.
- **The helper sooner inside core**: its settings need the corrected config and the MFi files'
  list; only the socket bind (1 ms) comes between.
- **The media host's warm-up** (12.6-16.6, the largest CPU user, 16 % of the boot) overlaps the
  helper's whole start; starting it at the adapter's start would shrink the 3.2 s slack before
  the phone's screen SETUP, and a late host once lost the picture (2026-12-17). Worth a car A/B.
- **Pre-reading the helper binary** into the page cache: the same NAND reads, at least as many,
  on the same core; it only moves them unless the core idles, which the log cannot show [U].
- carplay-config.sh's ~0.8 s (about 30 sed/tr/head programs): its boot copy is built into the
  kernel's initramfs (`inner.sh`, compared by `install/verify.sh`); not changed here. Fewer
  programs there is the next script-side gain, now off the critical path when the carry is early.
