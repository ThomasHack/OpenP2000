# Reading less from the flash before the first CarPlay picture (2026-12-20)

Offline only. Sources: the speedtest14 image (file sizes from its squashfs, ELF headers), runs 26 and 27
(flash-reads.txt, livi-core.log, output.log, boot-times.txt) and the fork at `openp2000/wave2` plus the
`w15/read-less` branch. Nothing here ran on the unit. Sizes are compressed bytes of whole files (zstd, 64 KiB
blocks); a start reads only some of each file, so a "load" column gives the blocks the dynamic loader must touch
(ELF headers, symbols, relocations, relro/data) at about 28 KiB compressed per block.

## Ranked map (processes started before the picture, run 26)

| # | file | MB | used by | verdict |
|---|---|---|---|---|
| 1 | openp2000-ui | 8.56 | UI, 4-8 s | needed (already link-ordered by `ui_order.py`) |
| 2 | livi-core | 4.90 | core, 9.6 s | needed; not link-ordered like the UI (lead) |
| 3 | livi-helperd | 2.91 | helper | needed |
| 4 | libopus | 2.81 | `opusdec` (Siri, calls) | needed; 52 blocks, 3 touched at load, the rest only if used |
| 5 | libcrypto + libssl | 1.56 + 0.36 | core only | **not needed**: pulled by `livi-cp` feature `url-video`, which the P2000 profile has off. Load touches 14 + 4 blocks, 0.5-1.0 MB |
| 6 | libX11 + libxcb | 0.67 + 0.04 | host, only via libpulsecommon | **not needed** (pulsesink only); 4 + 2 blocks |
| 7 | libc | 0.64 | 13 processes | needed (shared) |
| 8 | libgio | 0.61 | host, wireplumber | needed |
| 9 | livi-gst-host | 0.60 | media host | needed |
| 10 | bluetoothd | 0.55 | BlueZ | needed |
| 11 | libgstreamer | 0.51 | host | needed |
| 12 | libglib | 0.45 | 3 processes | needed |
| 13 | libsystemd | 0.41 | 6 processes | needed by others; shared |
| 14 | libasound | 0.35 | bluetoothd only (its `midi` plugin is switched off) | not used, no switch (distro build) |
| 15 | libsndfile, FLAC, mpg123, lame, vorbis, vorbisenc, libpulse, libpulsecommon | 0.20 0.14 0.16 0.12 0.08 0.07 0.10 0.17 | host, only via pulsesink | **not needed** with `pipewiresink`; 0.8 MB whole-file, 0.8-1.7 MB read incl. libX11 |

Other start-path items: PipeWire trio (libpipewire 0.31 shared by all three, `libspa-audioconvert` 0.43,
`libspa-alsa` 0.37, `libpipewire-module-protocol-pulse` 0.17; the daemon's `profiler` module 0.016 is off now),
host plugins (`libgstrtp` 0.24, `rtpmanager` 0.22, `libgstvideoparsersbad` 0.14 + `libgstcodecparsers` 0.34,
`libgstvideo4linux2` 0.13, `libgstlibav` 0.10 with libavcodec 0.29, libavutil 0.28, libavformat 0.09,
libavfilter 0.04: the plugin links the last two for elements the host never builds).
Whole-file start set: 35.7 MB in 419 files; 303 of them keep a tail in 25 fragments (about 1 MB of data).

libpulse is mapped by no other start-path process (pipewire-pulse speaks the protocol itself; core's `pactl`
volume follower is off: `huVolumeLinkSystem` false, no `pactl` in run 26). The host's microphone path
(`pulsesrc`, the uplink prewarm at 33-47 s) loads it again after the picture, so the pulsesink chain moves
past the picture rather than disappearing.

## Switches in this branch (all default to the old behaviour)

- `LIVI_AUDIO_SINK=pipewiresink-music` (fork `w15/read-less`): music and media streams use `pipewiresink`;
  Siri, calls and navigation prompts keep `pulsesink` and the preload loads it last, after the AAC decoder.
  `pipewiresink`: every stream. Anything else: unchanged. `pipewiresink` has no `buffer-time` or
  `latency-time`; its latency is the graph's (quantum 1024 = 21 ms here); `LIVI_AUDIO_PW_SINK_ARGS` adds
  properties (for example `stream-properties="props,node.latency=1440/48000"`); a low-latency stream keeps the
  `sync=` of `LIVI_AUDIO_REALTIME_SINK_ARGS`. The call delay bound and the rate servo of the low-latency streams read the sink's ring
  buffer, which `pipewiresink` does not have (they get no reading): use `-music`.
  Saves about 0.8-1.6 MB of reads and the 1.2-2.1 s (wall) `pulsesink` preload step before the picture.
- `OPENP2000_CORE_URL_VIDEO=0` for `platform/p2000/build.sh`: core built without `url-video` and so without
  OpenSSL (`cargo check` and the core tests, 467, pass with that feature set on the host; a cross build was not
  run). Saves about 0.5-1.0 MB.
- `module.profiler = false` in the daemon's lean conf: about 16 KiB, no risk.

## Not worth doing, with reasons

- `pgrep -f` for a stale helper: runs only when core is not root (`use_sudo`); on the unit core is root.
- `pactl subscribe`, `fc-list` (only non-Latin UI languages), the gvfs guard (script absent): not run.
- `avahi-browse` and `openp2000-keys` could start later but are 0.01 and 0.2-0.45 MB and visible (knob).
- Telemetry port 4000: `openp2000-keys --headlight-night` uses it.
- Link-time: `sdr` (DAB/FM/RTL-SDR, rustfft) and `mutter` (zbus) are code that is never executed, so demand
  paging never reads it; only code the loader touches (relocations, relro) counts. Keep `sdr` (DAB is planned).

## Squashfs ordering

Fragments: the start set touches 25 of 202 fragment blocks (about 14 KiB each compressed, 0.36 MB); 16 of
them also hold files outside the start set, so packing them cleanly would save about 0.1-0.2 MB. Data blocks
are per file and not shared, so there is no block slack except the 2 KiB page rounding of each request
(about 1 KiB x 2,552 requests = 2.5 MB if no two reads are adjacent; ordering merges only neighbours that are
read together). Expect 0.3-1 MB at most. The larger unknown is why 45 MB are read when the whole start set is
35.7 MB: read-around of neighbouring blocks, or re-reads. Confirm with a mincore census at dump time mapped to
blocks (bytes needed), the per-request histogram from `/sys/block/ubiblock0_0/stat` snapshots, and the same
counters after a boot with a `mksquashfs -sort` file; do the ordering only if the census shows adjacent reads.
