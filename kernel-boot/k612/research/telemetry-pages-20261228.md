# Telemetry in three pages (patches 0553 to 0555)

2026-12-28, 2026-12-29. **On the car:** a test image with patch 0553 and MCU build 04 showed the pages, and a
wheel button changed them (owner's report and log, 2026-12-29). So did the
learned wheel buttons of patch 0554 (owner's report, same day), then an image with all of 0554 and build 05 (last
section; not each part was noted). The checks below are from the simulator. It is the UI as built for the unit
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

## The buttons

Settings > Car > **Wheel buttons** has four rows. Which buttons a car has, and which its radio has no use for,
differs, so none is built in. (Patch 0553 had Source built in; before that it was Back, held.)

| Row | Choices |
| --- | --- |
| Button | "Press the button now", then the driver presses it; or not set |
| Action | nothing, next or previous telemetry page, play or pause, next or previous track, Home screen |
| Original radio | only with an MCU that cannot hold a button back: says that the radio gets it too |
| Clear this button | at once; the row is there only with a button set. Clear all buttons, on the page before, asks first |

- The decoder of the car says which messages have such buttons: 1D6 for a BMW of the E series. A button is one bit that
  rises. Two at once, or one that was down already, are not taken. Leaving the page ends the waiting.
- A button that another row had moves to the new one. The choices are in `telemetry.conf`
  (`button1=1d6:1:10:next-page`; test image screen1 wrote `:pass` or `:hold` after it, which is still read) and so kept over a power-off.
- The rows are there only with an MCU that passes on the car's messages. 1D6 is asked for only while a button has an
  action or a row waits.
- One press is one action, however long it is held. A press whose message is more than 2 s old does nothing, nor
  does any while the reverse camera is shown. The telemetry actions do nothing while the panel is not up.
- Nothing tells the app whether our picture or the car's is on the screen: with the car's, a press acts unseen.

Seen on the car (E90 M3, 2026-12-29): at rest `C0 0C`; `C0 4C` changed the page; `C8 0C`, `C4 0C` and `C0 1C` came
as well. Which button is which is not noted; public lists call the first two volume up and down.

**What the original radio gets.** A button that has an action is always taken from it where the MCU can do that: the
same press doing something else in the background helps nobody (the owner's decision, 2026-12-29). There is no setting.

| MCU | We hear the button | The CIC hears it |
| --- | --- | --- |
| Original firmware | no, and there are no such rows | yes |
| Extension, build 04 (minor number 0) | yes | yes; the row says that a newer MCU is needed |
| Extension, build 05 (minor number 1; on the car 2026-12-29, not released) | yes | not while our picture is on the screen and the action can be done |

- The app sends the MCU a rule for each and a time (16/C2, 16/C3; `p2000-mcu-ready --hold 6 --rules
  000001d6811000`): 6 s, every 3 s, and 0 as soon as none is to be held. If the app stops for whatever reason, the
  buttons are the CIC's again within 6 s. The MCU has the last word: it holds nothing back while the car's picture is
  shown, and refuses the messages the car needs.
- **Only the CIC does not hear it.** Other parts of the car hear the wheel directly and act as before.
- On the owner's E90 the wheel button with the recirculation sign (`1D6`, `C0 1C`) puts the CIC's radio on the
  screen; it does nothing to the air. In the two presses the MCU's log covers, the change to the car's picture came
  0.6 to 0.9 s after the press. The emulated MCU does not change the picture at this message by itself, so the change
  most likely starts in the CIC, and holding the button back should prevent it: to be confirmed on the car. `C0 4C`
  turned the pages and the picture stayed.
- To hold a button back, the MCU has to be in line between the car and the CIC.
- An MCU that says minor number 0 is never sent these. No MCU file is part of this repository. Nothing in the kernel
  image is needed for it.

## Brightness and contrast

Settings > Screen has brightness, contrast and saturation for the whole screen, the gauges included, and a page
Camera for the reverse camera's, which come on top. The LCD controller has a colour register for each layer: OSD1
(this UI, 0x144), OSD3 (the gauges, 0x154), VIDEO2 (the phone, 0x134) and VIDEO1 (the camera, 0x1d8). The driver
writes all of them from the device tree at its start, the same value for each, and nothing else in it does.

**Not known until a car test:** that the registers act on the two OSD layers, which are RGB, as on the video layers,
and that the display still finds the layers' key (black) with another brightness. The emulation has no such registers.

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
- With the emulated MCU, builds 04 and 05: a button learned through the settings pages from the car's message, six
  presses are six pages; the CIC gets every press from build 04 and none from build 05; the other wheel buttons reach
  it with both and do nothing here; with the gauges away build 05 passes the button on.
- Patch 0554: 161 tests of the UI pass, 305 of its settings; `--check` at 1280x480 and 400x240.
- `tools/p2000-mcu-ready-test.py`: the two frames as documented, eight rules in frames of 24 bytes at most, and
  no frame at all for a wrong rule or time.
- Not run: an image with patch 0554, and 0554 on the unit.

## Against the design

Fonts, sizes and places were fitted to the design's own files; letters differ by parts of a pixel. The design
says nothing about these, so they are choices made here: the flat tyre heading, the small notes beside the
title, the smaller big number. The glass is the design's (93 %); before it was 70 %. The panel stays dark by
day, as in the design. No limits are drawn for temperatures or voltage.

## Later on 2026-12-29: build 05 on the car, choosing a button

- **On the car [owner's report, no log read]:** a second unit, in line with the CIC, with an image of patch 0554 and
  the MCU extension's build 05: "it all worked". It is the first run of build 05 on a real MCU.
- **Seen there:** the press that is to be learned still went to the CIC, which switched to its radio.
- **Patch 0555, in the simulator and then on the car with build 05 [owner's report, no log read]:** while a row waits, two rules hold back all of `1D6` that is 0 at rest (`3F` of the
  first byte, `F3` of the second), and they stay until the learned button is let go. With build 05 the CIC gets nothing
  of a press of 2 s, with build 04 it gets it as before. 161 tests of the UI pass, `--check` at both sizes too.
