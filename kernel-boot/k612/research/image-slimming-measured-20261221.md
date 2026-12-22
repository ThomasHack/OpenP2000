# How slim the root image can get: measured (2026-12-21)

Follows the parked [plan](image-slimming-plan-20261220.md), whose sizes were estimates. Here the
trees were built from the released 0.6.0-alpha root (`rootfs.img` 2db81c62..., squashfs
c8e48f10...), packed with the image's own settings (zstd 19, 64 KiB blocks) and run through
`rootfs/check-inside.sh` under qemu. The practical version is now in the image build ([In the image
build](#in-the-image-build)). **The practical version ran on the car on 2026-12-22 (0.6.1-slim1, see below); the other
trees are offline only.** Labels: **[M]** measured, **[E]** estimate, **[I]** inference.

## Result

The root volume may use 664 blocks of 126,976 bytes (688 minus UBI's own 4 and 20 for bad blocks).
0.6.0 uses 629, so **35 blocks (4.4 MB) are free**, not the 56 blocks (7 MB) the plan counted [M].

| Tree | squashfs | Blocks | Free | Cut |
|---|--:|--:|--:|--:|
| 0.6.0-alpha as released | 79.8 MB | 629 | 35 | |
| **practical**: files removed, `busctl` replaced by a script | 50.5 MB | 398 | 266 | 37 % |
| practical + plain libopus + one kernel module tree | 47.2 MB | 372 | 292 | 41 % |
| **deep**: only what the product runs, BusyBox, plain libopus, one module tree | 38.0 MB | 299 | 365 | 52 % |
| deep + core, helper and key bridge built for size | 35.8 MB | 283 | 381 | 55 % |
| deep + UI and media host built for size too | 34.6 MB | 273 | 391 | 57 % |

All [M]. Two more steps are not in a built tree: lossless recompression of the UI artwork (0.76 MB,
[M] on the PNG files) and a libpulse without X11 and libsndfile (1.55 MB, [M] by deleting the
libraries; needs a rebuild). With both the limit is **about 32-33 MB [E]**, 40 % of today's image.

- **practical** keeps the diagnostic tools (bash, strace, btmon, gst-inspect, v4l2-ctl, i2c tools,
  pw-*), the camera path and USB file playback.
- **deep** drops them. As built it also loses USB file playback (`playbin3`, `qtdemux`, `id3demux`)
  and the camera's `jpegdec`/`v4l2src`; keeping those costs about 0.5 MB [E].

## In the image build

`rootfs-nand/trim-nand.list` has the practical version as nine groups with their reasons (package
tools, systemd, udev, web video, TLS tools, display, PipeWire extras, unused programs, unused data).
A root built from it with 0.6.0's own binaries, kernel modules and Debian snapshot (0.6.0-slim1) [M]:

| | 0.6.0-alpha | slim |
|---|--:|--:|
| squashfs | 79,785,984 bytes | 51,924,992 bytes |
| blocks of 664 | 629 | 409 |
| free | 35 (4.4 MB) | 255 (32.4 MB) |

It is 1.4 MB larger than the generated `practical.list` tree because small things were kept: everyday
shell tools, the PAM modules, glibc's old library names, GStreamer's plugin scanner (a registry that
does not match needs it) and PipeWire's profiler module. squashfs 593f032c..., `rootfs.img` b989522b...

Checks [M], all offline:

- Trim guards 0 failures (32 `allow-ref` lines, each with its reason), `check-ubi.py` 0 failed,
  `check-inside.sh` 0 failed. That script now expects the five elements and `udevadm` to be absent from
  the NAND root and present in the stick root, which passes too.
- A second build gives the same two hashes.
- Against the released root every kept file is identical except `ld.so.cache`, `p2000-root-nand` and
  the GStreamer registry; the only new file is `/usr/local/bin/busctl`.
- Release gates (`check-payload.py` with the 0.6.0 `zImage`), `check-wired.sh`, the simulated NAND
  (`nandsim-test.sh`) and the repository's tests pass.
- The real livi-core, livi-helperd and livi-gst-host start under qemu as in the 0.6.0 root; the media
  host reuses the registry without a rescan.

**On 0.6.1 (0.6.1-slim1, for the car run).** Built the same way from the released 0.6.1-alpha programs,
kernel modules and Debian packages on main at a9938e8: squashfs 51,986,432 bytes (faef259a...), 410 of
664 blocks, 254 free; `rootfs.img` 54,001,664 bytes (dfef3cdd...). The removal list did not change. It
differs from the released 0.6.1 root only in the 2,852 removed files, `busctl` and the same three
generated files. All checks above except the second build were repeated and pass, as do
`gst-registry-test.sh` (24 ok, on a copy without the stored registry, as that test needs) and
`make-stick.sh install-root` on a disk image [M].

**On the car (2026-12-22).** The owner installed 0.6.1-slim1 from a stick and reported that it worked. That is
the owner's overall report of one install; no log was read and no start-up time was measured. It ships as
0.7.0-alpha, which CI builds again from the commit.

What came up while putting it in:

- **The certificate bundle must stay.** livi-core has its own HTTPS client (fonts for Chinese menus,
  LIVI's update check, CD covers). Without `ca-certificates.crt` it fails with `builder error`; with only
  the bundle it fetches. `check-inside.sh` checks for the file.
- **The registry needs no run on the unit.** `gst-registry-drop.py` cuts the five removed plugins out of
  the committed unit-made file; see `rootfs-nand/gst-registry-unit.README.md`.
- LIVI looks for `systemctl` to decide who runs the access point. The launcher sets
  `LIVI_WIFI_AP_EXTERNAL=1`, which is asked first, so nothing changes; without it LIVI would now start
  its own.

## Checks of the measured trees [M]

| Tree | check-inside.sh | Failures |
|---|---|---|
| 0.6.0-alpha (control) | 0 failed | |
| practical, and practical + libopus | 6 failed | all intended: `souphttpsrc hlsdemux2 tsdemux waylandsink kmssink`, `udevadm` |
| deep, with only the check's own tools added | 27 failed | all intended: 19 GStreamer elements and 8 tools that deep leaves out |

Services, stream linking, the call echo canceller, the web page's test signal and the CarPlay
launcher pass in all of them. Every NEEDED library resolves. `trim-nand.py`'s name guard reports
optional libraries that are opened by name (for example the PipeWire tunnel modules named in
`libpipewire-module-protocol-pulse.so`): each has an `allow-ref` line in the real list.

## What the plan had wrong

- **systemd's library is in use.** Group B listed `libsystemd-shared` as never run. The car runs show
  `busctl` and 2.5 MB of that library in memory: `livi-core` calls `busctl` once per start for the
  Bluetooth address. Deleting it as planned would lose the address CarPlay's info carries.
  [busctl](../rootfs/files/usr/local/bin/busctl) is a script around `dbus-send` for that one call; against a mock
  `org.bluez` it gave core's parser the same address and the same failure as the real one [M].
  Removing systemd alone then saves 4.6 MB.
- **The HTTP/HLS question is settled.** 0.6.0 builds core without `url-video`, so nothing uses
  libsoup, GnuTLS, curl, Kerberos or LDAP. Removing them saves 6.0 MB (estimated 5.2).
- **Packing the copyright files saves 0.34 MB, not 1.0**, and stripping the modules 0.05 MB. Neither
  is worth doing, which also closes the licence question.
- **BusyBox `renice -n` adds to the priority instead of setting it.** With it WirePlumber ended at -1
  instead of 10. The deep tree keeps the original `renice`, `flock` (`-w`), `ps`, `grep` and `ip`.

## Where the bytes are

Of the deep tree, 17.6 MB of 38 (46 %) are the project's own Rust programs, so past this point the
Debian side matters little.

| Item | Saves | Note |
|---|--:|---|
| Plain libopus (no neural-network code) | 2.7 MB | 3.35 MB to 0.26 MB raw; same functions except `opus_custom_*`, which nothing kept uses |
| core, helper, key bridge with `opt-level=s` | 2.1 MB | 18.5 MB to 13.3 MB raw |
| UI with `opt-level=s` | 1.1 MB | not advised: it draws in software on a Cortex-A5 |
| `sha256sum` and friends without libcrypto (BusyBox) | 1.8 MB | libcrypto and libgmp are only there for coreutils and kmod |
| Filter-graph plugins and FFTW | 1.0 MB | no shipped configuration loads them |
| UI artwork, lossless | 0.76 MB | 4.01 MB to 3.25 MB, same pixels; 256 colours would save 2.2 MB (41-57 dB PSNR) |
| Second module tree (id e36655cd...) | 0.7 MB | belongs to the install kernel, not to the shipped `zImage` (5db66aa8...); check that no recovery path boots it [I] |

Larger blocks on the 0.6.0 tree: 128 KiB saves 2.0 MB, 256 KiB 4.4 MB; xz 7.7-10.6 MB. All make each
read or unpack dearer on the unit, so they stay out.

## Start-up

The plan expected no gain. Two items could give one, because their files are read almost whole at
every start (core and helper: 91-93 % in memory):

- core and helper built for size: about 2 MB less to read, about 0.35 s of flash time at the
  measured 355 us per 2 KiB page [E]. Slower code could cost more than that: only a car run tells.
- `busctl` replaced: 2.0 MB less (compressed size of the parts found in memory: `libsystemd-shared`,
  libcrypto, libseccomp), about 0.35 s of flash time [E]. `dbus-send` is already loaded by then.
  Whether that read falls before the first picture was not checked.

Removing files nothing opens changes no reads.

## Debian or Buildroot

The plan put Buildroot at 34-42 MB. Debian reaches 38.0 MB with four rebuilt or replaced parts, so
size is no longer a reason to move.

## Not covered

- Which files are "used" comes from two speedtest15 starts (50 s and 63 s: wireless CarPlay, music).
  Calls, Siri, wired CarPlay, first pairing, settings pages and OTA were covered by reading the
  scripts, configuration and LIVI's source, not by a run.
- The plain libopus passes the Opus round trip; its CPU cost against Debian's was not measured.
- root's login shell is `/bin/bash`, which deep removes.

## Suggested order

1. practical: in the build, 28 MB. Done: on the car 2026-12-22, released as 0.7.0-alpha.
2. Plain libopus, second module tree, lossless artwork: about 4 MB.
3. core and helper with `opt-level=s` as a start-up experiment, kept only if the start is not slower.
4. deep only if a feature needs the room: 1 and 2 leave about 280 free blocks.

## Files

[image-slimming/](image-slimming/): `reach.py` (makes the removal list for a tier from an unpacked
root), `used-on-car.txt` (files the car runs read), `practical.list` (its output for 0.6.0, in
`trim-nand.list` syntax).
