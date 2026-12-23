# gst-registry-unit.dat: the unit-made GStreamer registry

`gst-registry-unit.dat` is the GStreamer plugin registry of the media host, written by a unit
that ran an OpenP2000 image (GStreamer's own binary registry format). It is generated data, not source: GStreamer made it by scanning the plugin files of the
image, with the hardware decoder present, and it holds plugin, element and caps names, versions,
the plugin files' paths, sizes and times, and the upstream authors' names as the plugins declare
them. It holds no unit identifier (checked with `strings` for network names, addresses and serial
numbers before it was committed). Its licence follows the plugins it describes (LGPL/GPL, see
`THIRD-PARTY-NOTICES.md`); the file carries no creative content of its own.

What it is for. The NAND root ships it as `/root/.cache/gstreamer-1.0/registry.armv8l.bin`. With
it, the media host and the device monitor skip the plugin scan at every boot, including the two
device plugins (`v4l2codecs`, `video4linux2`), which the registry made in the build cannot hold
because they register their features only where the decoder's device exists. That saves about
1 s of CPU on the one core at the start.

When it is valid. The registry records the size and modification time of every plugin file it
names. GStreamer rescans a plugin whose file differs, so a stale file never breaks anything, it
just costs the scan. It is valid for the exact media plugin files of the image it was made from:
the Debian snapshot of the root, the slim FFmpeg build (`libgstlibav.so`) and the trim list.

How the build uses it (`rootfs-nand/build.sh`, `GST_REGISTRY=auto`, the default of
`release/build-release.sh`):

1. The file is put into the root, every file of the root gets the file time the registry records
   (`gst-registry-mtime.py`), and `gst-registry.sh checkunit` proves in the root's own GStreamer
   that a start with the file rescans only the two device plugins.
2. If that check fails (a plugin file of another size or another time) the build prints a warning
   and falls back to the registry made in the build (`GST_REGISTRY=image`) with the normal
   SOURCE_DATE_EPOCH file times. BUILDINFO records which one was used and its SHA-256.
3. `GST_REGISTRY=<file>` uses another file and stops the build on a mismatch; `GST_REGISTRY=image`
   always makes the registry in the build.

After a trim that only removes plugins. The other plugins' records stay good, so nothing has to be
made on a unit: `gst-registry-drop.py REGISTRY OUT PLUGIN...` cuts the removed plugins' records out
and changes nothing else. The committed file is the unit's file (171,097 bytes, 39 plugins) without
`soup`, `adaptivedemux2`, `mpegtsdemux`, `waylandsink` and `kms`, which `trim-nand.list` removes
since 2026-12-21 (164,525 bytes, 34 plugins). In the slim root GStreamer lists the same features from
it as from a full scan, plus the hardware decoder, and rescans only the two device plugins (checked
under qemu, where there is no decoder; not run on a unit yet).

After a change that adds plugins, or changes ones that do not look at the machine.
`gst-registry-graft.py UNIT IMAGE OUT PLUGIN...` takes the named plugins' records from a registry made
in the build (`GST_REGISTRY=image`) and keeps the unit's for all others; it refuses device plugins and
anything new or resized that was not named. Done on 2026-12-23 for `ogg`, `vorbis`, `wavparse`, `aiff`,
`matroska`, `avi`, `apetag` (new) and `libav` (more audio decoders): 210,992 bytes, 41 plugins. The file
is therefore no longer unit-made in every record; the two device plugins' records are the unit's.
`libgstlibav.so` keeps its size and time whatever decoders its libraries have, so `checkunit` also
compares the listed features with a full scan.

How to refresh it. After a change of the Debian snapshot or GStreamer version the committed file no
longer matches and the build falls back. Flash the new image, let it
run a CarPlay session, take a diagnostic dump (the dump copies the registry as `gst-registry.bin`),
check that it names `v4l2slh264dec`, and replace this file with it. `release/gst-registry-input-test.sh`
and `rootfs-nand/gst-registry-mtime-test.sh` check the file's shape (they run in CI);
`rootfs-nand/gst-registry-select-test.sh` tests the choice and its fallback; the build checks the file
against the root. The next build's BUILDINFO must say "unit-made registry".
