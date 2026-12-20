# Wi-Fi chip silent on USB: a fast path and a long VBUS off (2026-12-18)

Offline work: nothing here was sent to the unit. **Nothing below has run on the car.** The watcher
change ran in the offline harness only (`install/wifi-test.sh`); the kernel part was built and
verified locally, not run (section 7). Labels: **[V]** verified (file, build or offline test), **[H]** seen on the car,
**[I]** inference, **[U]** unknown.

## 1. What was seen [H]

speedtest3, several starts in a row (`boot-wave2-20261218.md`): the soldered RTL8821CU on usb1
(`musb-ark e0400000.usb`, device `2-1`) enumerated and probed normally at about 1.5 s
(`rtw_8821cu 2-1:1.0: Firmware version 24.11.0`), then failed every transfer at its first use,
init's `ifconfig wlan0 up` at 4.6 to 5.5 s:

- `musb-hdrc musb-hdrc.1.auto: ep2 RX three-strikes error`
- `rtw_8821cu 2-1:1.0: read register 0x5 failed with -71`
- `invalid fw checksum`, `failed to download firmware`
- init: `ifconfig wlan0 failed` (network status 1)

The watcher (`install/wifi-watch.sh`) did not heal it. Uptime of its steps in one failed start:
31 s "not up at the deadline"; 33 s step 1 (hostapd: `ifconfig wlan0 failed`); 49 s step 2
(network step, failed); 65 s step 3 (rtw88 unbind/bind: the USB reset got
`device descriptor read/64, error -71`, `bind 2-1:1.0 refused`, no wlan0 in 20 s); 95 s step 4
(usb1's `musb-hdrc` unbound and bound, so the glue's 10 ms VBUS cycle): still
`device descriptor read/64, error -71`. It persisted over several restarts of the unit, then
went away by itself after a few more tries. Bluetooth (on a UART) came up in every start.

## 2. What controls the chip's power, from the sources

- **usb1's VBUS GPIO.** `ark1668-p2000-spike.dts`, node `usb@e0400000`: `pwr-gpios = <&gpio3 21 0>`
  (global 117), `id-gpios = <&gpio0 1 0>` (global 1), soft-reset bit 6 of the system register at
  0x78 [V]. The install device tree muxes pad 117 to GPIO (sys 0x1F0 bit 0 clear, stock's value)
  and calls it "usb1 VBUS = Wi-Fi power" [V `ark1668-p2000-install.dts`]. The P305 project's GPIO
  table for the vendor kernel names 117/126 `usb_pwr` (`kernel-boot/README.md`). **Whether GPIO
  117 switches the chip's whole supply, or only a VBUS line beside an always-on rail, is not
  known**: there is no schematic, and nothing has been measured [U].
- **The glue** (`src/musb_ark.c`) drives that GPIO high when it probes (`GPIOD_OUT_HIGH`) and, in
  `ark_musb_set_mode()` (every musb-hdrc bind, the boot included), low for 10 ms (`mdelay`), high,
  then 300 ms to settle [V]. The kernel log line is
  `musb-ark e0400000.usb: host mode (controller reset, VBUS power-cycled)`.
- **Nothing else in the repository drives the chip's power or a reset line** [V by search]: no
  regulator node, no other GPIO named for Wi-Fi in any device tree, nothing in
  `src/ark1668-coldboot.c`. U-Boot never drives GPIO 117 on the boot path, so it is an input after
  a reset [V/I `cold-boot-contract.md`]. That note also lists GPIOs that no driver owns and whose
  meaning is unknown (0, 5, 8, 33, 34, 81, 93, 99); whether one of them feeds the chip is [U].
- **The 4.19 vendor glue** used the same host-mode sequence: soft reset, `INTRUSBE` 0xf4,
  `DEVCTL` 0x99, VBUS 0 / 10 ms / 1, 300 ms (`musb-storage-hang.md` section 2) [V, from the
  note]. The vendor's 4.19 USB core also had a recovery path that mainline lacks: on a
  `hub_port_init()` failure a 3 s timer ran `set_mode(PERIPHERAL)`, waited 1 s, then
  `set_mode(OTG)` ("a controller soft reset plus a VBUS power cycle", same note, section 1). The
  note does not record whether VBUS stayed low for that whole second [U]. It was not carried over,
  and nothing from it is copied here.

## 3. The hypothesis, and how far it holds

**Hypothesis (unproven):** the chip latched in a state that its own reset logic does not leave,
and the glue's 10 ms low pulse is not a real power cycle for a soldered module with decoupling
capacitors (the rail may hold above the chip's reset threshold for much longer than 10 ms). So
neither the boot nor step 4 power-cycles it.

For it: the 10 ms cycle of step 4 did not clear the state [H]. Against it, or at least not
explained by it: **the owner's restarts did not clear it either** [H]. What a restart does to the
chip's supply is not measured: the MCU "briefly cuts power to the main processor"
(`docs/RECOVERY.md`), GPIO 117 returns to input at a SoC reset, and the default of whatever it
drives is unknown. If those restarts removed the chip's supply for longer than the off time chosen
here, a long VBUS cycle will not help either, and the cause lies elsewhere (the alternatives in
`boot-wave2-20261218.md`: something in the start-up changes that only sometimes shows, or the
supply during repeated flashing). The sources neither confirm nor rule this out.

## 4. What was built

**Kernel, install builds only: patch 0018** (`patches/0018-usb-musb-ark-long-vbus-off-on-request.patch`,
applied by `install/inner.sh` like 0017; `src/musb_ark.c`, part of the pinned spike image, is not
changed). The glue device gets a sysfs attribute `vbus_off_ms` (`/sys/bus/platform/devices/
e0400000.usb/vbus_off_ms`; usb0 has its own, never written): default 10, accepted 10 to 5000.
Above 10, `ark_musb_init()` drives VBUS low, logs
`VBUS off for N ms before host mode (vbus_off_ms)` and sleeps N ms (`msleep`); `set_mode` then
does its usual 10 ms and raises it, so the device is without VBUS for about N + 12 ms. The long
wait sits in `init`, not in `set_mode`, on purpose: `init` runs in process context before
musb-hdrc requests its interrupt or registers its root hub, so nothing uses the port meanwhile;
`set_mode` can also be reached under `musb->lock` with interrupts off (musb's `mode` attribute),
and on this single-CPU `PREEMPT_NONE` kernel a busy wait of seconds would stop everything else.
With the default no new code runs at boot.

**Watcher** (`install/wifi-watch.sh`):

- **Off time: 2000 ms the first time in a budget, 4000 ms the second** (`WW_VBUS_OFF_MS`, at most
  5000), and 10 again when the step is over. Reasoning, not measurement: 200 times the boot
  pulse; twice the 1 s wait of the vendor's own recovery path; the same order as the 2 s default
  off time of common USB port power-cycling tools; long enough for a few tens of µF to discharge
  through a module's idle load (an estimate without a schematic). It costs that time on usb1
  only, and only on a recovery step. The second, longer try covers a rail that discharges more
  slowly than guessed.
- **Trigger ("latched").** rtw88 lines for the device on usb1's bus
  (`rtw_8821cu <bus>-<port>:<if>: failed to download firmware` or
  `... (read|write) register 0x.. failed with -71`) newer than the last step (count and last line
  of the kernel log, kept at each step). Lines for usb0 (a Wi-Fi stick in the outside port) never
  count.
- **Fast path at boot.** During the boot polling (every 2 s), the kernel log is read for this only
  while init's network start has failed (status not 0) or there is no wlan0; a healthy boot never
  reads it [V test]. When it holds, the watcher does not wait for the 30 s deadline: it records
  `noap` with cause `latched` (flash-state history and record, as at the deadline), and takes
  step 4 at once. In the car's start that is about 6 to 8 s (failure at 4.6 to 5.5 s, the next poll,
  the record) instead of step 4 at 95 s [I, from the test's timing]. After the step: wlan0 back,
  then the network step (address, hostapd, udhcpd, Dropbear if SSH is on), as the existing step 4
  does.
- **In a recovery round**, a latched chip gets step 4 instead of the cause's cheapest step, and
  later in the run a round starts after one unhealthy check instead of two. Both only while
  `WW_MAX_USB` (2) allows. After two long cycles the ladder is exactly the old one.
- **Unchanged:** at most 6 steps per budget and 2 of them step 4, the 60 s pause after a failed
  round, the 600 s budget, the off switches (`/run/p2000-wifi-watch.off`, `p2000-wifi-watch.off` on
  a stick; they stop the fast path too [V test]), steps 1 and 2 never beside init's running network
  start. Still no NAND write by the watcher, no MCU traffic, no GPIO sysfs: VBUS is changed only
  through musb-hdrc's bind and the glue's own attribute, for `WW_CTRL` (usb1) only [V test].
- A kernel without patch 0018 has no `vbus_off_ms`: step 4 runs as before (10 ms) and the log says
  so.

## 5. What the next occurrence will show

In `events.log` (RAM record, stick dump) and the flash-state record, for a start like the car's:

```
wifi: state at 6 s: hostapd (hostapd is not running (...))
wifi: fast path at 6 s, before the 30 s deadline: the Wi-Fi chip stopped answering on USB (N rtw88 lines: firmware download failed or -71, the last: 'rtw_8821cu 2-1:1.0: failed to download firmware'; M three-strikes errors on musb-hdrc.1.auto; network start status 1) (state: hostapd); step 4 (usb1 re-bound, VBUS off 2000 ms) now, steps 1 to 3 skipped
wifi: action 1/6 at 6 s: step 4 for 'latched' (...)
wifi: step usb1: VBUS off 2000 ms at this bind (the glue's vbus_off_ms; the boot uses 10 ms)
wifi: step usb1: musb-hdrc.1.auto bound at 9 s
wifi: step usb1: wlan0 back at 10 s            (or: no wlan0 within 20 s)
wifi: recovered by step 4 at 14 s              (or: action 2/6 ... VBUS off 4000 ms ...)
```

The kernel log around it: `musb-ark e0400000.usb: VBUS off for 2000 ms before host mode
(vbus_off_ms)`, then the usual `host mode (controller reset, VBUS power-cycled)`, then either a
new `usb 2-1: new high-speed USB device` and `Firmware version 24.11.0` without -71 lines (the long
cycle helped), or `device descriptor read/64, error -71` again (it did not). History line:
`N noap at=6s steps=0 usb=0 cause=latched`, then `recovered` or `failed`.

Reading it: **healed by the 2000 ms or 4000 ms cycle** supports the hypothesis; **still -71 after
4000 ms** says a VBUS cycle of that length does not clear it (or GPIO 117 does not remove the
chip's supply), and the next question is the supply itself (a measurement on the board).

## 6. What could go wrong

- **The off time is not enough, or GPIO 117 is not the chip's supply** [U]: then nothing is
  gained except that the useless steps 1 to 3 and the 30 s wait are skipped; the old ladder
  follows. No new harm.
- **A long VBUS off while the driver is bound.** It never happens: the time is spent in `init`
  after the old musb-hdrc was unbound (rtw88 disconnected with it) and before the new one exists.
  If the bind fails after the off time, VBUS stays low until the next bind or restart; the
  watcher logs `bind ... refused (usb1 is now off until a restart)` as before.
- **The bind blocks the watcher** for the off time plus 0.3 s (kernel, inside the `echo`).
  Nothing else waits on the watcher.
- **The fast path's step 4 runs during the start** (about 6 to 10 s), beside the autostart and
  LIVI. It touches usb1 only. The flash-state record is written at that point (as it would be at
  30 s).
- **Bluetooth: no effect expected.** The RTL8761 is on uart5 (H5), not on USB.
- **usb0 (the stick, a wired phone) is never touched**: the watcher selects usb1's musb-hdrc by its
  parent `e0400000.usb` and writes only that glue's attribute [V test "never usb0"]. The rtw88 line
  match is bound to usb1's bus number.
- **A false trigger.** Lines must name usb1's device and be newer than the last step. A healthy
  chip does not print them; a chip removed during rtw88's own power-off could print one -71 line,
  which can only count while the access point is already unhealthy. The kernel log is a ring of
  128 KiB: if it wraps, the count changes and is taken as new once (one extra step 4 at most,
  within the caps).
- **`invalid fw checksum` alone** is not part of the trigger (it comes with the firmware download
  failure in the car's log).

## 7. Checks

Offline, in the build container `p2000-k419:0.3` with `kernel-boot` mounted read-only:

- `install/wifi-test.sh`: 70 checks pass (61 before; 9 new). With the previous watcher 6 of the new
  checks fail (fast path, twice, never, old glue, later in the run, the vbus_off_ms guard); the
  other three (off switch, usb0 lines, healthy boot's kernel-log reads) are guards that pass both
  ways. Also passes on macOS `sh`; under BusyBox 1.38 ash (python:3.12-alpine) the same 3
  `patch -o` checks fail as before this change, every new check passes.
- `install/init-test.sh` 22, `install/nand-test.sh` 171, `install/bootlog-test.sh` 18,
  `install/autostart-test.sh` 55: all pass.
- Patch 0018 applies with `patch -p1` to the spike's `musb_ark.c` (identical to `src/musb_ark.c`).
- Kernel build, `install/build.sh` with `NAND=1` and a scratch volume of its own
  (`K612_INSTALL_SCRATCH=p2000-k612-install-scratch-wifiheal`, so the shared scratch tree did
  not get patch 0018), from the pinned spike image (`48c7897d…`, unchanged): exit 0; both
  `verify.txt` say `VERIFIED` (install 303 checks, NAND 785 checks, no failure), among them the
  empty W=1 log of `musb_ark.c` with 0018 and `vbus_off_ms_store`/`_show` in `System.map`.
  `zImage-install-nand` 3,655,879 bytes (407,353 to spare), kernel id `5db66aa8…`. This is a local
  build only; no image from it was installed.

Not run: anything on the unit (so neither the glue's long off time nor the fast path has run on
hardware); a real VBUS or supply measurement; the release build.
