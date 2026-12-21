# Pairing again after "Forget this car", and forgetting on the unit (2026-12-21)

Offline only. Built and tested without the unit; nothing here is confirmed on the car. Source: one
diagnostic dump from a stick after the owner tapped "Forget this car" on the iPhone and then could not
pair again (Bluetooth sometimes finished, the pairing window sometimes did not show, two restarts did not
help). The dump has no bluetoothd log, so the cause below is likely, not proven.

## What the dump shows

- The forgotten phone stayed in core's `devices.json`, so it stayed a paging target. The unit kept the
  old link key and paged the phone about 20 times in the first minute, every page failing.
- The helper's reconnect loop disconnects a known phone whose link has been up 10 s with no CarPlay
  session (upstream LIVI). Since 0.5.0 a phone is exempt only while the unit's pairing prompt is open.
  After the owner pressed Pair on the unit, the phone was still finishing its own side (and "Use
  CarPlay?"), and the unit cut the link 12 to 13 s after the answer. The phone then asked to pair again.
  This repeated three times in the dump, with no iAP2 session in between.
- The loop also kept paging the other phone while a pairing ran, which can collide with the pairing on
  the one radio.
- Both `devices.json` and the BlueZ bond live in the flash state, so a restart changed nothing. A phone
  the unit has never seen is not a target, which fits the first pairing working. The path (re-pairing
  over a stale bond) was listed as untried in `stock-round-trip-20261217.md`; it is not a 0.6.0 regression.
- Not proven: whether the pairings completed (no bluetoothd log), and why the window sometimes did not
  show.

## Fixes (fork patches 0105 to 0110)

- 0105: a phone that asks to pair is protected for a grace period of 90 s, from the request and again
  from the acceptance. The loop neither disconnects it for want of a session nor pages any phone
  meanwhile. It ends early when that phone's session starts. Switch: `LIVI_BT_PAIR_GRACE_MS` in the
  helper's environment (milliseconds; 0 = off, the earlier behaviour; set it in
  `/etc/openp2000/carplay.env` like the other `LIVI_BT_` switches; not tried on the unit).
- 0106: a phone that answers a page with "key missing" (it forgot the unit) is not paged again this boot,
  and its bond is removed so it pairs like a new phone. Two authentication failures in a row stop the
  pages and keep the bond. Timeouts and "busy" change nothing.
- 0107: a phone that pairs again starts afresh in the loop (backoff, strikes, the "not paged" mark).
- 0108, 0109: Settings > Phones lists the phones; each has Forget (asks first, Cancel focused), and
  "Forget all phones" removes every phone bond. A touch on a settings row opens its page.
- 0110: the self-heal (0106) removes the bond but not the `devices.json` entry. Forgetting such a phone
  now succeeds although BlueZ no longer has it, and a forgotten phone's pairing grace is dropped.

Tests: all fork suites pass (see the build record of this branch's commit message); the simulator's
`--check` draws the Phones pages.

## Diagnostics

The stick dump now has `bluetoothd.log` (bluetoothd's output in the root's RAM, `/tmp/bluetoothd.log`,
written by `openp2000-services`; no debug flag, so it holds the start line, warnings and errors).
Bluetooth addresses in it and in `livi-core.log` are numbered stand-ins (`bt:A`, `bt:B`, in order of
appearance in that dump, the same in both files, nothing of the address kept). Everywhere else addresses
stay `<addr>`. Without a debug flag bluetoothd will probably not show bonding results; if the next dump
still cannot settle it, `bluetoothd -d` for one test is the next step (owner's call, costs CPU).

## What the car test must show

1. On the phone: Forget this car (and Bluetooth > Forget This Device). On the unit: the phone is still
   in Settings > Phones. Pair from the phone; press Pair on the unit. CarPlay should start without a
   second pairing request, and `livi-core.log` should show the grace lines ("pairing grace over").
2. If it fails: `bluetoothd.log` and the `[bt]`/`[pairing]` lines tied by the `bt:` tokens.
3. Settings > Phones > Forget on a phone, and Forget all: the entry goes, no paging of it at the next
   boot (`[devices] pages` lists only the others), a later pairing works like a new phone.
4. Unchanged: a normal cold start still reaches the first picture in about 22 s.

## Second car test (fixtest1): what it showed

Offline analysis of the stick dump of the second car test; nothing here is confirmed on the car.

- The first diagnosis (stale bond, the unit cutting a pairing short) was aimed at the wrong problem. The
  fixtest1 dump has a clean fresh pairing and a 36-minute session. The grace code worked, but it was not a
  real test: the phone was no longer in the device list.
- The failure came after the phone forgot the car. The unit kept paging it. Each page brought the link up,
  the phone refused CarPlay, and the unit dropped the link after 10 s ("connected but no session"). Then
  15 pages followed 1 s apart while BlueZ still ran the earlier `Connect` calls, and BlueZ answered
  `br-connection-busy`. After that no pairing request from the phone reached the unit, also after "Forget
  all phones" and a phone restart. The radio then reported busy for about 15 minutes, and a unit reboot (which
  resets the controller) was the only cure. The same pattern was seen on the car on 17 Dec
  (`stock-round-trip-20261217.md`), where an adapter power cycle cleared it.
- Likely cause: a paging storm that leaves the controller busy. Not proven: the dump had no HCI trace and no
  times in `bluetoothd.log`.
- The self-heal of 0106 never fired: the answers were timeouts, `br-connection-refused`, "connected but no
  session" and `busy`, never "key missing".
- The owner's iPhone was itself in a bad state once (it could not reconnect until it was restarted). That is
  a separate, phone-side fault; it does not explain why only a unit reboot helped the second time.
- Forget all worked (the paging stopped). Whether BlueZ's bond removal succeeded was not logged.
- Per phone: the build had a Forget page behind each phone's row, but the row looked like an info line.

## Fixes of the second round (fork patches 0111 to 0116; offline, not yet on the car)

- 0111: two "connected but no session" drops in a row (no pairing, no session) hold the phone for this boot;
  `br-connection-refused` counts as an authentication strike. A phone that connects by itself, pairs or
  starts a session is released.
- 0112: no `Connect` starts while the previous one for that phone is still running (the 15 pages 1 s apart).
- 0113: the adapter is power-cycled (off, on) when BlueZ keeps answering busy and no session or pairing is
  open, and once after Forget or Forget all. Switch: `LIVI_BT_BUSY_RESET` (0 = off). The cure that worked on
  17 Dec, now automatic.
- 0114: core logs whether forgetting a phone removed its bond (`[devices] unpair ...`).
- 0115: the helper logs why it drops a Bluetooth link.
- 0116: Settings > Phones shows Forget on each phone's row (Forget all phones stays last).

The fork branch is `openp2000/fix2` (patches 0105 to 0116, `patches-proposed/`).

## What the next car test must show

1. Forget the car on the phone, reconnect: no storm of pages (at most one `Connect` at a time), and the
   phone is held after two drops. If the radio still goes busy: `[bt] radio reset` in `livi-core.log`, then a
   pairing request that arrives without a unit reboot.
2. Forget on the unit (one phone, then all): the log line says whether the bond was removed.
3. The dump holds `bluetoothd.log` with times, `btmon.txt` and `bluetooth.txt` (below). If the radio wedges
   again, the HCI trace and the adapter state settle whether it is the controller.
4. Unchanged: a normal cold start still reaches the first picture in about 22 s.

## Released as 0.6.1-alpha

Released as 0.6.1-alpha (2026-12-21) on the owner's decision, to be tested on the car the next day.
What is confirmed on the car: with fixtest1 (grace period, Forget all, Phones without row buttons) the owner
could recover and delete phones. The fixtest2 parts (0111 to 0116: two-strike stop, no overlapping `Connect`,
adapter power cycle, Forget on each row, the diagnostics) are built and tested offline; the stick of that car
test suggests fixtest2 was probably not installed, so they are not confirmed on the car. The release has
both diagnostics switches in `bt-diag.conf` at 0 and `release/STAGE` `alpha`. The uptime stamps, name and
address masking, `bluetooth.txt` and the whole core log in dumps stay on. To switch the rest on, see
`docs/TESTERS.md`.

Open: after pairing again, CarPlay can show the connecting spinner with no picture until Bluetooth or Wi-Fi is
toggled on the phone (owner's report, on one of the test builds). Not diagnosed.

## What the dump collects (branch fix/bt-busy, offline only)

The fixtest1 dump could not prove the controller wedge: no HCI trace, no times in `bluetoothd.log`, no adapter
state, and a phone name in `bluetoothd.log`. The next build adds, all from the stick dump:

- `bluetoothd.log`: an uptime in front of every line (`openp2000-services` `btstamp`, shell builtins, one idle
  shell; the daemon writes into a FIFO). Bluetooth does not depend on this: `openp2000-services` holds the FIFO
  open on both ends until bluetoothd is up, bluetoothd ignores SIGPIPE (a dead reader loses log lines only), and
  without a FIFO it writes the file itself. With `BT_DEBUG=1` bluetoothd runs `--debug=<patterns>` for
  `src/adapter.c`, `src/device.c`, `src/profile.c`, `src/agent.c` and `plugins/policy.c` (glob patterns with `:` between,
  `*src/adapter.c` and so on; checked offline against the image's real bluetoothd 5.82 under qemu: the option is
  accepted, and a pattern list selects the files it names; if bluetoothd exits at once with the option,
  `openp2000-services` starts it again without; BlueZ takes the patterns as `--debug=PATTERN`). The log is kept in three
  chunks of 256 KiB (head `.0`, previous `.1`, current) in RAM, all dumped.
- `btmon.txt`: HCI traffic from `btmon -w` into two ring files `/tmp/btmon-[ab].snoop` (4 MB in all, newest
  kept), started after the autostart is done plus 10 s at nice 19 (`openp2000-carplay` `btlog_late`,
  `openp2000-services start btlog --if-enabled`). The dump holds a text rendering through an allow-list
  (packet header lines and Status, Reason, Handle, Role, Link type, Encryption, Capability, L2CAP, PSM, CID,
  Result, Address only); keys, PINs, passkeys, confirmation values, names, payloads and hex dumps never pass.
  The raw files stay in RAM. A wedge shows as a pairing attempt with no `Connection Request`, or as repeated
  `Connect` commands with Status Command Disallowed.
- `bluetooth.txt`: `Powered`, `Discoverable`, `Pairable`, `Discovering` and each known device with
  paired/bonded/trusted/connected/blocked (stand-ins; one bounded `bluetoothctl` call per device, none if the
  daemon does not answer).
- `livi-core.log`: the whole file and the previous generation (up to 1.5 MiB), no longer a tail of 1000 lines.
- Names: `name:A`, `name:B`, the same in every file of a dump, from the names bluetoothctl reported and from the
  line formats that carry one (`uinput for`, the kernel's `input: ... as /devices/virtual/input/`, `Name:`,
  `Name (complete):`, `Alias:`). Tested with invented names under mawk and BusyBox awk.

Switch: `/etc/openp2000/bt-diag.conf` (`BT_DEBUG=1`, `BT_BTMON=1`; both on in the test builds, both 0 in the 0.6.1 release). Cost at start: one `mkfifo` and one forked idle shell; `btmon` starts after
the CarPlay start, so nothing in the first-picture path.
