# Masking in the files init writes to the stick (2026-12-18)

Offline only. Two real records from the 2026-12-18 speed test (kmsg.log and
snap-quiet.txt present in one of them) were checked for identifiers that the
dump's masking (`install/diag.sh`, `diag_mask`) did not catch. Counts only; no
value is kept here.

## Found, by file (before the change)

| file | what | count |
|---|---|---|
| `kmsg.log` | SSH key fingerprint, network name (`carplay_` and four hex digits), IPv4 | 1, 1, 2 |
| `snap-quiet.txt` | fingerprint, network name, MAC-like, IPv4, IPv6, `pi=` pairing id | 2, 1, 12, 7, 1, 1 |
| `livi-core.log` | `usb_transport_identifier` (the phone) | 2 per record |
| `bootlog.txt` | the same line | 1 |
| `summary.txt` | `pi=` pairing id | 1 |

Cause: init (`initramfs/init` with `install/init.patch`) wrote `kmsg.log`,
`coldboot.txt` and the `snap-*.txt` snapshots itself, outside the dump's filter.

Also found, same record: `pk=` (the accessory's public key, 64 hex digits) in the
process list of `snap-quiet.txt` (1) and `summary.txt` (1), and LIVI's
`pair-verify ... verified <uuid>` line in `livi-core.log` (1), which names the
phone's pairing. Both are now masked.

## Change

- `install/diag.sh`: `DIAG_ID_RE` gains `usb_transport_identifier`, `pi=`, `pk=`,
  `SerialNumber:` (the kernel's USB serial line; none in these records) and the
  `verified <uuid>` line. The key stays, the value becomes `<id>` (`<serial>`).
  `DIAG_ADDR_RE` and the drop rules are unchanged (a test keeps them equal to
  `openp2000-carplay`'s `mask()`).
- `install/init.patch`, `install/init-nand.patch`: init sources `diag.sh` near
  the top (both kernels; `inner.sh` and `verify.sh` list it for both) and sends
  `kmsg.log`, `coldboot.txt`, `snap-*.txt` through `diag_mask`. If `diag.sh` is
  missing nothing is written from those sources and the start goes on.

## Follow-up (same day)

- `DIAG_ID_RE` also masks `cid=<uuid>` (LIVI's connection id, key kept, boundary
  before `cid`) and `UUID <uuid>` (the UBIFS volume UUID in the kernel log lines).
- Checked a third record (run15) with the new filter: no UUID, MAC, IP,
  fingerprint or `carplay_` value left; remaining long hex is build data (the
  `wens` cert hash, the kmod directory id) and the filter's own text in `ps`.

## Follow-up: UBI image sequence number

- The UBI attach line `ubiN: ... image sequence number: <N>` (kernel log files and
  `bootlog.txt`; one per attached volume device) is per unit and stable for the
  user-data and state volumes. `DIAG_ID_RE` now writes `image sequence number: <id>`.
- Other UBI lines in the record (erase counters, PEB counts, sizes) are wear and
  layout data, left as they are; the UBIFS volume UUID was already masked.

## Not changed, listed

- `diag_mask`'s `<addr>` rule also rewrites SCSI addresses (`sd 0:0:0:0:` becomes
  `sd <addr>`) and the start of IPv6 wildcard sockets in `netstat` (`:::34809`).
  Harmless for the analysis done so far; the rule is shared with `mask()`.
- The BlueZ `iap_client/<uuid>` path in bootlog lines: LIVI's fixed profile UUID
  constant (one value in the record), not an identifier.
- `kmsg.log`: the `wens` X.509 certificate hash and the root image's kernel id
  (hex) in the autostart log: build data, not identifiers.
- No phone name, Bluetooth name, DHCP host name or USB serial number was present
  in either record (the DHCP lease table was empty).
