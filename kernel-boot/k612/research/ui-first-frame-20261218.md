# The UI's first frame: page-in, not drawing (2026-12-18)

Offline work on why the Amber UI's first frame takes 1.19-1.27 s on the car
(`render_ms` in `ui.log`, runs of 2026-12-17/18; 1.45 s on the first boot after
an install) when the same frame is about 50 ms of qemu-arm time and was
124 ms on the unit when warm. Nothing here has run on the car.

LIVI fork branch `openp2000/wave2-uiframe`:

- `08c3491d` per-frame log (`OPENP2000_FRAME_LOG=1`) and CPU time and major
  faults in the start-up trace.
- `e64f10e7` the start-up code linked first (`platform/p2000/ui-link-order.ld`,
  `build.sh order`).

## Where the time goes

- **The binary is read from NAND as it runs.** `openp2000-ui` is 16.4 MB:
  10.3 MB `.text`, 5.7 MB `.rodata`. In the root squashfs (zstd 19, 64 KiB
  blocks) each first touch of a page reads and unpacks its whole block.
- **The start-up code is scattered.** A qemu-arm trace (`-d in_asm`) of the
  start to the ready line runs 1,364 functions, 1.48 MB of code. In the default
  link order these lie in 110 of the 157 code blocks.
- **Measured offline, the car's way.** The binary was packed like the root
  (`mksquashfs -comp zstd -Xcompression-level 19 -b 65536`) and mounted from a
  loop device in a privileged container (kernel 6.12). It ran under qemu-arm
  to its ready line. The bytes read from the device are the compressed bytes
  the car reads from NAND.

| build | read-ahead 128 KiB | read-ahead 0 | with a livi-core running (whole run) |
| --- | ---: | ---: | ---: |
| 0.5.0 UI (`7a706fd7`) | 5.15 MB, 174 reads | 4.03 MB | 5.41 MB |
| ordered (`e64f10e7`) | 2.52 MB, 74 reads | 1.74 MB | 2.98 MB |

- **Exact pages touched** (squashfs with 4 KiB blocks, ordered build): 1.34 MB
  of code, 620 KB of `.rodata` (246 KB of it is `ridge.png`) and 136 KB of
  `.data.rel.ro`.
- **The car's dump (run5)** shows the UI thread with 89 major faults and
  2.29 s of CPU by 44 s. The CPU was saturated during the start, and a
  megabyte read from NAND cost about 0.14 s of CPU (kblockd busy-waits).
  Decompression runs in the faulting thread and is counted in the UI's CPU.

## Frames before CarPlay (from the code and the new frame log under qemu)

- **No frame is drawn twice at start.**
  - `first` renders the whole frame while the display is held.
  - `no-core` (core's socket is not there yet at 4.7 s) writes that frame
    without rendering it again.
  - When core comes, `core-connected` and `core-seen` draw only what changed
    (the clock, the phone line).
- **The connecting overlay** shows from the phone's session start to its
  picture (about 20.7 to 28 s in run5).
  - Its first frame is a full repaint (dim layer), 12 ms of qemu time.
  - Then a spinner step every 100 ms: 26,872 px in 9 rectangles, 1.8 ms of
    qemu time each, roughly 70 frames.
  - A slower spinner would save a few percent of a CPU in that window. It is
    a visible change and was not made.
- **Knob moves on Home repaint 54-89 %** of the screen because the whole right
  pane changes. That is 545,176, 330,684 and 473,808 px; 3-8 ms render and
  2-3 ms write under qemu, plus three small animation frames. No cheap,
  pixel-identical reduction was found.

## Expected on the car (estimate)

- **Before the first frame:** 2.6 MB less compressed data read and about
  5 MB less unpacked.
  - At about 0.14 s of CPU per MB (run5) that is about 0.35 s of CPU.
  - The UI's own wall time to its first frame should drop by more than that,
    as it also waits on the NAND queue. A guess: 0.4-0.7 s off the 1.2 s.
- **When core connects:** about 0.3 MB less (0.13 MB instead of 0.26-0.80 MB).
  The code core's state brings in now lies in a few blocks behind the
  start-up code.
- **Elsewhere:** the rest of the boot gets the NAND and the CPU back
  correspondingly.

## Not done, and why

- **`.rodata` order:** about 0.4 MB compressed more. The touched data are
  anonymous symbols (`.Lanon.<hash>.<n>`) whose names change with the code, so
  an order file would go stale at once.
- **`MADV_RANDOM` on the executable** (read-ahead off for it): another 0.78 MB
  in the loop test (read-ahead 0 column). qemu-user ignores the advice, so it
  cannot be measured offline, and later first opens (Settings) would read in
  smaller pieces. Worth a car test with the frame log.
- **Pre-rendered first frame, pre-baked glyphs:** the drawing is not the cost.
  A warm full frame is about 5.5 ms of qemu time against about 55 ms cold.

## What to look for in the car's logs

Run the UI with `OPENP2000_FRAME_LOG=1 OPENP2000_STARTUP_TRACE=1`. Its
output goes to `/tmp/openp2000-ui/log`, which the dump saves as `ui.log`.

For a cold start, the variables must be in `ui_start`'s environment. That is
`initramfs/p2000-autostart`, which is inside zImage-spike, so the change has
to wait for a kernel build. Restarting the UI by hand over SSH shows only
warm figures.

- **`frame ... reason=first`:** `render_us` against `cpu_us`.
  - Wall far above CPU means the CPU went to others.
  - `majflt` counts the block reads during the render. It was 10 in the old
    layout under qemu, 1 in the new.
- **`startup-trace ... AppWindow::new` and `draw_if_needed` lines:** their
  `majflt` and `cpu` values.
- **`render_ms` in the ready line:** 1.19-1.27 s before.
- **Every later frame:** one `frame` line each, with `reason`, so the frames
  drawn while CarPlay starts can be counted and costed.

## Checks run (offline)

- **`--check`** under qemu-arm: pass. All 104 frame files are byte-identical
  to the 0.5.0 UI's when built with the same version string. The first
  `--core` frame fingerprint is `bbd84526d6d548f1`, as on the car.
- **`build.sh ui`:** `ui link order: 1616 of 1619 sections found`. The
  stripped binary stays 16,388,292 bytes. The squashfs of the binary alone
  grows by 45 KB.
- **Tests:**
  - Host tests of the example: 67 passed.
  - `platform/p2000/tests`: 15 passed, including the full against partial
    repaint frame test under qemu (`AMBER_SIM`) and five new link-order
    tests.

Not checked:

- **Speed on the Cortex-A5.** Instruction counts are unchanged (same code), but
  cache effects of the new layout are unmeasured.
- **The car's read-ahead** for the root (128 KiB assumed).
- **A run with a real phone.** The traced core had no Bluetooth or phone, so
  the code of a live session is not in the order file and keeps its old
  place.
