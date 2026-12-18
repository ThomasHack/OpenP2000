# Wi-Fi chip locked after the access point started: earlier step 4, a real "deaf" (2026-12-18)

Offline work: nothing here was sent to the unit. **Nothing below has run on the car.** The changes
ran in the offline harness only. Labels: **[H]** seen on the car (speedtest5's stick record),
**[V]** verified offline (file, source or test), **[I]** inference, **[U]** unknown.

Follows `wifi-selfheal-20261218.md` (the fast path and the long VBUS off, patch 0018) and
`wifi-deaf-20261217.md` (rxerr and deaf).

## 1. What happened [H]

speedtest5, the second logged start of the day (boot 105 in the flash-state history; a fresh
power-on, not a unit that stayed on). The soldered RTL8821CU on usb1 (device `2-1`) probed
normally. init's `ifconfig wlan0 up` (7.4 s) and hostapd's start (7.9 s) succeeded, and the
network status was 0. At 8.93 s the chip stopped answering on USB:

- `musb-hdrc musb-hdrc.1.auto: ep2 RX three-strikes error`
- `rtw_8821cu 2-1:1.0: write register 0x5 failed with -71`, then about 1,100
  `rtw_usb_reg_sec: ... status: -71` lines
- 9.70 s: `failed to download firmware`, `leave idle state failed`, `failed to leave ips state`
- patch 0016's `rx: urb error -108, submitted again (N so far)`: 20 by 19 s, 90 by 53 s

hostapd still reached `AP-ENABLED` at 19.4 s (11.5 s in COUNTRY_UPDATE; 2.5 s in a good start).
The watcher saw `apdown` at 10.6 s and `ok` at 19.5 s. wlan0 received 0 packets. The phone
connected over Bluetooth at 20.9 s, LIVI sent `CarPlayStartSession` at 21.5 s, and core printed
`active session #1` at 21.6 s, but no station joined and no control connection came. The watcher
reacted at 50.8 s (receive errors still rising after 3 checks) and took step 3; its USB reset
turned the chip into "no device on USB" (`device descriptor read/64, error -71`, `bind refused`).
Step 4 would have come at about 90 s; the record ends at 68.8 s.

Three gaps in the watcher [V, from the code before this change]:

1. The boot fast path read the kernel log only while the network status was not 0 or wlan0 was
   missing. Here the status was 0 and wlan0 was there.
2. The rxerr and deaf paths always took step 3, even with the lock-up signature present.
3. `deaf` and the 240 s session check counted core's `active session` as a session. Core prints
   it at the Bluetooth stage, before the phone is on the Wi-Fi, so `deaf` could not fire after a
   CarPlay phone's Bluetooth connection.

## 2. What changed

`install/wifi-watch.sh`:

- **One kernel log read per check** (`ww_kscan`, one `dmesg` into one `awk`): patch 0016's receive
  error count, usb1's three-strikes count and the signature. The receive error count and the
  signature are both bound to usb1's device (`rtw_8821cu <usb1 bus>-...`); lines for a device on
  usb0 never count. Before this change the receive error count took any device's line.
- **The signature** (`WW_SIG_RE`) adds three rtw88 messages to the two it had: `failed to leave
  ips state` (`ps.c`, `rtw_leave_ips`), `mac power on failed` (`mac.c`, `rtw_mac_power_on`) and
  `failed to power on mac` (`main.c`). All three are printed only when the chip's power-on
  sequence failed [V, read in the 6.12.118 source]. `invalid fw checksum` and the
  `rtw_usb_reg_sec ... status: -71` lines are still not part of it.
- **Boot**: with the network status 0, wlan0 present and the cause `apdown` or `hostapd` for
  `WW_BOOT_SIG_S` (4 s), the kernel log is read every boot poll (2 s); a signature newer than the
  last step takes the fast path (history `noap` cause `latched`, step 4 with the long VBUS off,
  then the network step).
- **With the access point called up** (every check passes), a new signature takes step 4
  (cause `latched`, history `radio`):
  - at the first check that sees it, if no station is in wlan0's ARP table (nobody uses the
    Wi-Fi);
  - with a station in the table, once wlan0's received packet count
    (`/sys/class/net/wlan0/statistics/rx_packets`) has not moved for `WW_RXERR_CHECKS` (3)
    checks since the signature was first seen. A phone in a session sends all the time.

  Receive errors are not needed. The parallel kernel work (rtw88 patches 0019 and 0020) keeps a
  USB chip powered while the interface is up and submits the receive URBs only while the chip is
  powered, so a chip that locks up at power-on prints no `rx: urb error` lines at all. Otherwise
  the signature is only logged: `signature seen while the access point is called up: ...; a
  station on wlan0 (received packets N), receive errors rising: yes|no; no step yet` (once per
  change, at most 5 times a boot).
- **rxerr and deaf** take step 4 instead of step 3 while the signature is new and `WW_MAX_USB`
  allows; the log says `cause '...' and the chip stopped answering on USB: step 4 ..., not step 3`.
- **A real session** (`WW_SESSION_RE`): core's `control connection from` or `RECORD (session
  started)` (line formats of a good start, run11). Used by `deaf` and by the 240 s session check.
- **deaf after CarPlayStartSession**: when a `CarPlayStartSession sent` line came with or after
  the Bluetooth connection, `WW_DEAF_START_S` (20 s) after that line's uptime with no station, no
  session and no ARP entry is `deaf`. A good start had its control connection 0.9 s after the
  line. Without such a line the old 90 s after the Bluetooth connection still applies. No Apple
  device on USB (wired), once per Bluetooth connection, as before.
- **The clock** (`ww_clock_note`): once the system clock is past 2026-01-01 (the phone set it; the
  unit has no RTC [V: no `CONFIG_RTC_*`], every start begins at the Unix epoch), and not before
  60 s of uptime, the Unix time the boot began goes into the RAM record and, through
  `bl_clock`, into the boot history: `N clock at=Ts steps=S usb=U cause=set start=E k=...`.
  Until then one `date` per 10 s period.

Unchanged: at most 6 steps per budget and 2 of them step 4, the 60 s pause after a failed round,
the 600 s budget, both off switches, steps 1 and 2 never beside init's running network start. The
watcher itself writes no NAND (history lines and records go through `bootlog.sh`, as before), sends
nothing to the MCU and does not use GPIO sysfs.

`install/bootlog.sh`: `bl_clock`, the `start=` field (at most 10 digits, nothing else accepted),
and the record's LIVI section counts `CarPlayStartSession sent`, `control connection from` and
`RECORD (session started)` beside `active session`.

`install/diag.sh`: the stick dump masks SSH key fingerprints (`SHA256:<fp>`), the network name's
unit suffix (`carplay_<id>`) and the live network name from `hostapd.conf` (`<ssid>`) in every
file it writes. Before, `net.log` and `kmsg-*.txt` carried the host key fingerprint, and the
kernel logs carried the network name with its suffix (`bootlog.txt` was already masked).

## 3. run12 with the new watcher [I, from the log's times and the code; not run]

- 9.4 s: network status 0 (init's "quiet (network status 0)" at 9.42).
- 10.6 s: first poll with `apdown`; the 4 s count starts.
- 12.6 s: 2 s, no read.
- about 14.6 s: 4 s; the kernel log is read. The signature (10 lines for `2-1`, the last
  `failed to leave ips state`) is newer than the last step (none): fast path. History `noap
  at=14s cause=latched`, record, step 4: musb-hdrc unbound, 1 s, VBUS off 2000 ms, bind, 0.3 s
  settle, enumeration, rtw88 probe; then the network step (wlan0 address, hostapd restarted,
  udhcpd restarted).
- If the long VBUS off brings the chip back (not known: it has never run on the car), the access
  point would be up again at roughly 20 to 25 s (hostapd's 2.5 s country setup included). The
  helper does not page the phone while wlan0 has no link-local address
  (`[bt] reconnect: no link-local address on the access point yet` in run12), so the Bluetooth
  connection and StartSession would come after that.
- If the boot path had missed it (for example a lock-up only after AP-ENABLED): the first check
  with the access point called up (about 29.5 s) sees the signature and no station: step 4
  there, with or without receive errors. With a station in the ARP table, step 4 comes 3 checks
  later if wlan0 received nothing (about 60 s), or earlier through rxerr where the kernel still
  prints receive errors (patch 0020 off, or a lock-up after power-on): about 50 s, step 4, not 3.
- With patches 0019 and 0020, `failed to leave ips state` no longer occurs (the chip is not
  powered off while idle). A lock-up at one of the two remaining power-ons still prints the
  register `-71` lines and `failed to download firmware` or `mac power on failed`; at the first
  one (`ifconfig wlan0 up`) init's network start fails and the old fast path applies (status not
  0); at a later one the cases above apply. How soon: the next 2 s boot poll once the network
  status is not 0, or 4 s of `apdown`; with the access point called up, the next 10 s check
  (no station) or 3 checks later (a station that receives nothing). `deaf` would fire at the check at or after 41.5 s (20 s after the
  StartSession line), so about 49.5 s, also with step 4.

Before: step 3 at 53.3 s, step 4 at about 90 s.

## 4. Cost on a healthy start [V offline for the read counts; the CPU time is not measured]

- Boot polling: no extra kernel log read. A good start's access point is up about 2.5 s after
  hostapd starts, and the network status is written in that time, so `apdown` lasts under 4 s
  (run11 never showed `apdown` at a poll). The harness checks a start with 2 s of `apdown`: one
  kernel log read in all (the deadline snapshot), as before.
- With the access point up: one `dmesg` per 10 s, as before (the old rxerr check also read it
  every period). The old pipeline was `dmesg | grep -o | tail | sed`; now `dmesg | awk` with three
  pattern tests per line, about 1,400 lines for a full 128 KiB ring. Not measured on the unit
  [U]; on the one Cortex-A5 core it is expected to be some tens of ms per read [I]. The first
  such read is about 10 s after the access point came up, as before.
- `date`: once per 10 s from 60 s of uptime until the phone has set the clock, then never.
- LIVI's core log: read only when its size changed, as before (one more pattern per line).
- Flash state: one more history line per boot (about 80 bytes, one append and one sync) once
  the phone has set the clock, no earlier than 60 s of uptime. Boots without the phone write
  none.

## 5. What can go wrong

- **A false step 4 on a working chip mid-drive.** Step 4 cuts usb1's VBUS for 2 s and makes a new
  wlan0: a CarPlay session on the Wi-Fi would drop. What prevents it:
  - the lines must name usb1's device and be newer than the last step (count and last line);
  - with the access point up and **a station in wlan0's ARP table**, the signature acts only
    if wlan0 has received no packet for 3 checks (30 s) since it was seen, or through rxerr
    (receive errors still rising over 3 checks, the rule as before; then step 4 replaces
    step 3, which would also have dropped the session). A phone in a wireless session sends
    all the time, so its packets keep the count moving [V harness: no step];
  - with **no station** in the table, the signature acts at once; nobody is on the Wi-Fi then,
    so the cost of a false step 4 is the access point gone for a few seconds;
  - the signature messages are rtw88's power-on and register-access failures; none appeared in
    the kernel logs of the good starts on the sticks (speedtest5 run11, speedtest4 run10,
    speedtest3 run9) [H];
  - caps: 2 step 4s per budget, 6 steps, the 600 s budget.
- **Ring wrap.** The kernel log is a 128 KiB ring. If rtw88 spam pushes the signature out, the
  count drops and is taken as new once it changes; with the access point up, step 4 still needs
  the two other signs. In run12 the ring had wrapped a little by 65 s and the signature lines
  were still there [H].
- **A phone slow to join after StartSession.** `deaf` after 20 s with no station, no session, no
  ARP entry. A phone that is just slow gets step 3 (or step 4 with the signature) while it is not
  using the Wi-Fi; once per Bluetooth connection. Whether any phone takes longer than 20 s is
  [U]; a good start took 0.9 s.
- **Wired CarPlay** is assumed to print the same `control connection from` line (the same
  CarPlay stack) [U, not checked in a wired log]. It only affects the 240 s session check's
  record (no step); `deaf` skips wired phones anyway.
- **The long VBUS off may not clear the lock-up** (`wifi-selfheal-20261218.md`, section 6) [U].
  Then step 4 runs twice and the old ladder follows, as before.

## 6. How long the unit was off

The history now has, per boot with the phone, `start=E` (Unix time at boot). For two
consecutive boots N and N+1: `start(N+1) - start(N)` is boot N's run time plus the time the unit
was off. Boot N's end is not recorded (nothing runs at ACC off), so the off time is known only as
an upper bound: `start(N+1) - start(N) - T`, T being the largest `at=` of boot N's lines.
A boot without the phone has no `start=`.

## 7. Checks

Offline, in the build container `p2000-k419:0.3` with `kernel-boot` mounted read-only:

- `install/wifi-test.sh`: 84 checks pass (70 before; 14 new: 13 for the watcher and the clock
  line, 1 for the dump's identifiers). Among them a locked chip with signature lines and no
  receive errors: step 4 at the first check (no station), step 4 after 3 checks (a station,
  nothing received), no step (a station still receiving). With the previous watcher and
  bootlog.sh (the new diag.sh), 12 fail: 10 of the 13 new checks (the other 3 are guards that
  pass both ways: usb0 lines at boot, a healthy start's kernel log reads, a phone that joins),
  the changed "session with the Bluetooth connection" check (a control connection now) and the
  reworded fast-path text; with the previous diag.sh the dump's two identifier checks fail too. Also passes with macOS `sh`; under BusyBox 1.38 ash and
  awk (python:3.12-alpine) every check passes except the 3 that need `patch` (not in that image),
  as before.
- `install/bootlog-test.sh` 19 (18 before, the clock line's format new; it fails with the old
  `bootlog.sh`), `install/init-test.sh` 22, `install/nand-test.sh` 171,
  `install/autostart-test.sh` 66: all pass.

Not run: anything on the unit; the kernel or release build (no file of it changed); a test with a
real wired CarPlay log.
