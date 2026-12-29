# Fault codes: Home > Vehicle (2026-12-29)

**On the car twice, 2026-12-29.** First by the owner's report only: reading worked, the codes
stayed after clearing. Then with patch 0561 and a log: six units answer, and two codes of the
junction box were cleared and did not come back. Engine, gearbox and stability control do not
answer. See the end of this note. It needs
build 06 of the MCU extension, a separate project
([openp2000-mcu](https://github.com/ygoz88/openp2000-mcu)). Its first version needed one flash page more than the
vendor's application; since the evening of 2026-12-29 it fits into the same pages (1636
bytes of 1680). Most of its code was rewritten for that, the relay and the buttons
that run on a car since builds 04 and 05 included.

## What it does

- Home gets a fourth entry, Vehicle, only with an MCU that says it can ask the car
  (`16/41`, minor number 2) and whose notice was accepted. Wide screen only.
- Fault codes > Read asks 8 units of a BMW E9x (11 before patch 0561), one after the other, and shows the
  codes of each. One that gives no answer is not in the car or not reached.
- Clear, for one unit or all with codes, is a page of its own that asks first. The
  units are read again afterwards, so a fault that is still there shows again.
- The airbags' codes are shown and not cleared. The MCU refuses that too, and it refuses
  clearing while the engine runs, and both jobs while another tester is on the bus.
- The MCU's bus controller tries a message once, so on a busy bus one can be lost. A unit
  that gives no answer, or half of one, is asked up to three times. "Cleared" is what the
  unit says and the second reading shows, never that the request was sent.
- Tyre pressures would be the second page. Not built: they need sensors in the wheels.

## The way of a request

1. UI (patch 0559, `examples/openp2000/faults.rs`) runs
   `p2000-mcu-ready --fault-codes read --unit 12 --send`: one `16/C4`.
2. The MCU puts the fixed KWP2000 request on the car's bus and passes on what the unit
   sends, `16/44`.
3. `mculisten` makes a line of it, without reading it:
   `{"signal":"faults","unit":18,"job":1,"result":0,"parts":[[8,16,8,88,2,39,158,36]]}`
4. The UI puts the parts together: `58 n`, then number (2 bytes) and status (1) each.

## Texts and values

- **Texts** for 458 codes of the 11 units come with it (`fault_texts.tsv`), from
  `bmw-codes.json` of [Klemme15](https://github.com/Expos-AI/Klemme15) (GPL-3.0-or-later),
  written in that project's own words with the source of each. A push on a code shows
  the whole text, what to check and the status. The other codes show as a number.
- **The engine matters.** Most of the engine unit's texts are for some engines only (14
  name the M3's S65). They show for the engine chosen in Settings > Car; without a choice
  the page says so and gives no guess. A text can still be wrong for another
  version of a unit. None was compared with a car.
- **The owner's own list** goes first if there is one, `fault-texts.txt` in
  `/var/lib/openp2000`: `29F4 text`, or `12:29F4 text` for one unit. Open: a way
  to put it there, and `NAND_STATE_COPY`, without which it is gone after a restart.
- **Looked at and not used** (2026-12-29): a database under the MIT licence has generic P
  codes only, which a BMW's units do not give; other BMW lists have no licence or are made
  from BMW's own files.
- **Stored values** (mileage and conditions when the fault came) are not read. Public
  descriptions of the M3's engine unit name the KWP2000 request `17` for the details of
  one fault. It would be a third job in the MCU. The mileage may be the same in many
  units; the rest differs from unit to unit and needs a recording from a car.

## Checks that ran

- The two C programs: `p2000-mcu-ready-test.py`, `p2000-mculisten-test.py`, no failure.
- UI: 314 tests of the settings model, 174 of the UI; the screen checks at 1280x480 (CIC)
  and 400x240 (PCM).
- All together, in a private simulator: the vendor's MCU application with build 06, the
  two programs, the UI and made-up units. Read, clear with the engine running (refused)
  and off, a fault that comes back, another tester (refused), units that are silent, refuse
  or ask for time.
- The same application with and without build 06 on the same traffic, a recorded M3
  drive included: what the vendor's code sends stays the same.

- A second look at the MCU's code found one fault, fixed the same day: a tester that started
  while a unit was still listened to had its answers taken for ours, and the MCU sent `30`
  frames beside it. Now it stops at the first frame of another tester.

The listener is in the start-up kernel, so both cars' `BASE` changed. In the CIC's, that
program is the only one of 87 files that differs from the pinned one before.


## Not known

- Whether engine, gearbox and brakes are reached from the bus the P2000 is on.
- Whether every unit takes these forms of the requests; sources differ for clearing.
- What the status byte means for each unit. It is shown as it comes.

## After the first run: compared with others (2026-12-29)

**The requests are the usual ones.**

| | Ours | Others |
| --- | --- | --- |
| Clear | `14 FF FF` | the same in Klemme15 and superwofy's E9X-M-CAN-Integration-Module, and in the latter's recordings of a BMW tool with a CIC (63), an MSD80 engine (12) and a cluster (60) |
| Read | `18 02 FF FF` | the same in Klemme15 |
| Session | none | none: the published job descriptions of junction box and footwell module say default session |

**What others do and we did not** (the first three are in patch 0561):

- After `7F xx 21` (busy) Klemme15 asks again, for clearing as well: the unit did nothing.
  We take it for a refusal.
- They name the unit's reason, `7F 14 xx`. We drop it, in the log too.
- superwofy's tool ends with the advice to switch terminal R off and on.
- Both also clear a second list, the shadow or info memory (`31 06`), which we neither read
  nor clear. It is not what a repeated `18 02` shows.
- The request goes out once at the MCU. A read is repeated by the UI, a clear is not.

**Status byte.** Klemme15 reads bits 5 and 6 as ISO 14230 has them: `01` stored, `10` comes
and goes, `11` present now; bit 7 asks for the warning lamp. It says itself that this is not
confirmed for BMW. So `6x`, `7x`, `Ex` and `Fx` would be present, `2x`, `3x`, `Ax` and `Bx`
stored only. A present fault coming back after clearing is right; a stored one is not.

**Engine, gearbox, stability control.** They are on the PT-CAN, the P2000 on the K-CAN.
superwofy's code says in a comment that the junction box passes `6F1` from the K-CAN on to the
PT-CAN; the same project, though, asks the engine on the PT-CAN itself, and nothing
says that an answer comes back to the K-CAN. No source found has tested it. Ours got none in
one test, three tries each. So: not reached from here, as far as known, with the reason open.
The OBD socket (D-CAN) reaches them; that would take an adapter there.

**Open:** which of three it was with the clearing: present faults, a refusal, or a lost request.

### Patch 0561 (on the car 2026-12-29)

- Each unit says what its last clearing did: cleared, how many codes are still there, refused
  and why, no answer.
- A lost request is sent again, up to three times, clearing too; a busy unit is asked up to
  five times. The list is read one second after the unit's yes.
- The status is in words, with the byte beside it.
- The log has each answer as it came: `[ui] fault codes: Junction box, clear: Answer([54, ff, ff])`.
- Engine, gearbox and stability control are not asked any more. A line on the page says so.

### Tyre pressures

[bmw-cic-tpms](https://github.com/mr-perfekt/bmw-cic-tpms) (GPL-3.0) reports, from two cars
(E63, E84), that the unit with wheel sensors (address 20) puts the pressures on the bus by itself: `31C`,
bytes 2 to 6 for front left, front right, rear left, rear right and spare, 25 mbar each, FF for
none; standing still they are those of the last drive. The UI reads the first four already
(`bmw.rs`), in the same form. So a page of them needs no request and no other MCU build.
Temperatures are not on the bus and need a request (`21 ..` to unit 20), which the MCU
extension does not have. This car has no such sensors: no `31C` was seen, and the unit does not answer.

### Second run on the car (2026-12-29, image fault2, MCU build 06, from the log)

- Airbags, car access, junction box, cluster, footwell module and climate answered to the first request;
  parking sensors and tyre pressure not in three.
- Junction box: `A6D1` status 61 and `C914` status 24. Clearing: `54 FF FF` at the first try,
  none a second later, none at the next reading of all units.
- So the codes went although `A6D1` read as "present now". Why they stayed on the first run is not
  known: that build did not log what the units said.
