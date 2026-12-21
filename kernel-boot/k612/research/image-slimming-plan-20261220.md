# Slimming the root image: a parked plan (2026-12-20)

**Plan only. Nothing here is built or tested. Parked by the owner on 2026-12-20; the current work is start-up performance.**
**Superseded where they differ by the [measurements of 2026-12-21](image-slimming-measured-20261221.md):** the free
space is 4.4 MB, `libsystemd-shared` is in use (`busctl`), and the HTTP/HLS stack is no longer needed.
Labels: **[M]** measured on a built image, **[E]** estimate (sizes of trimmed items are about +-15 %), **[I]** inference.
Nothing in this note was run on the car.

## Why

- The NAND root uses 632 of 688 flash blocks, so about 56 blocks (7 MB) are free [M].
- Future features need room: DAB radio and AirPlay audio (estimates below).
- This is for space, not for boot speed. The unit reads flash on demand, so what counts for
  start-up is the bytes and files touched, not the image size, and init is already custom
  (a BusyBox script, not systemd) [I]. Expect at most a small start-up gain, within the noise.

## What the image is (local test build, audited read-only on 2026-12-20)

- `rootfs.img` is 82,837,504 bytes (632 blocks of 131,072): a UBI volume holding a squashfs of
  79,912,960 bytes, zstd level 19, 64 KiB blocks [M]. (The stick root uses lz4; the NAND root uses zstd.)
- 6,237 inodes, 4,437 regular files, 963 ELF files, 213.4 MB uncompressed [M].
- Systemd is not init: `initramfs/init` is a BusyBox script that mounts the squashfs under an
  overlay and runs the Debian tree in a chroot. `dbus-daemon`, `bluetoothd`, `avahi-daemon`,
  `hostapd`, `pipewire` and `wireplumber` are started by `openp2000-services`. No repository
  script starts `udevd` or any `systemd-*` daemon [M, grep].
- Already trimmed by `rootfs-nand/trim-nand.list` and `rootfs/trim.sh`: Perl, apt and dpkg data,
  most gconv, the GTK stack, FFADO, libvpx, every GStreamer plugin outside a 37-name allow-list,
  libraries no kept ELF needs, fonts, icons, themes, Mesa/LLVM. The easy wins are taken; what is
  left is long tail.
- By directory (compressed, [E]): `usr/lib/arm-linux-gnueabihf` 36.5 MB, `opt/openp2000` 16.3 MB
  (the project's Rust binaries, 20 % of the image), `usr/bin` 11.4, `usr/lib` 6.9, `usr/share` 5.5,
  `usr/sbin` 2.4.
- Largest files: `openp2000-ui` 16.4 MB raw (8.1 compressed), `hwdb.bin` 13.5 MB raw (2.0),
  `livi-core` 11.3 raw (4.5), `livi-helperd` 6.5 raw (2.6), `libopus` 3.4 raw (2.7), `libcrypto` 3.3 raw (1.6) [M raw, E compressed].
- The Rust binaries and all userland libraries are stripped. Only the kernel modules under
  `usr/lib/p2000-kmod` carry symbols (about 0.7 MB compressed). `livi-core` already contains the
  DAB+ decoder crate [M].
- `usr/share/doc` is 5.4 MB raw (about 1.4 MB compressed), nearly all of it 427 copyright files [M].
- `libopus` is 3.35 MB because of about 3 MB of neural-network weights (Opus 1.5 DRED/PLC);
  CarPlay needs plain Opus only [M sections, I cause].
- The file-to-package mapping used Debian trixie `Contents-armhf`, because `dpkg/info` is not in the image.

## The three groups

How, for A and B: add `rm GLOB` or `keep-only` lines to `rootfs-nand/trim-nand.list` (a new
`long-tail` group). Its guards stop the build when a remaining ELF no longer resolves a NEEDED
library or names a deleted one, and `removed-files.txt` must be updated (`UPDATE_REMOVED=1`
after review). Offline checks for every item: the `trim-nand.py` guards,
`rootfs/check-inside.sh` (221 checks under qemu), `check-ubi.py`, `nandsim-test.sh`, the module
`SHA256SUMS`, and `dpkg-query -W` still working.

### Group A: safe offline, about 6.8 MB (52 blocks)

Nothing runs or loads these (NEEDED graph, literal-string search, repository grep). Result: image
about 73 MB, about 580 of 688 blocks used, about 108 spare.

| Item | Saving (MB) | Risk | How | How to check |
|---|--:|---|---|---|
| libsamplerate (only `alsaloop` uses it) | 1.28 | none | `rm` library and `alsaloop` | trim guards |
| libmysofa, HRTF data, sofa filter-graph plugin | 1.08 | none | `rm` plugin, library, `usr/share/libmysofa` | trim guards; no config names it |
| `usr/share/mime`, `update-mime-database` | 1.12 | low | `rm` | check-inside; GIO falls back to guessing |
| v4l/cec debug tools (`v4l2-compliance`, `cec-*`, `rds-ctl`, `v4l2-dbg`; keep `v4l2-ctl`) | 0.68 | none | `rm` | check-inside |
| fontconfig, freetype, libpng, gdk_pixbuf, `fc-*`, icon-cache tool | 0.66 | none | `rm` | trim guards (only those tools use them) |
| dpkg tools except `dpkg-query` | 0.43 | none | `rm` | `dpkg-query -W` |
| iproute2 extras (`devlink rdma tipc dcb genl arpd lnstat nstat ctstat rtacct`; keep `ip tc ss bridge`) | 0.36 | none | `rm` | check-inside |
| `iso-codes`, `usr/share/xml` | 0.32 | low | `rm` | only GStreamer tag language names; fails cleanly |
| apt keyrings, `etc/apt` | 0.22 | none | `rm` | apt is already gone |
| `localedef`, `usr/lib/locale` | 0.18 | low | `rm` | confirm autostart uses C or C.UTF-8 |
| zsh, bash-completion, gcc, polkit, drirc data | 0.17 | none | `rm` | |
| timidity config, openal HRTF data | 0.16 | none | `rm` | |
| ALSA test and MIDI tools, ucm2, topology (keep `aplay arecord amixer alsactl`) | 0.13 | none | `rm` | |
| non-copyright docs | 0.03 | none | `rm` | |
| **Group A total** | **about 6.8** | | about 100 `rm` lines | |

Two optional extras: packing the 427 copyright files into one `copyrights.tar.xz` (measured: 5.67 MB
becomes 0.35 MB; saves about 1.0 MB, 8 blocks; see the open decisions), and `strip --strip-unneeded`
on the kernel modules (about 0.2 MB). The strip needs the module `SHA256SUMS` rerun and a load test
on the unit, so it is not offline-only.

### Group B: needs one car boot, about 16.3 MB (124 blocks)

Low risk by analysis, but these are things the stack could load at run time. One car boot and the
usual CarPlay session test would prove them. Result after A and B: about 57 MB, about 456 blocks
used by block count (433 by size), 230 or more spare.

| Item | Saving (MB) | Risk | How | How to check |
|---|--:|---|---|---|
| HTTP/HLS stack: `libgstsoup`, `libgstadaptivedemux2`, libsoup, gnutls, curl, ldap, krb5, nghttp, p11-kit, libxml2, libproxy, GIO TLS module, CA certificates | 5.2 | medium | `rm`; owner decision first (livi-core's own OpenSSL stays) | CarPlay session with URL/HLS video on the car |
| systemd daemons and tools never run, plus libsystemd-shared once udev is gone | 4.7 | low | `rm`; keep `libsystemd.so.0` (dbus and bluez link it) | boot, services start |
| udev: `udevd`, `udevadm`, rules, `hwdb.bin` | 2.2 | low | `rm`; libudev and libgudev stay | v4l2 device discovery, CarPlay start |
| PipeWire modules never loaded (rtp, raop, roc, vban, avb, netjack, jack, tunnels, snapcast, zeroconf, portal, profiler, combine, simple, parametric, x11-bell) plus libroc, libjack, lilv/serd/sord, avb/test/lv2/ladspa SPA plugins | 1.25 | low | exact list; keep `protocol-pulse native adapter client-node rt metadata filter-chain echo-cancel spa-* link-factory access loopback fallback-sink` | audio, calls, echo cancel on the car |
| `strace`, `btmon`, `hcitool`, `hciconfig`, `sdptool`, `hcidump`, `gatttool` | 1.1 | low | `rm` (keeping `strace` and `btmon` leaves 0.8) | |
| unused PAM modules, libdb, sasldb | 0.83 | low | keep what `/etc/pam.d/*` names | login |
| `pw-*`, `spa-*`, `pa*` tools except `pw-cli`, `pw-dump`, `pactl` | 0.58 | low | `rm`; `openp2000-services` uses `pactl` | |
| libwebrtc-audio-processing, abseil, `libspa-aec-webrtc.so` | 0.36 | low | `rm`; the product AEC is `libspa-aec-p2000.so` | call echo cancel |
| GStreamer plugins `audiomixer audiomixmatrix audiotestsrc videotestsrc fbdevsink kms autodetect id3demux videofilter jpeg` | 0.15 | medium | allow-list edit; `videofilter` and `jpeg` serve the camera path | CarPlay session; needs a fresh registry (see below) |
| **Group B total** | **about 16.3** (about 11 without the HTTP/HLS stack) | | | |

### Group C: rebuilds or larger changes

Each needs its own build and a car test. Total about 10-13 MB (80-100 blocks), without xz and the
Rust profile. All three groups on Debian: about 45-47 MB, roughly 350-375 blocks, about 315-335 spare.

| Item | Saving (MB) | Risk | How | How to check |
|---|--:|---|---|---|
| libopus without the DNN weights | 2.4 | low-medium | build Opus with deep PLC, DRED, OSCE off, as `ffmpeg-slim` does for FFmpeg | media audio, Siri, calls |
| BusyBox instead of GNU coreutils, util-linux, procps, passwd, findutils, tar, iproute2, and libraries only they use | 6-8 | medium | review `ip`/`tc`/`ss` options in `openp2000-carplay` and services, `bluetoothctl`, dropbear login | full car cycle |
| PipeWire and libpulse rebuilt without X11, jack, lilv, roc, avb | 1.5-2.5 | medium | own build container, like the AEC plugin | audio on the car |
| libsndfile codec chain (needs the libpulse rebuild) | 0.8 | medium | | audio on the car |
| Rust size profile (opt-level s) on non-hot crates | 2-4 | high for start-up and video | not recommended unless the CPU is shown idle | start-up trace |
| zstd 19 to xz | about 10 | high for start-up | about 20 times slower to decompress (host measurement); earlier boot tests rejected other compressors | not recommended |

## Room for DAB and AirPlay [E, sizes only]

- **DAB**: the decoder is already in `livi-core`. Extra size depends on the tuner: 0.1-0.5 MB of
  control code for a serial or MCU-controlled tuner, about 0.1 MB for an RTL-SDR path, 1-2.5 MB for
  a welle-cli or dablin class stack (libfaad, fftw and an MP2 decoder are present or tiny). Range 0.5-3 MB, 4-24 blocks.
- **AirPlay audio** (shairport-sync class): binary 0.3-0.6 MB plus libconfig, libpopt, libplist,
  libsodium; AirPlay 2 adds `nqptp` and libgcrypt. Range 1-3 MB, 8-24 blocks. LIVI's own AirPlay
  server for CarPlay is a different, existing code path.
- Together 1.5-6 MB, up to about 46 blocks. Today (56 spare) only the low end fits. After
  Group A (about 108 spare) the high end fits. After A and B it fits easily.

## Debian or Buildroot

Kernel, initramfs, init, the Rust stack, slim FFmpeg, the AEC plugin, hostapd and dropbear are
already built by this repository. Only the userland root (about 40 of 80 MB) is Debian packages.

- **Size [E]**: a hand-built Buildroot root would be about 34-42 MB, against Debian after A, B
  and C at 45-47 MB: 8-12 MB (60-90 blocks) less. Against Debian today the gap is 38-46 MB.
- **RAM [E, not measured]**: the same daemons run either way; a few MB of the 173 MB.
- **Boot time [E]**: no lever. The unit reads on demand and init is already custom. A monolithic
  GStreamer would help only if reads fall, which the current plugin trim already approximates.
- **Work**: 3-6 weeks to a first booting image, about as long again to re-validate on the car. To
  redo: the Rust cross build (glibc keeps current artifacts; musl needs a new target and a re-test of every FFI crate and the
  Slint renderer), GStreamer 1.26 with `v4l2codecs`, PipeWire and WirePlumber plus the AEC plugin
  rebuilt against them, BlueZ (HFP, iAP2), avahi, the web interface; the unit-made GStreamer
  registry regenerated and re-pinned; everything confirmed on the car (wired CarPlay, Wi-Fi AP,
  Bluetooth, audio, microphone, start-up time) validated again; `packages.txt`, source lists and
  `THIRD-PARTY-NOTICES` generation changed. Security fixes become the project's own job.
  Alpine (musl) is a standing risk for GStreamer, PipeWire and the existing glibc artifacts. Yocto is the same work as Buildroot with a heavier toolchain.

**Recommendation: stay on Debian.** Do A (hours, 6.8 MB), then B with the owner's decision on the
HTTP/HLS stack (days, 16 MB), then the libopus rebuild and the BusyBox swap if more room is
wanted. That gives about 45-57 MB and 250-335 spare blocks, enough for DAB and AirPlay, without
touching a validated system.

**This would change if**: (1) after A, B and C the image is still above about 80 % of the 688
blocks, or a feature needs more than about 30 MB; (2) a trial build shows a start-up gain; (3)
reproducible minimal-CVE builds become a requirement, or a second board shares the recipe; (4)
Debian trixie's GStreamer, PipeWire or BlueZ blocks a feature. A cheap test first: build a
Buildroot root offline with the same package set and compare its size and its start-up read trace.

## Registry warning

Any change to GStreamer or PipeWire plugin files (Group B item 9, an allow-list edit, a rebuilt
libopus or libpulse) invalidates a unit-made GStreamer registry if one is shipped. A slimming round
needs a fresh registry from a unit, or the build-time one, before the car test.

## Not done

No build. No check of a trimmed tree (`check-inside.sh` and the `trim-nand.py` guards were not run
on one). No car test. No Buildroot build. Compressor speed on the unit's CPU was not measured.
Savings per item are estimates; the image totals are measured.

## Open decisions for the owner

1. **HTTP/HLS stack** (5.2 MB, Group B): removing it means LIVI's URL player (`playbin3`, CarPlay
   URL/HLS video) loses HTTP. Keep or drop?
2. **Packing the copyright files** into one archive (about 1.0 MB): the notices stay shipped but
   are no longer browsable in place. Whether that meets the licence wording is the owner's call.
   Not decided.
