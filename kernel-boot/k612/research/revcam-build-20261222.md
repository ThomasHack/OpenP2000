# Reverse camera in a test build: 0.7.0-alpha.revcam1 (2026-12-22)

Local test build for the owner, branch `test/revcam1` (never pushed), on top of `117bcb8`. It puts
the reverse camera driver (`src/revcam/ark-revcam.c`, `reverse-camera.md`) into the image and loads
it at boot. Nothing in this note has run on the car. Before this build no release carried the
driver: the owner's reverse view (`reverse-camera.md` section 10) showed the UI's guide lines over an
opaque black camera area.

Legend as in `reverse-camera.md`: **[V]** verified (code, log or the unit), **[I]** inferred,
**[U]** unknown, needs the car.

## 1. Which layer, in which order

The LCD controller has five layers: 0–2 OSD1–3, 3 VIDEO1, 4 VIDEO2. The UI draws on OSD1 (fb0),
CarPlay's decoder on VIDEO2. Priorities: LCDC 0x60 holds VIDEO1 [2:0], OSD1 [10:8], OSD2 [18:16],
OSD3 [26:24]; 0x64 [2:0] VIDEO2; the values are a permutation of 0..4.

- Live values `03000204` / `00033001` (stick dump `coldboot.txt`, speedtest13): VIDEO1 4, OSD1 2,
  OSD2 0, OSD3 3, VIDEO2 1 [V]. Nothing in our LCD driver writes 0x60/0x64 [V].
- CarPlay (VIDEO2, 1) shows only through OSD1 (2) pixels with alpha 0 [V]: a higher number is
  higher up [I].
- 4.19 test of 2026-11-18 (`kernel-boot/README.md`, "Video layer test results"): VIDEO1 (`fb3`),
  set up as stock's library does, never appeared, even with OSD1 transparent; VIDEO2 did [V]. Why is
  [U]: VIDEO1 may need something we do not set, or the order works the other way for it.
- Stock put the camera on VIDEO2, hid OSD1 and drew its guide lines on OSD3 [V].

**Default chosen: VIDEO1 under the UI** (`layer=3 prio=1 hide_video2=1`). While the picture shows,
the driver swaps the VIDEO1 and OSD1 fields of 0x60 (`03000204` → `03000402`), so bottom to top:
OSD2, VIDEO2, VIDEO1, OSD3, OSD1. The UI's guide lines and sensor panel stay on top; the camera is
seen only through the UI's see-through camera area. CarPlay's layer (VIDEO2) is hidden from the
first picture until reverse ends and shown again after, so a camera area without a picture is black,
never the phone. Picture size 848x480 at 0,0: the UI's camera area (1280 minus the 432 px panel).

Why this one: it needs no UI layer of its own, keeps the guide lines, and CarPlay's decoder can keep
writing VIDEO2 during reverse. Risk: if VIDEO1 does not composite at all (the 4.19 result), the
camera area stays black with `showing` = 1. Fallbacks, all without a rebuild (section 3):

- `REVCAM_PRIO=0`: firmware order, VIDEO1 on top of everything [I]; picture without guide lines.
- `REVCAM_LAYER=4`: stock's VIDEO2, the layer proven to composite under OSD1. The driver refuses it
  while VIDEO2 is enabled (CarPlay owns it: log "VIDEO2 is in use"), so test it with the phone
  unplugged.

## 2. What changed

- Driver (`src/revcam/ark-revcam.c`), mode 2:
  - priority swap and VIDEO2 hide as above, both undone when the picture is hidden, when reverse
    ends, at a capture restart and at unload (`display_restore`);
  - never a frozen frame: hidden while the decoder's status has bit 4 (no video; polled every
    `status_ms`=200 and read before the capture starts) and when no new frame came for
    `frame_timeout_ms`=250 (50 ms watchdog timer); shown again with fresh frames (2 discarded first);
  - the LCD driver's exports dereference its register base without a check: the driver calls
    `ark_disp_set_layer_en(3, 0)` first (returns -1 before the LCD driver started) and shows nothing
    if it fails;
  - a decoder that did not answer at load is tried again at the next reverse;
  - `layer_setup` (which prints KERN_DEBUG lines in the LCD driver) only at the first picture of a
    reverse, the frame address per frame;
  - sysfs `showing` ("1" while the picture is up), more fields in `status`.
- Build (`install/inner.sh`): a fifth module group `revcam` (i2c-algo-bit, i2c-gpio of this build,
  ark-revcam built with W=1 `-Werror`). It is in the kernel id, `p2000-modules*.sqsh` and the NAND
  root's `usr/lib/p2000-kmod/<id>/revcam/`. No device tree change: with `board=1` (default) the
  driver creates `i2c-gpio.1` and `p2000-revcam` itself. `install/verify.sh` expects five groups.
- Autostart (`install/p2000-autostart`): reads the settings, loads the group in the background right
  after the UI's start (the LCD driver runs then), status line `revcam ...` before `done`. The MCU
  ready frame and car settings go out earlier (start hook); the driver does not depend on them.
- UI: fork patch 0117 (`--reverse-camera FILE`): while reversing the camera area is see-through
  only while FILE reads 1; read every 100 ms while reversing, a frame drawn only on a change.
  Outside reverse it is not read.
- Stick dump (`install/diag.sh`): `revcam.txt` with the driver's status and parameters, the
  autostart line and the driver's kernel log lines (kernel time stamps).

## 3. Switches (no rebuild)

A file `p2000-revcam.conf` in the stick's top directory, else `/etc/openp2000/revcam.conf` in the
root (the image ships none), else the defaults. Never merged. `KEY=value`, `#` comments; a bad value
keeps the default, an unknown key is ignored (both logged). Defaults and checks:
`install/p2000-autostart` lines 224–262.

| Key | Default | Meaning |
|---|---|---|
| `REVCAM` | 1 | **0 = off**: nothing is loaded, the reverse view is as in 0.7.0 |
| `REVCAM_MODE` | 2 | 0 read-only probe, 1 capture to RAM only, 2 display |
| `REVCAM_LAYER` | 3 | 3 VIDEO1, 4 VIDEO2 (refused while CarPlay shows on it) |
| `REVCAM_PRIO` | 1 | layer 3: 1 under the UI, 0 firmware order (on top) |
| `REVCAM_HIDE_VIDEO2` | 1 | layer 3: hide CarPlay's layer during the picture |
| `REVCAM_TIMEOUT_MS` | 250 | no new frame for this long hides the picture (60..5000) |
| `REVCAM_STATUS_MS` | 200 | decoder status poll (0 off, 20..5000) |
| `REVCAM_OUT` | 848,480,0,0 | width,height,x,y on the panel |
| `REVCAM_CAMERA` | ntsc | decoder start format: ntsc, pal, 720p25, 720p30 |
| `REVCAM_UI` | 1 | the UI opens its camera area while `showing` = 1 |

Examples: off — `REVCAM=0`; stock layer — `REVCAM_LAYER=4`; picture on top without guides —
`REVCAM_PRIO=0`; capture only, nothing on screen — `REVCAM_MODE=1`.

## 4. Behaviour (designed; offline only)

- **No video** (decoder status bit 4, as on the unit on 2026-12-07, `90`): nothing is shown, the UI's
  camera area stays black, guide lines as before. Log: `decoder: no video (status 90)`.
- **Video**: after 2 discarded frames the picture shows on VIDEO1 under the UI, VIDEO2 is hidden,
  `showing` = 1, the UI opens its camera area within 100 ms. Log: `picture shown on layer 3 ...`.
- **Video lost mid-reverse**: hidden at the next status poll (≤ 200 ms) or after 250 ms without a
  frame; `showing` = 0, the UI closes the area; VIDEO2 stays hidden until reverse ends. Shown again
  when frames come back.
- **Leaving reverse** (and unload): picture hidden, 0x60 restored, VIDEO2 shown again if it was
  hidden, capture stopped; the UI closes its area. If the CarPlay session ended during reverse,
  VIDEO2 comes back with its last buffer, visible only through the projection page's holes [I].
- **Driver or decoder failure**: logged, nothing on screen; CarPlay and the UI untouched.

## 5. Checks

See ARTIFACTS.md for the build's hashes. Run offline:

- `ark-revcam.c` with W=1 and `-Werror` against the install-nand and spike trees: clean; built
  again inside the release build (`w1-revcam.log`).
- `install/autostart-test.sh`: 0 failures (7 new revcam checks). `install/wifi-test.sh` (diag):
  0 failures. `install/init-test.sh`: 0 failures. `install/nand-test.sh`: 4 failures on macOS,
  the same 4 at `117bcb8` (unrelated).
- UI: `cargo test -p livi-ui --example openp2000_simulator`: 101 passed, among them the new camera
  test. Patches 0001–0116 regenerated from the fork and identical to the committed ones.
- The release build (`release/build-release.sh`, 1,429 s, exit 0): patch 0117 applied (117
  patches); the install kernels' `verify.sh` (five groups, `revcam` 3 modules in the modules image,
  vermagic and load order, the autostart tests), zImage-install-nand 3,671,373 bytes (391,859 to
  spare), NAND root checks 0 failed, `check-ubi.py` 50 ok, 412 of 688 PEBs, `make-stick.sh`
  install-root gates ok; the UI binary carries `--reverse-camera`; the NAND root carries
  `usr/lib/p2000-kmod/486d24ff…/revcam/`. Hashes in `../install/ARTIFACTS.md`.

Not run: anything on the car; the simulator `--check` snapshots for the reverse view with the flag
(the flag changes nothing outside reverse); clippy (fails in `livi-ui-model`, untouched).
