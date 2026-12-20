# Flash census: what the start reads from NAND, and whether it reads it twice (2026-12-20)

Status: the flash marks and the page census described below were test tools of the speed test series. They are removed in the 0.6.0 release candidate (the dump keeps `flash-reads.txt` with the driver stats line and the re-read summary). The measurements in this note stay as the record; the census (`openp2000-pagecensus`) and marks (`fm_note`) exist only in Git history.

Question: speedtest14 read about 45 MB from flash before the first CarPlay picture, more than the
27-36 MB that all started programs and libraries add up to. Do blocks get read more than once?

The diagnostic dump (`p2000-diag/runN/` on the stick) now has three more answers:

| File | Content |
|---|---|
| `flash-marks.txt` | One line per milestone, then the step between marks. Fields: uptime, step, ubiblock sectors (512 B), ubiblock read ms, pgpgin KiB, pgmajfault, system ticks, iowait ticks, ticks of the reader kernel threads (kworker/u*, ubi*, mtd*, kswapd*). Steps: autostart-start, services-bt-up, carplay-start, core-running, livi-started, audio-up, autostart-done, first-picture (the media host's `picture-main` file), picture-plus-10s. |
| `page-census.txt` | `openp2000-pagecensus` on the root's squashfs (`/r/ro`): per file resident bytes, size, share, path, biggest first (4000 lines), totals, sums per first two path components. |
| `flash-reads.txt` | As before, plus a summary: MiB read from ubiblock, pgpgin, `pgsteal_*`, `pgscan_*`, `workingset_refault_file`, `Cached`, `Mapped`, `Active(file)`, `Inactive(file)`, and the tunables of squashfs, the ubiblock queue, the bdi read-ahead and the VM. |

## How to read them

- `workingset_refault_file` above 0 (and `pgsteal_*` above 0) means file pages were evicted and read
  again. With 0 and no reclaim, a second read of the same block comes from elsewhere: squashfs reads a
  64 KiB block for every page of it that is not cached (read-ahead of the block device, or a
  fragment/metadata block shared by many files), so compare `ubiblock` MiB with the census total
  (resident bytes of the page cache) and with `pgpgin`.
- The census total is what is cached now. ubiblock MiB minus census total (and minus the metadata
  cache, which is in `Buffers`/`Cached` but not in any file) is what was read and is no longer, or was
  read twice.
- Marks show which step does the reading: the step lines give MiB, driver ms and kernel-thread ticks
  between two marks.

## Cost

Each mark is a few shell reads (`/proc/uptime`, `diskstats`, `stat`, up to the first
`pgmajfault` line of `vmstat`, one `stat` per listed kernel thread); no program is started. The thread
list is made once (one pass over `/proc`, about 100 small reads) and again at livi-started. The picture
watcher is one background `sleep 0.5` loop that ends at the first picture (plus 10 s) or after 15
minutes. The census runs only at dump time, after `flash-reads.txt` was taken (walking the tree reads
inodes and directories from flash).

## Where the code is

- `install/p2000-autostart`, `rootfs/files/usr/local/sbin/openp2000-services` and
  `.../openp2000-carplay`: the same `fm_note` block (`install/flash-census-test.sh` checks that).
  None of them is embedded in the pinned kernel.
- `install/diag.sh`: `diag_flash_summary`, `diag_flashmarks`, `diag_census`.
- `tools/openp2000-pagecensus.c`: open + `mmap(PROT_NONE)` + `mincore`, no data is read; skips other
  devices and proc, sysfs, devtmpfs, tmpfs, ramfs, overlayfs, cgroup, FAT; opens read-only. Built
  static for armhf in `install/inner.sh`, shipped as `bin/openp2000-pagecensus` in the modules image
  (about 400 KB there), host-tested by `tools/pagecensus-test.sh`.
- Masking: every new file goes through `diag_put` (`diag_mask`: addresses, key=value secrets). The
  files hold system paths and counters only.
