# Back to the original system and back to OpenP2000 (2026-12-17)

On 17 December 2026 the owner took the tested unit from OpenP2000 0.4.0-alpha
back to the original system with the vendor's full update (route C3 in
[docs/RECOVERY.md](../../../docs/RECOVERY.md), Mr12Volt's BMW CCC/CIC/NBT
download), then installed v0.4.0-alpha again with an `install-root` stick
made from the published release (its files checked against the release's
`SHA256SUMS`).

The system started. Two things failed: wireless CarPlay ("there was an issue"
on the phone) and Settings > SSH access, which stayed on "working". After a
restart SSH was on, and the logs were read over SSH (read only, apart from
the Bluetooth steps below, each one approved by the owner).

## Confirmed on the car

- **The original system came back** with the vendor's full update, and the
  original system started (already in RECOVERY.md and STATUS.md, commit
  `e7f5e4d`).
- **The state partition survives the vendor's full update.** After the round
  trip `p2000-state` (mtd12) still held the settings, the Bluetooth pairing
  under `/var/lib/bluetooth`, LIVI's CarPlay pairing and the SSH choice and
  password hash. The kernel printed UBIFS "recovery needed" and "recovery
  completed" at mount: that is the journal replay after an unclean stop,
  not damage. The SSH host key was new: the vendor update erased the user
  data partition (mtd7), where the old one was, and the unit made a new one
  in the state partition. The host key pin was replaced only after the owner
  compared the new fingerprint with the one on the unit's screen.
- **The kept pairing no longer worked.** The phone had paired with the
  original system in between. Its key for the car changed; the unit still
  held the old one.
- **A pairing could not be answered from the screen.** When the phone asked
  to pair again, BlueZ asked the helper's agent, the helper asked core and
  core published the request as `interaction`. The Amber UI drew nothing for
  it, so the agent declined after its 10 s wait. Every attempt ended the same
  way.
- **The reconnect loop cut the link.** The helper's Bluetooth reconnect loop
  drops a phone whose link has been up for 10 s without a CarPlay session
  (`STALE`). It did so during a pairing attempt.
- **The Bluetooth controller stopped taking connections.** After many
  refused attempts the RTL8761B answered every new connection with
  "br-connection-busy" for about 15 minutes, and a pairing attempt from the
  phone reached the unit not at all (no HCI traffic in a `btmon` trace).
  `bluetoothctl power off` then `power on` cleared it.
- **The way out that worked:** the stale bond removed on the unit
  (`bluetoothctl remove`), the controller power-cycled, a temporary
  `bluetoothctl` agent (NoInputNoOutput, accepts for five minutes) set as the
  default, and the phone paired from its Bluetooth settings. CarPlay came up:
  MFi authentication passed and the first video frame reached the decoder.
  The new pairing is in the state partition. The temporary agent, its log and
  the traces were removed from the unit afterwards.
- **Why SSH access stayed on "working".** The Dropbear that `p2000-ssh on`
  starts goes to the background with the helper's stdout still open. The
  UI's SSH page reads the helper's output to its end, so it waited for
  Dropbear to exit. SSH itself was on; only the page hung. The Dropbear
  started at boot shows the same thing: its stdout is the boot log
  (`/var/log/net.log`).

## The fixes (pairing and SSH confirmed on the car since, see below)

In the OpenP2000 repository:

- `kernel-boot/k612/install/p2000-ssh` starts Dropbear with stdin and stdout
  on `/dev/null`. `ssh-access-test.sh` has a check that reads `on`'s output
  to its end, as the UI does, with a stub Dropbear that keeps its stdout like
  the real one: it fails with the old helper and passes with the new one.

In the LIVI fork, patch 0018 (fork branch `openp2000/pairing-fixes`):

- **The pairing prompt.** The UI shows LIVI's own pairing page (title, the
  phone's name, the six-digit code, Decline and Pair) when core publishes a
  pairing request, over the page in front. Turning the knob moves between
  the buttons, pushing chooses, Back declines, touch takes the buttons. It
  closes when answered or when core closes the request, and the page it
  covered comes back. It is not shown over a phone's picture in projection.
  Code: `examples/openp2000/pairing.rs` and the controller in
  `openp2000_simulator.rs`.
- **The agent waits 25 s** for the answer instead of 10.
- **A phone that is pairing is left alone** by the reconnect loop: while an
  agent request for that phone is open, its link is not dropped.
- **A phone that keeps failing is paged less often.** After the 15 fast
  attempts the loop waits 30 s, doubled after each further run of 15 failed
  attempts, up to 120 s. This is a mitigation: that fewer pages keep the
  controller from getting stuck has not been shown.
- **The SSH page** waits at most 0.5 s for the output of a helper that has
  exited, so a program the helper left running cannot hold it.

## On the car with the fixes (build from main, c21f102)

The owner flashed the release build of `c21f102` on 17 December 2026:

- **Pairing from the prompt works**, and **SSH access switches on** without
  the page hanging.
- **Bug:** the prompt appeared only once Settings was opened. The UI's core
  link wakes the controller (`Msg::State`) only for changes of keys the
  settings pages read (`redraws_settings`), and `interaction` is not one of
  them; opening Settings reads the whole state, which showed the waiting
  request. Fixed in patch 0018 (`core_link.rs: follows_change`, with a unit
  test): a change of `interaction` alone wakes the controller, so the prompt
  opens over any page. Built and tested offline, not yet confirmed on the
  car.

## Checks run

- `ssh-access-test.sh` in `p2000-k419:0.3`: 0 failed (the new check
  included); with the old `p2000-ssh` the new check fails.
- In `mrlivi-builder:0.1`: the host tests of `livi-helper-stack` (with
  `bluez`), `livi-helper`, `livi-helperd` and `livi-ui-model`, and the P2000
  UI's unit tests: all passed. The UI's `--check` at 1280x480 passed with the
  new pairing steps (knob, Back, a request core closes, the way back to
  Settings); the pairing page was looked at in its captures.
- The 18 patches applied with `git am` on clean upstream `6f08c8c8` give the
  fork branch's tree (`fa92c722`); 0001 to 0017 came out of `format-patch`
  unchanged apart from the series count in their subject lines.
- Clippy on the changed crates: nothing new in the changed code. The fork
  already fails `clippy -D warnings` in `dsp_eq.rs` and `ssh_access.rs`
  (earlier patches).

Not run: the ARMv7 build (the release build does it), anything on the unit.

For the overlay fix: the P2000 UI's unit tests (66, the new one included)
passed, and the 18 patches applied on `6f08c8c8` give the fork's tree
(`5d1eb418`); 0001 to 0017 are unchanged.

## Open

- Re-pairing over a stale bond through the new prompt, without removing the
  bond first, is expected to work (the request did reach the agent with the
  old bond present) but has not been tried.
- A phone that has never paired goes through the same agent path, so
  v0.4.0-alpha is expected to refuse it too. Not tried on the car.
- What makes the controller stop taking connections is not known.
