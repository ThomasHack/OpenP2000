# Wi-Fi chip locks up at power-on: diagnosis and two rtw88 patches (2026-12-18)

Offline work: nothing here was sent to the unit, and **nothing below has run on the car.** Sources:
the stick records of speedtest3 (run7, run8: lock-up at the first interface start), speedtest5
(run12: lock-up when hostapd's access point left idle; run11 good) and speedtest4 (run10 good);
Linux 6.12.118 `drivers/net/wireless/realtek/rtw88/` with the spike's patches 0008, 0013 and 0016,
and `net/mac80211/`. Labels: **[M]** measured in the car's logs, **[C]** read in the source (not
run), **[I]** inferred, **[R]** from memory (not checked here), **[U]** unknown.

Related: `wifi-selfheal-20261218.md` (the watcher's long VBUS off, patch 0018),
`wifi-deaf-20261217.md`, `wifi-no-start-20261209.md`, `rtw88-rx-truesize.md`.

## 1. What fails, exactly

### 1.1 The failing register access is the same in all three lock-ups [M + C]

rtw88 prints the first four failed register reads and the first four failed writes per boot
(`rtw_usb_read`/`rtw_usb_write`, a static counter), and every failed `rtw_usb_reg_sec` write. In
all three failed starts the first failed transfers follow the tail of the RTL8821C power-on table
`trans_cardemu_to_act_8821c` (`rtw8821c.c`) step by step:

| table step (USB) | access | run7 / run8 | run12 |
|---|---|---|---|
| 0x10C3 bit 0 set | read, write, reg_sec | ok | ok |
| **0x05 bit 0 set (APFM_ONMAC)** | read 0x05, **write 0x05**, reg_sec 0x4e0 | write ok, **reg_sec 0x4e0 fails** | **write 0x05 fails** |
| poll 0x05 bit 0 = 0 | read 0x05, reg_sec | fails | fails |
| 0x20 bit 3 set | read, write 0x20 | fail | fail |
| 0x7C bit 1 clear | read, write 0x7c | fail | fail |
| after the table (USB, 8821C) | read, write 0xf5 (`REG_SYS_STATUS1 + 1` bit 0 clear) | fail | fail |

So the chip stops answering on USB **within one control transfer after the write that sets
APFM_ONMAC** (the bit that starts the chip's MAC power-up state machine). In run12 the write's own
status stage already failed; in run7 and run8 the write completed and the next transfer (the
`reg_sec` write to 0x4e0) failed. After that every transfer fails with -71 (EPROTO, no handshake
from the device) for the rest of the boot, and a USB port reset ends with
`device descriptor read/64, error -71` (`wifi-selfheal-20261218.md`).

A failed read returns whatever the 4-byte slot of rtw88's buffer ring held, so the poll of 0x05
"succeeds" on stale data and the sequence runs on [C]. The firmware download then fails
(`invalid fw checksum`, `failed to download firmware` about 0.2 s later in run7/run8, 0.77 s in
run12) and rtw88 gives up.

### 1.2 The first error is on the bulk IN endpoint [M]

In all three, `musb-hdrc musb-hdrc.1.auto: ep2 RX three-strikes error` (the receive URBs on the
bulk IN endpoint) is logged 0.4 to 0.6 ms **before** the first failed control transfer, four times
in a row (rtw88 has 4 receive URBs; patch 0016 queues each again). The interval is about the time
the musb interrupt handler spends on those four errors, so the order in the log does not prove
which transfer failed first [I].

### 1.3 Which driver operation was running [C + M]

- **run7, run8 (4.6 s, 5.5 s):** init's `ifconfig wlan0 ... up` → mac80211 `drv_start` →
  `rtw_ops_start()` → `rtw_core_start()` → `rtw_power_on()` → `rtw_mac_power_on()` →
  `rtw_mac_power_switch(on)` → `rtw_pwr_seq_parser(card_enable_flow_8821c)`. Init then logs
  `ifconfig wlan0 failed`.
- **run12 (8.93 s, about 1.0 s after hostapd started):** mac80211 left idle when hostapd started
  the access point (`__ieee80211_recalc_idle()` → `rtw_ops_config(CHANGE_IDLE)`) →
  `rtw_leave_ips()` → `rtw_ips_pwr_up()` → `rtw_core_start()` → the same power-on. The log names
  it: `leave idle state failed`, `failed to leave ips state`, `failed to leave idle state` at
  9.72 s, after `failed to download firmware` at 9.70 s.

### 1.4 How many power-ons a normal start has [C, one step R]

1. **Probe (about 1.5 s):** `rtw_chip_efuse_info_setup()` powers the MAC on, downloads the
   firmware, reads the efuse and the hardware feature report, powers it off.
2. **Interface start (init's `ifconfig up`):** `rtw_core_start()`: power-on and firmware download.
   mac80211's first `ieee80211_hw_conf_init()` passes `IEEE80211_CONF_IDLE` (set at allocation,
   `net/mac80211/main.c`), so `rtw_ops_config()` calls `rtw_enter_ips()` **at once**: power-off.
3. **hostapd switches the interface to AP mode:** rtw88 has `change_interface`, so mac80211
   changes the type without stopping the hardware [C]; that hostapd tries this before a
   down/up is [R].
4. **The access point starts:** a channel context is assigned, idle ends, `rtw_leave_ips()`:
   power-on and firmware download again.

So a good start powers the MAC on three times; each later hostapd stop/start (for example a
watcher step) adds an IPS power-off and power-on [C].

### 1.5 Good starts against bad ones [M]

Before the first error, the failed and the good starts look the same: same probe (`Firmware
version 24.11.0` at 1.52 s), same musb setup, no rtw88 or musb line between probe and the failure,
`wlan0 up` and `access point started` at the same uptime in run11 and run12. Nothing in the logs
predicts the failure. In the eleven distinct logged boots, **the power-on at probe never failed**;
three of the roughly 20 later power-ons did. That is weak evidence, not a measurement of a rate.

What differs between the probe power-on and the later ones [C]: at probe no receive URB is
submitted yet (`rtw_usb_setup_rx()` runs after `rtw_register_hw()`), and the chip has just been
enumerated. At the later ones the four receive URBs have been pending since probe, so the host
keeps sending IN tokens to the chip while it is off and while it powers on.

### 1.6 Not the cause [C]

- **USB autosuspend:** the kernel has no `CONFIG_PM`, and `rtw_8821cu` does not set
  `supports_autosuspend`.
- **`rtw88_core.disable_lps_deep`, LPS:** LPS is the station-mode power save; an access point
  never enters it. `support_bf` is beamforming and does not touch power-on.
  `rtw88_usb.switch_usb_mode` only acts on 8822B/8822C.
- **A probe-time race or settle time after VBUS on:** the failures came 3 to 7 s after
  enumeration, at the second or third power-on, never at the first.

## 2. What could make APFM_ONMAC kill the USB side [I, U]

None of these is proven:

- **(a) Bulk IN transfers during the power transition.** Upstream 6.12 USB keeps four receive
  URBs pending from probe to disconnect, through every power-off and power-on. The vendor's own
  driver starts its receive transfers after the chip is initialised and stops them before power-down
  [R]. Fits the evidence of 1.2 and 1.5. Mitigated by patch 0020.
- **(b) The `reg_sec` write to 0x4e0.** For 8821C/8822B/8822C rtw88 follows every access to the
  always-on register range (0x00-0xFF, 0x1000-0x10FF) with a one-byte write to 0x4e0, which lies in
  the MAC's power domain [C]. Two steps before APFM_ONMAC the table sets 0x10C3 bit 0; rtw88's
  USB 3 switch clears that bit with the comment "Enable IO wrapper timeout" [C], so during the
  power-on the timeout is off. A MAC-domain access while the MAC powers up, with no timeout, could
  hang the chip's register bridge [I]. Against it: in run12 the APFM_ONMAC write failed before its
  0x4e0 write was sent. Not changed here.
- **(c) A supply dip** when the MAC and RF power up, on a VBUS switched by GPIO 117 [I]. Would also
  hit the probe power-on. No schematic, nothing measured.
- **(d) Something inside the chip** [U].

## 3. Upstream [R]

From memory, with no network access to check: I know of no upstream fix for an RTL8821CU that stops
answering at power-on. rtw88's USB support (from 6.2) has had a series of fixes in later releases
(receive buffer handling, backported as 0013; transmit aggregation; USB 3 switching for other
chips; a USB PHY setup for 8822B). I recall a change that turned power save off for USB chips;
6.12.118 has no such check (source), so either the memory is wrong or it covered something else.
musb with Realtek USB Wi-Fi is not a common pairing; reports of -71 storms on musb hosts exist, with
no general fix that I know of.

## 4. Candidates

| candidate | mechanism | covers run12 (leave IPS) | covers run7/8 (interface start) | risk | chosen |
|---|---|---|---|---|---|
| no IPS for a USB chip | removes the idle power-off and the power-on at every idle exit | **yes: that power-on no longer exists** [C] | no | low: the chip stays on while the interface is up; the start and stop paths and the firmware recovery are unchanged | **0019, on** |
| receive URBs only while powered | no IN tokens while the chip is off or powering on | if (a) holds | if (a) holds | low to medium: changes when receive starts and stops | **0020, on** |
| retry `rtw_mac_power_on` with a power-off and a delay | — | no | no | — | no: after the lock-up every transfer fails, a USB reset fails too [M]; a register-level retry cannot reach the chip |
| settle delay after VBUS on / enumeration | — | no | no | — | no: the failures are seconds after enumeration, never at the first power-on [M] |
| leave the device re-bindable after a failed power-on | — | no | no | — | no: the device no longer enumerates [M]; only a power cut can help (the watcher's long VBUS off, patch 0018) |
| skip the power-on at the interface start (keep the chip on from probe) | — | — | in theory | high: `rtw_mac_power_on()` on a powered chip powers it off and on again anyway (`-EALREADY` path) [C]; skipping it means skipping the firmware download and MAC init | no |

## 5. What was built

**Patch 0019** (`patches/0019-wifi-rtw88-keep-usb-chip-powered-while-idle.patch`): a USB chip is
not powered off when mac80211 reports idle (`rtw_ops_config()` and the IPS work ask the new
`rtw_ips_allowed()`). It stays on from `ifconfig up` to `ifconfig down`. `rtw_leave_ips()` then finds
`RTW_FLAG_POWERON` set and returns at once. The firmware recovery still calls `rtw_enter_ips()`.
PCIe and SDIO unchanged. **On by default**; `rtw88_core.ips_usb=1`
(`/sys/module/rtw88_core/parameters/ips_usb`, writable at run time) restores upstream. Per start
the MAC is powered on twice (probe, interface start) instead of three times, and a hostapd stop
and start no longer powers it off and on. Idle cost: the chip's active power while the interface
is up without an access point, a second or two per start.

**Patch 0020** (`patches/0020-wifi-rtw88-usb-rx-urbs-only-while-powered.patch`): the receive URBs
are submitted in `rtw_usb_start()` (`rtw_hci_start()`, at the end of every power-on, after the
firmware download and the MAC init) and killed in `rtw_usb_stop()` (`rtw_hci_stop()`, before every
power-off), with patch 0016's retry work stopped and its state reset at each start. Probe no
longer submits them while the chip is off. Both run under `rtwdev->mutex`; a flag prevents a double
submit. **On by default**; `rtw88_usb.rx_powered_only=0` restores upstream from the next power-on
or power-off (at boot only through the kernel command line, which this project does not change).
Nothing that runs before `rtw_hci_start()` needs the bulk IN endpoint: the firmware download, the
efuse and the hardware feature report use register reads and bulk OUT [C]; PCIe starts its
receive path at the same point [C].

Why both are on by default: 0019 removes one of the two failure moments for certain and costs
nothing that matters in a car; 0020 is the only software change that addresses the other moment,
and in steady operation it runs no code at all (the URBs are submitted and resubmitted exactly as
before). Both have a run-time switch for an A/B test without a new build.

Wiring: `install/inner.sh` applies both once (like 0017 and 0018) after the spike's rtw88 patches,
and builds `ps.c`, `mac80211.c` and `usb.c` alone with W=1 (empty log required);
`install/verify.sh` checks those logs and the symbols `rtw_ips_allowed`, `__param_ips_usb`,
`__param_rx_powered_only`. `src/` and `initramfs/` are not touched.

## 6. What the next starts will show

- Once per boot after probe: `rtw_8821cu 2-1:1.0: rx: receive URBs only while the chip is powered
  (rtw88_usb.rx_powered_only=1)`.
- At the first idle event after `ifconfig up`: `idle: the chip stays powered while the interface
  is up (rtw88_core.ips_usb=0)`.
- `failed to leave ips state` can no longer appear while `ips_usb` is 0.
- A lock-up at the interface start still shows the -71 lines, `failed to download firmware` and
  init's `ifconfig wlan0 failed`, but **no `ep2 RX three-strikes` before the first -71 and no
  `rx: urb error` lines** (no receive URB is pending then). If the three-strikes line still comes
  first, (a) is ruled out. The watcher's `rxerr` signal will not fire for such a failure; its
  "latched" signature (-71 / `failed to download firmware`) does.
- If no lock-up is seen over many starts, that supports (a) or the reduced number of power-ons;
  one or two good starts prove nothing (about 3 failures in roughly 20 later power-ons so far).

## 7. Risks

- **0019:** the chip and its firmware run while the interface is up but idle; the access point
  then starts on a running chip, as when a second interface joins. If some firmware or MAC state
  were only cleaned by the IPS power cycle, it would now carry over from an access point stop to
  the next start [I]; the watcher's step 3 (driver re-bind) still power-cycles everything.
- **0020:** a mistake in the start/stop pairing would leave the radio deaf (no receive URB). The
  paths are: probe (none or all), every power-on (all, once), every power-off (none), disconnect
  (none). The `rx: urb error` count no longer reflects a lock-up at power-on (see 6).
- Neither changes the power-on itself. If the cause is (b), (c) or (d), the interface-start
  lock-up remains, at one power-on per start instead of two.

## 8. Checks

- Both patches apply to Linux 6.12.118 with the spike's 0008, 0013 and 0016 (`patch --dry-run`) [V].
- Install build, `NAND=1`, in a scratch volume of its own: exit 0. `verify.txt` VERIFIED for the
  install variant (320 ok lines) and the NAND variant (802 ok lines), including the new checks: W=1
  builds of `ps.c`, `mac80211.c` and `usb.c` without warnings, and `rtw_ips_allowed`,
  `__param_ips_usb`, `__param_rx_powered_only` in `System.map`. `zImage-install-nand` 3,659,751
  bytes (403,481 below the limit) [V].
- Not run: anything on the car; no runtime test of the driver (no USB Wi-Fi hardware in the build
  container, no simulator for rtw88). `main.c` (one changed line) was built only in the kernel
  build, not alone with W=1.
