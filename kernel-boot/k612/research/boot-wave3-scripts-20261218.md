# Start scripts before core's start: Bluetooth from the start, fewer programs (2026-12-18)

Third set of start-up changes, start scripts only. **Nothing here has run on the car.** Numbers are
marked: **car** (read from the speedtest4 logs, run10), **offline** (measured in the containers),
**estimate**.

## Where the time went (car, speedtest4, uptime in seconds)

| Step | Time |
| --- | --- |
| autostart start | 3.02 |
| modules, mcu-ready (background send) | 3.21, 3.23 |
| nothing logged (settings, then the LCD's start under the splash) | 3.23 to 4.16 |
| lcd, prep, ui started | 4.16, 4.30, 4.39 |
| bt built in, i2c built in | 4.44, 4.50 |
| services bt start (the services script's first line) | 5.72 |
| system dbus ready, bluetoothd ready, bt up | 6.68, 9.00, 9.13 |
| audio built in, config written, keys ok | 9.23, 9.56, 9.64 |
| carplay start, carplay core start | 9.68, 10.11 |
| first CarPlay picture | 23.18 |

The CPU was busy for all but 6 s of the first 47 s (car), so only removing work or removing waits
helps. Between "bt up" and core's start there were 0.98 s of scripts (car): the audio group's mark,
LIVI's configuration (0.33 s), the keys (0.08 s), and in `openp2000-carplay start` 0.43 s before
`core start`, in which it ran three `pgrep` and two `grep` programs (code).

## What changed

All in `install/p2000-autostart` (used by the install and the NAND kernels; the shared
`initramfs/p2000-autostart` is in the pinned spike kernel and is unchanged) and in the root's
`openp2000-carplay` and `openp2000-services`.

1. **Bluetooth's part in the background from the start.** The install autostart now has its own
   `main()`: right after the settings' link it starts, in the background, the Bluetooth and MFi
   groups (`load_group`, same order) and then `openp2000-services start bt`. The settings, the LCD,
   the prep and the UI run beside it. The result is collected with `wait` (no poll) right before
   LIVI's start, which is the step that needs it; the `services-bt ok|failed` status line is marked
   there, and the background groups' failed marks are added to the `done` count. Core still starts
   only after Bluetooth's services are up (core before Bluetooth stays rejected). A boot-times line
   `autostart services-bt starting in the background` is new; no mark was removed or renamed. The
   `bt` and `i2c` status lines can now come before or after `lcd`, `prep` and `ui`.
2. **Configuration and keys while bluetoothd loads.** When the carry and wlan0 are there already
   (or init's network start has finished), `config` and `keys` run before the Bluetooth result is
   collected. Otherwise the shared order is kept exactly: services-bt, audio, the network wait
   (0.2 s polls, 30 s), config, keys. So with a late carry nothing changes, including the audio
   wait's caps. In run10 the network part was there when the old order reached it (config marked
   0.33 s after the audio group, no wait: car).
3. **Settings without a program per line.** `settings()` took the carriage returns out with
   `$(printf '%s' "$line" | tr -d '\r')`, a subshell, a pipe and `tr` for each of the 23 lines of
   the root's `p2000-openmmi.conf` (comments too). The override removes every CR with the shell's
   pattern removal. Same values and messages (test below).
4. **sysfs read with the shell.** `fb_is_lcd`, `splash_state` and `console_bind` read their sysfs
   files with `read` instead of `cat`; the splash mark's directory is made only when missing.
5. **LCD wait.** It polls every 0.05 s instead of 0.2 s, 200 times (10 s, as before). Under the
   splash the LCD is normally up right after its start (run10: no poll was needed), so this only
   matters without the splash.
6. **`openp2000-carplay`.** `running` and `pid` read `/proc/<pid>/comm` (what `pgrep -x` matches;
   `pid` gives the lowest pid, as pgrep's first line); `autostart_running` and the web switch are
   read with `read` loops instead of `grep`. Before core's exec: three `pgrep` and two `grep` fewer;
   after it, five `pgrep` and one `grep` fewer while core and its helper start.
7. **`openp2000-services`.** Daemons start with HUP ignored by a subshell that then execs them
   (the same pid is recorded, as with `nohup`); the avahi user is looked up in `/etc/passwd` (the
   image's NSS is `files` only) instead of with `id`. Three programs fewer in the bt part.

Considered and left: the services' 0.1 s polls (`ready` asks D-Bus only after the daemon's first
line; a shorter poll after it would trade about 25 ms of latency per daemon for more `dbus-send`
programs: no clear gain); `p2000-root` (the chroot runs the root's `env`; doing the environment with
BusyBox's `env` outside would save one exec per call, 3 calls, estimate 10-30 ms each: small, and
`p2000-root` is used by other tools); core's socket wait after its exec (20 or more `sleep`
programs while core starts; it gates only the `livi started` mark, not core).

## Program starts before and after (offline)

The autostart runs in the initramfs BusyBox ash (Debian busybox-static 1.35, the unit's binary),
which runs its applets without a new exec: the cost of a "program" there is a fork. Measured by
running the real NAND autostart (`p2000-autostart-nand` on the install and shared scripts, paths
moved to a made-up unit tree, hardware steps stubbed, groups built in, splash on, carry present,
MCU send enabled) under qemu in `p2000-k419:0.3`, reading the kernel's fork counter. Under qemu
every fork of the emulated program counts twice (checked: one `$(:)` = 2), so the numbers below are
halved. Two runs each, identical.

| Autostart, forks | before | after |
| --- | --- | --- |
| from start to asking for `openp2000-services start bt` | about 150 | about 48 (now before the settings) |
| from start to `openp2000-carplay start` | about 176 | about 81 |
| whole run to `done` | about 240 | about 156 |
| `settings` of the 23-line file | about 80 | 0 |
| LCD start under the splash and its check | about 12 | about 2 |

The root scripts run in Debian's dash, where each program is a fork and an exec of a dynamically
linked binary from the NAND root. Counted with PATH wrappers in the armhf root under qemu (services
already up, the UI running, a stand-in bluetoothd):

| Root scripts, programs | before | after |
| --- | --- | --- |
| `openp2000-carplay start`, before core's exec | 7 (env, setsid, pgrep 3, grep 2) | 2 (env, setsid) |
| `openp2000-carplay start`, after core's exec | pgrep 5, grep 1, sleep 20 | sleep 20 |
| `openp2000-services start bt` | 30-32 | 28-29 (nohup 2 and id 1 gone; the rest varies with timing) |

Under qemu (offline, not the car's times): `carplay start` to `core start` 0.21-0.24 s before,
0.00-0.01 s after; `core running` to `web off` 0.16-0.21 s before, 0.00-0.01 s after.

## Expected effect (estimates)

- "bt up" to core's start: 0.98 s (car) becomes about 0.1-0.3 s (estimate): config and keys are
  done before, and the carplay prelude has no program left before `env setsid livi-core`.
- "bt up" itself: the services' start is asked for at about 3.2 s instead of 4.5 s, and its 1.2 s
  until its first line (car: loading `p2000-root`'s chroot, `env`, dash, `mkdir`, `chmod`, `flock`
  from NAND) and the 3.4 s of the bt step now share the CPU and NAND with the settings, the LCD and
  the UI start. Earlier by 0.5-2.0 s (estimate; wide because the step is mostly page-in under load).
- Core's start: 1.2-2.8 s earlier (estimate), about 7.3-8.9 s instead of 10.11 s.
- First CarPlay picture: 0.6-2.0 s earlier (estimate). Not all of core's gain reaches the picture:
  core's and the helper's start are CPU-bound, and the phone's own steps do not move.
- The UI's first frame may come 0.1-0.5 s later (estimate): it now shares the CPU with Bluetooth's
  start. The kernel's splash stays on the screen until then.
- CPU: about 95 fewer forks in the autostart before core's start, five fewer program execs in the
  carplay prelude, six fewer after core's exec, three fewer in the bt part (offline counts); on the
  A5 this is in the order of 0.1-0.4 s of CPU (estimate).

## Checks (offline)

Docker `p2000-k419:0.3`, the `kernel-boot` directory mounted read-only:
`install/autostart-test.sh` 66 ok, 0 failed (55 before this work; also five runs at once, all
pass); `initramfs/autostart-test.sh` 37 ok; `install/init-test.sh` 22 ok; `install/nand-test.sh`
171 ok; `install/wifi-test.sh` 70 ok; `install/bootlog-test.sh` 18 ok. On the host:
`rootfs/test-services-ready.sh`, `rootfs/test-carplay-config.sh`, and the new
`rootfs/test-services-start.sh` and `rootfs/test-carplay-start.sh`, all pass; the two new ones also
pass in dash (`p2000-k419:0.3`) and in the armhf root under qemu, where `test-carplay-start.sh`
compares `running`/`pid` with the root's own `pgrep -x` (9 names, including two processes of one
name).

New install checks: the services' start is asked for before the LCD's start and runs beside it,
config and keys before `services-bt`, LIVI after it (fails with the shared main: both stubs time
out); the background order (Bluetooth group, MFi group, services; core after them); a late carry
keeps the shared order; `services-bt failed` and a failed Bluetooth module in the background are
counted in `done`; the LCD poll (0.05 s, 200 polls); `settings` gives the same values and messages
as the shared one on a file with CRs at the end and in the middle, comments, bad values and
unknown keys, without running `tr`; drift checks for `settings()` and for the steps of `main()`.

The `openp2000-carplay` and `openp2000-services` sections of `rootfs/check-inside.sh` were run in
an older built armhf root under qemu with the old and the new scripts mounted over the image's: the
same 78 ok lines both times (and the same 7 failures, from the PipeWire part in that read-only
root). The full `check-inside.sh` (image build) was not run.

Not run: an image build, anything on the car.

## What to look for on the car

- boot-times: `autostart services-bt starting in the background` at about 3.2 s; `services bt
  start`, `bluetoothd ready`, `bt up` earlier than 5.72, 9.00, 9.13; `config written` and `keys ok`
  before `services-bt ok`; `carplay start` to `carplay core start` well under 0.43 s; `carplay core
  start` against 10.11.
- UI: `ui started` against 4.39 and the UI's first frame time in `ui.log`.
- status: `done 0`; `bt` and `i2c` lines may sit between `lcd` and `ui`.
- The first CarPlay picture against 23.18 (one run is within the phone's 0.3-0.6 s spread).
