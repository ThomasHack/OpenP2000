# Telemetry in three pages (patch 0553)

2026-12-28. **Simulator only; not run on the unit.** The simulator is the UI as built for the unit
(another processor), the unit's own MCU listener and sender, and an emulated MCU with the
[extension](https://github.com/gozmanyoni/openp2000-mcu) (build 04). The phone's picture was a drawing.

## The pages

| Page | Leads with | Below |
| --- | --- | --- |
| Engine (the first after a start) | coolant | oil, battery |
| Performance, supercharger chosen | Boost (est.) with its bar | power, torque, pedal |
| Performance, any other | power | torque, pedal with its bar |
| Trip | range | fuel, outside |

- The bar has 36 segments: boost against the chosen maximum, or the pedal.
- The icon beside boost follows the choice in Settings > Car: rotors for even boost, a volute for rising.
  Which engines may have an estimate, and the estimate, are as before.
- The engine's speed is not shown; the car's dial has it. It is still used for power and boost.
- The heading says "Engine off", "No car data" or "Demo" beside the title. A flat tyre takes the title's
  place on every page: the tyre sign and "Flat tyre" on red.
- Not known, or too old: `--`, and no segment lit. The car's warnings over the phone's picture are unchanged.
- A big number that needs more room (four digits; boost with a maximum of 10 psi or more) is drawn
  smaller: 72 px in place of 96.

## The button

**Hold Back** on the controller: Engine, Performance, Trip, Engine. Nothing changes the page by itself.

| Control | What the MCU sends | Used for |
| --- | --- | --- |
| Turn, tilts, push | 03 04, 01 02 0c 0d, 05 | the UI and the phone |
| Back | 06 | back |
| **Back, held** | **06, then 07** | 07 was not in the listener's map and did nothing: now `NextPage` |
| Wheel: next, previous, voice | 09 08 17 | the phone, media |

- The MCU sends the 06 as the button goes down, before it can know that it is held. So a hold is
  also one step back in CarPlay or in a menu. To wait for the 07 would make every Back slow.
- A press and its release come 4 ms apart, whatever the finger does. So "Back held for 0.7 s leaves
  CarPlay" (`core_link.rs`) cannot be reached with this controller; it is left as it was.
- While the panel is not on the screen the key does nothing.
- The map is in `initramfs/init` (so in the kernel image) and `carplay-outer.sh`. A UI with this patch
  on an older kernel image stays on Engine.
- That 07 follows a held Back is known from the MCU's application in the emulator. To be tried on the car.
- A wheel button without the extra step back can take its place once its message is confirmed on the
  car: whatever calls `Panel::next`.

## What it costs

The same made-up drive of 6 minutes, ten updates a second, five times over; the drawing code alone, optimised, on
an Apple computer. **The times say how the two compare, not what the unit needs.** The pixels are exact.

| | Pixels an update (most) | Nothing to write | Time an update | A whole page |
| --- | --- | --- | --- | --- |
| Before, one page | 3,927 (15,360) | 3 % | 9.0 us | 259 us |
| Engine | 100 (9,792) | 95 % | 0.15 us | 23-29 us |
| Performance, boost | 2,707 (16,302) | 6 % | 1.2 us | 27-31 us |
| Performance, power | 6,460 (17,778) | 5 % | 2.3 us | 26-29 us |
| Trip | 115 (2,808) | 88 % | 0.17 us | 27-30 us |

- The panel has 184,320 pixels. The largest single copies are digits: 55 x 72 px in the big number, 26 x 36
  and 23 x 33 in the rows; a segment is 7 x 10 or 7 x 6.
- Performance with power leading writes more pixels than the old page, because three big digits change with
  every step. On the unit writing to the display memory may count for more than the rest: to be measured
  there. The log has a line every 300 updates, as before, and one for every whole page.
- Pictures in memory: 595 KiB (before: about 1.6 MB). The buffers of the display are the same two.
- The pictures are read once, on the panel's own thread at the lowest priority. No PNG is read, scaled or
  blended later. If nothing changed the buffers are not swapped.
- From the MCU's message to the new page in the simulator: 0.09 s, the simulator's own steps included.
  A page can wait 50 ms at most, for the last swap to be on the screen.

## Checked

- 156 tests of the UI pass. New: an update gives the same pixels as a page drawn from nothing, from any page to
  any other; numbers of any length lie on plain glass; what every page says; the pages by the button; the ink's
  blending against the display's formula. No pixel is the display layer's key.
- In the simulator: every page, the three kinds of Performance, both sides, Home, Android Auto, engine off, old and
  missing values, a flat tyre, an amber and a red warning, the widest numbers, the button through the real listener.
- Patch 0553 applies after 0549 and 0552, with and without 0550 and 0551 (the PCM 3.0's camera), and gives the fork's tree.
- Not run: the image build, `verify.sh`, anything on the unit.

## Against the design

Fonts, sizes and places were fitted to the design's own files; letters differ by parts of a pixel. The design
says nothing about these, so they are choices made here: the flat tyre heading, the small notes beside the
title, the smaller big number. The glass is the design's (93 %); before it was 70 %. The panel stays dark by
day, as in the design. No limits are drawn for temperatures or voltage.
