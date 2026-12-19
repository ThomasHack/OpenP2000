# The media host's answer to the screen SETUP (2026-12-18, wave 2 "hostready")

Offline work only; nothing here ran on the unit. Labels: [car] read from car logs,
[qemu] measured offline (armhf under qemu on the build machine, not the Cortex-A5),
[est] estimate, [inf] inferred.

## Problem

Speed test 1 (wave 1 build, run5) [car]: livi-gst-host started at 14.91 s (Output::warm_up);
the phone's screen SETUP came at 24.28 s and its answer at 27.14 s (2.87 s; core's
`ANSWER_TIMEOUT` is 4 s, then `dataPort=0` and no picture).

## Where the time goes

- `livi-output` `process::run` calls `ensure_init()` (gst::init: the plugin registry) **before**
  it connects to core. Core queues commands until the connection, so every answer waits for
  GStreamer's start. OP_LISTEN itself only binds the receiver socket and replies (video.rs
  `open_receiver`): answering at bind time (candidate c) is already the case.
- The NAND root had no registry (`GST_REGISTRY=none` in release builds; `~/.cache` is in the
  RAM overlay), so the first GStreamer start of every boot scanned all 39 plugins in
  gst-plugin-scanner [car config].
- [qemu, 0.5.0 root] full scan: 123 files / 38.7 MB mapped, 364 ms; with the image registry
  (below): 31 files / 9.8 MB, of which 5.6 MB is what any start maps (GStreamer, GLib) and 4.2 MB
  the two device plugins and their libraries (libgstcodecs, libgstvideo, libgudev, libv4l2, ...),
  which the decoder pipeline needs anyway; fully cached start 106 ms.
- [car] CPU to 44 s: idle 2.6 s; ~0.14 s CPU per MB read from NAND; 49 MB read in all.
  rc1 (host started on demand at 28.46 s, after Bluetooth): first answer ~34.7 s, 6.3 s after
  spawn. run5 (started at 14.91 s, beside Bluetooth and PipeWire): 12.2 s [inf: both are the
  host's start under load; no host log was collected, so the split between registry scan, NAND
  reads and CPU contention is not measured].
- [inf] The scan also paged in the audio plugins' libraries early. With a registry those are read
  at the first audio SETUP instead, inside the host's single main loop: hence OP_PREPARE below.

## Changes

1. `rootfs-nand/gst-registry.sh` (build.sh step 2, `GST_REGISTRY=image`, default; release on):
   the root's own registry, made by the image's GStreamer under qemu, **without** the plugins
   that declare device dependencies (v4l2codecs: `/dev/media*`; video4linux2: `/dev/video*`).
   GStreamer scans those on the unit at every boot, with its devices, so the decoder can never be
   hidden by a container-made entry; the build stops if v4l2codecs is not seen with its
   dependency or the registry names it. All plugin files get the image's fixed time first
   (mksquashfs `-all-time`); `check` proves a start with the registry scans exactly those two.
   A corrupt, truncated or stale registry costs a rescan (GStreamer's own size/mtime check),
   never a wrong answer. Nothing is written to flash; the registry is bound to the image by
   construction. Considered and not done: a unit-made registry kept in p2000-state (171 KB of
   the ~244 KiB free; a build id binding; one more file in `NAND_STATE_COPY`); with all files at
   one fixed time, size+mtime would not tell two builds apart.
2. LIVI: core logs when the host connected and how long each receiver/audio answer took, with the
   host's state when asked; the host logs up, GStreamer initialised (registry reused / updated /
   rebuilt, plugin count, hardware H.264 decoder present), connected, each screen answer.
3. LIVI: OP_PREPARE (0xf0) at the CarPlay control connection: the host loads the plugins of the
   first streams once (no element, no streaming device), after Bluetooth is up and ~1.7 s before
   the screen SETUP [car run5]. `LIVI_GST_PREPARE=0` turns it off.

Not changed: candidate (d), `ANSWER_TIMEOUT`. [car rc1] the phone accepted a 4.24 s SETUP answer
(it tore down at 36.2 s only after `dataPort=0`), so a longer wait while the host is still
starting (say 8 s, only when it has not connected yet) looks harmless up to at least 4.2 s;
beyond that the phone's RTSP timeout is unknown. Proposal only.

## What to look for on the car

`output.log`: `GStreamer initialised in N s ... registry updated ... hardware H.264: v4l2slh264dec`
(updated = the two device plugins scanned; `rebuilt` or `NO hardware H.264 decoder` is a fault).
`livi-core.log`: `media host connected, N s after its start` (expect well before 20 s) and
`media host answered the screen receiver in N ms ... (host connected when asked)`.

## Follow-up 2026-12-19: why GStreamer still takes ~1.8 s with the image registry

Car logs (speedtest7, 8, 9: 1.50 to 2.4 s in 12 starts) all read "registry updated ... (162266 ->
171097 B)". 162266 B is exactly the registry in the image, all 38 other plugins are accepted
(no rescan); the 8.8 KB added are the two plugins left out on purpose (v4l2codecs,
video4linux2), scanned on the unit at every boot and kept in the RAM overlay. So the registry is
not stale: the 1.8 s is the cost of the design above, in the host's start, before the first
CarPlay picture. Part of it (libgstvideo, libgudev, libv4l2, libgstcodecs) is read for the
decoder pipeline anyway.

A registry made on the unit (`GST_REGISTRY=<file>`, copied read-only from /root/.cache after a boot:
the 171097 B file) names the two plugins with their real features and was accepted without a
rewrite on the car (carplay-startup.md). It records each plugin file's size and
time, and the time is the image's fixed time, which the release build takes from the commit
time (SOURCE_DATE_EPOCH). So the file is valid only for a root with the same plugin sizes AND
the same file time: checked 2026-12-19 on the speedtest11 file (all 39 plugins record
1797646115, the time of the commit that image was built at); with that time a start in the
root's own GStreamer rescans only the two device plugins, with the next commit's time it
rescans every plugin (checkunit refuses it), which on the unit would cost more than no
registry. build.sh therefore reads the recorded time out of the file (gst-registry-mtime.py)
and builds the NAND root with `mksquashfs -all-time` set to it (a later commit's files then
carry the older time; nothing else uses it), and runs `gst-registry.sh checkunit` on the result:
a start in the build container may rescan only the two device plugins, so a file that does not
match the root (another plugin size, or any plugin changed) stops the build. The file is kept
outside the repository (`*.bin` is ignored; the release build takes `GST_REGISTRY=<file>`), is
made by the image just before, and must be made again whenever a plugin file changes (a new
Debian snapshot, a GStreamer or FFmpeg change). Not measured: the
gain on the car (needs the owner to copy the file off the unit and a flash).
