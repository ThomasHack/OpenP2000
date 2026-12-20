# Roadmap

No dates and no promises. Roughly in order:

## Next

- Wired CarPlay (works since 2026-12-16): confirm calls over the cable, the
  fallback to wireless, and the kernel without debugging traces.
- Confirm on the car: per-unit Wi-Fi passphrase.
- Faster start-up: done in 0.6.0 (first picture about 22-24 s on the
  owner's unit, against about 30 s for the original); further gains are
  small, see the [start-up notes](../kernel-boot/k612/research/boot-wave3-20261218.md).
- Make the Wi-Fi access point come up reliably after every cold start.

## After that

- Boot logo: flash OpenP2000's own logo so the unit shows it from power-on.
- Over-the-air updates with signed packages, first run on a unit.
- A wider Wi-Fi channel (802.11ac, 80 MHz) and a Wi-Fi country setting that
  is not fixed at build time.
- Run the full recovery of the original system on a unit.
- Slim the root image (planned, not started): the NAND root uses 632 of 688
  blocks; about 7 MB are free, and DAB radio and AirPlay audio need room. A
  safe first round would free about 7 MB, later rounds up to about 35 MB.
  Parked behind the start-up work; see the
  [plan](../kernel-boot/k612/research/image-slimming-plan-20261220.md).
- A reproducible root build: Debian packages pinned to a snapshot, base
  images pinned by digest ([SOURCE.md](../SOURCE.md) lists the gaps).
- Publish the UI fork as a source repository, next to the patch series kept
  here.

## Later

- Other vehicle platforms, as testers come forward.
- Touch input.
- Android Auto.
- Explore CarPlay Ultra. The phone offers it when it connects to the unit,
  but OpenP2000 runs standard CarPlay today. The useful part on a
  single-screen unit would be car information such as speed and fuel, if
  CarPlay can show it there; climate control is possible in principle but
  low value. Not started.
- Idea only: a Buildroot-based root file system in place of the Debian-based
  one. The slimming plan
  recommends staying on Debian for now.
