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

**Source on the steering wheel**: Engine, Performance, Trip, Engine. Nothing changes the page by itself.
(2026-12-29; before that it was Back, held, which is also one step back in CarPlay and in menus.)

- The car's message is 1D6, byte 1, bit 6. The bit is from a public list of the E90's messages:
  **not checked on a car**. The app asks for 1D6 only while the panel is up.
- One press is one page, however long it is held. A press that began before the panel came up, or whose
  message is more than 2 s old, does nothing.
- The panel can be up while the car's own picture is on the screen, as nothing tells the app which one is:
  Source then changes the page unseen, and the CIC's source as always.

There are two kinds of buttons of the car: those we hear and the head unit hears too, and those only we hear.

| MCU | We hear Source | The CIC hears it |
| --- | --- | --- |
| Original firmware | no, and there is no panel | yes |
| Extension, build 04 (minor number 0) | yes | **yes: it changes its source as well** |
| Extension, build 05 (minor number 1; simulator only, not released) | yes | not while the panel is up and our picture is on the screen |

- For the second kind the app sends the MCU a rule and a time (16/C2, 16/C3; `p2000-mcu-ready --hold 6
  --rules 000001d6814000`): 6 s, every 3 s, and 0 as soon as the panel goes. If the app stops for whatever
  reason, the button is the CIC's again within 6 s. The MCU has the last word: it holds nothing back while
  the car's picture is shown, and refuses the messages the car needs.
- An MCU that says minor number 0 is never sent these. No MCU file is part of this repository.
- To hold a button back, the MCU has to be in line between the car and the CIC. With both on the same
  wires the CIC hears the car directly.
- Another button is one line in `bmw.rs`; a setting for it is for later.
- The button needs nothing in the kernel image: the listener passes the car's messages on as they are.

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
- From the press to the new page in the simulator: 0.05 to 0.2 s, the simulator's own steps included.
  A page can wait 50 ms at most, for the last swap to be on the screen.

## Checked

- 158 tests of the UI pass. New: an update gives the same pixels as a page drawn from nothing, from any page to
  any other; numbers of any length lie on plain glass; what every page says; the pages by the button; the ink's
  blending against the display's formula. No pixel is the display layer's key.
- In the simulator: every page, the three kinds of Performance, both sides, Home, Android Auto, engine off, old and
  missing values, a flat tyre, an amber and a red warning, the widest numbers, the button through the real listener.
- Patch 0553 applies after 0549 and 0552, with and without 0550 and 0551 (the PCM 3.0's camera), and gives the fork's tree.
- Source, with the emulated MCU, builds 04 and 05: six presses are six pages; held for 6 s is one page; the CIC gets
  every press from build 04 and none from build 05; the other wheel buttons reach it with both; with the car's
  picture on the screen build 05 passes Source on.
- `tools/p2000-mcu-ready-test.py`: the two frames as documented, eight rules in frames of 24 bytes at most, and
  no frame at all for a wrong rule or time.
- Not run: the image build, `verify.sh`, anything on the unit.

## Against the design

Fonts, sizes and places were fitted to the design's own files; letters differ by parts of a pixel. The design
says nothing about these, so they are choices made here: the flat tyre heading, the small notes beside the
title, the smaller big number. The glass is the design's (93 %); before it was 70 %. The panel stays dark by
day, as in the design. No limits are drawn for temperatures or voltage.
