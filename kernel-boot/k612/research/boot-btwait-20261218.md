# Bluetooth step, audio start and the programs the start scripts run (2026-12-18)

Offline work on the car's logs of 2026-12-17/18 (0.5.0 rc1 runs 2-3, the 2026-12-17 run 1,
the wave 1 run 5). Nothing here was run on the car. Numbers are marked: **car** (read from the
car's logs), **offline** (measured in the armhf root under qemu or in the script tests),
**estimate**.

## 1. The audio wait never saw the adapter

The shared `audio_start` (initramfs) waits for `\[helperd\] adapter .* up` or
`published _airplay\._tcp` in core's log. Core writes the helper's line as
`[helper] [helper] adapter <addr> up (RFCOMM ch 3)`, so the first pattern never matched. In
every run, PipeWire started from the Bonjour line, 1.3-2.0 s before the adapter was up (car):

| run | published | adapter up | audio start | audio up | screen SETUP req / answer | first audio SETUP |
|---|---|---|---|---|---|---|
| 12-17 run1 | 22.56 | 24.54 | 23.74 | 29.89 | 37.47 | 46.15 |
| rc1 run2 | 18.53 | 20.00 | 19.38 | 22.08 | 27.58 / 31.82 | 33.18 |
| rc1 run3 | 17.54 | 18.89 | 18.37 | 20.58 | 28.46 / 32.70 | 34.74 |
| wave 1 run5 | 17.08 | 18.69 | 17.91 | 21.84 | 24.28 / 27.14 | 27.67 |

`install/p2000-autostart` now overrides `audio_start` with only the trigger changed:
`] adapter <addr> up (RFCOMM`, or, should that line be missing, `] phone connected ` or
`] active session`. The caps are unchanged (livi + 8 s, 20 s after services-bt, 100 polls),
so audio always starts. Core's log is read only once LIVI's start is recorded (none of the
lines can be there before; the shared wait grepped the growing log 15-25 times for nothing).

Why the adapter and not the phone's connect: PipeWire's start took 2.2-3.9 s on the car (rc1
and run5). From the adapter line (run5: 18.69, plus up to one 0.3 s poll and about 0.4 s to
the services start) it is up by about 21.6-23.4 s (estimate): before the screen SETUP request
(24.28) and 4.3 s or more before the first audio SETUP (27.67). With a session 2-3 s faster
(for example a shorter screen SETUP wait) the first audio SETUP comes at about 24.7-25.7 s:
PipeWire is still ready first. From the connect (20.69) it would be up at about 23.6-25.3 s:
inside the 24-27 s window, and in the slow case after a first audio SETUP that came 3 s
earlier.

What it changes, honestly: PipeWire's start no longer overlaps the profile registration and
the adapter's power-up (17.9-18.7 in run5), but it now overlaps paging, the connect and the
Wi-Fi join (19.3-22.6). Whether the session is earlier overall is not known: expect between
0.5 s earlier and 0.5 s later for the first frame (estimate).

## 2. The CPU that no live thread shows

run5's summary (car): /proc/stat non-idle 4179 ticks in 44 s; the 30 processes listed sum
to 2989. The rest, about 11.9 s, is: processes below the top 30 (at most 5 ticks each), the
CPU of programs that have exited (in their parent's reaped-children time, which the diag did
not print), threads that ended inside live processes (the diag summed live threads only), and
softirq time taken in the idle task. run5's data cannot split it.

`install/diag.sh` now also reads each process's own stat: its time with its ended threads, and
its reaped children's time (orphans end in init's). The summary gets a line "cpu not in a live
thread (live threads N, ended threads of live processes N, reaped children N)" and the
processes ranked by it. The next car run says where the 11.9 s is.

### Programs the start scripts run in the window (code, run5 timings; offline trace)

The bt step was traced offline: the real `openp2000-services start bt` in the armhf root
under qemu, every program counted through PATH wrappers, with stand-ins for bluetoothd and
avahi-daemon that log their first line after 0.2-2.9 s and take their bus name 0.3 s later
(the qemu poll costs more than the car's, so the car's poll counts are estimated from the
3.1-3.7 s the step takes there).

| script, window (run5) | before | after |
|---|---|---|
| services bt, 6.07-10.79 | 12 fixed + one dbus-send and one sleep per 0.1 s poll: offline 10-19 dbus-send, 6-15 sleep; car about 15-25 of each (estimate) | 12 fixed + 4-5 dbus-send (offline, any first-line time), more sleeps (8-29) |
| autostart audio wait, 10.9-17.5 (after: to 18.9) | per 0.3 s: 3 forks, sleep, grep of core's whole log: about 22 greps | the greps only after LIVI's start: about 5 |
| services audio, 17.9-21.8 | about 30 sleeps, 3 nice, 3 nohup, renice per wireplumber thread | unchanged |
| carplay start, 11.3-17.0 | about 7 pgrep, 20 sleep, 4 grep; the web waiter 3 per second | unchanged |

Costs per program (offline, qemu, minus a bare exec): sleep +2.6 ms, grep +9, pgrep +14,
dbus-send +17.5 (and dbus-daemon serves each one). On the A5 (estimate): sleep 3-5 ms,
dbus-send 10-25 ms with dbus-daemon's share, a busybox grep of a 20-60 KB log 5-15 ms.

Saving (estimate): 10-20 fewer dbus-send in the bt step, 0.1-0.4 s of CPU, while bluetoothd
and avahi load; 15-20 fewer greps while core starts, 0.1-0.3 s. Programs started by these
scripts in the window: about 250-300, so they are 1-3 s of the 11.9 s; the rest is not in
them.

Why this could shorten the bt step where wave 1 did not: wave 1 counted 33 then 17 programs
with daemons that answered at once, so the programs that grow with the wait (a dbus-send and
a sleep per 0.1 s for 3 s or more) were not in its count. Wave 1 did shorten the part before
the step (i2c to "services bt start": 1.72-1.77 s in rc1 and older, 1.27 s in run5, car). It
may not help: if bluetoothd's 3.1-3.7 s is mostly its load from NAND (the read queue, a
high-priority kworker), fewer polls free CPU that the load does not use. The new
"services bluetoothd logging" line separates the two on the next run: from "bt start" to it
is the load, from it to "bluetoothd ready" is bluetoothd's own start.

## What to look for in the next car logs

- boot-times: `services bluetoothd logging` (new), the time from it to `bluetoothd ready`,
  and `bt start` to `bt up` against 4.7 s (run5).
- `audio-wait adapter up after X s` (was `helper up`); `services audio start` 0.3-0.7 s
  after the adapter line in core's log; `services audio up` before the screen SETUP request.
- summary.txt: the new `cpu not in a live thread` section.
