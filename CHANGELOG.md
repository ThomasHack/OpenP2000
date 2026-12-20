# Changelog

What changed in each OpenP2000 release. All releases are alpha, tested on one
unit (grey P2000, right-hand-drive BMW with CIC). **P2000 only: never install
on a P3000 (green case).** Read [docs/SAFETY.md](docs/SAFETY.md) first.

Status labels: *on the car* means confirmed on the car; *offline* means built
and tested, but not yet confirmed on the car.

To release, add bullets under "Unreleased" and run
`python3 release/bump-version.py patch|minor|major`; see
[docs/BUILDING.md](docs/BUILDING.md).

## Unreleased

Nothing yet.

## 0.6.0 (2026-12-20)

- Faster wireless CarPlay start: the phone's pairing check no longer waits 2 s or more for random numbers, and the kernel starts about 0.4 s sooner. *On the car (one logged start).*
- Faster first CarPlay picture: the media plugin list is made at build time, flash reads wait less, and the screen's start-up code is read in one piece. *Offline.*
- CarPlay recovers when the Bluetooth service starts late or restarts. *Offline.*
- The diagnostic dump records video smoothness and the time of the first picture. *Offline.*
- The diagnostic dump records CPU time and memory faults per process. *On the car.*

## 0.5.0 (2026-12-17)

- The pairing prompt shows over any page, so a new phone can pair from the screen. *On the car.*
- Switching SSH on no longer leaves the page stuck on "working". *On the car.*
- Faster start: the flash is read about twice as fast after a self-check, and the camera scan is off. Ready in about 21–22 s instead of about 30 s. *On the car (two cold starts).*
- Wireless CarPlay connects by itself after a cold start. *On the car.*
- Wi-Fi that stopped taking connections until a restart: the driver retries after USB errors, and a watchdog resets a deaf radio. *Offline.*
- Going back to stock worked once, with the vendor's full update package from a USB stick.

## 0.4.0 (2026-12-16)

- New Amber interface for the whole screen, made for the iDrive knob. *On the car.*
- Wired CarPlay over the unit's USB port. *On the car.*
- Driving side setting in Settings > CarPlay. *On the car.*
- OpenP2000 icon on CarPlay's button back to the car. *On the car.*
- Wi-Fi country setting in the web interface: 2.4 GHz by default; 5 GHz in Australia, New Zealand and the US. *Offline.*
- First-start setup on the screen. *Offline.*
- Clock from the iPhone in the top bar. *Offline.*
- Calls no longer stay delayed after a hiccup; quicker first Siri and navigation prompts. *Offline.*
- Known issue: a new phone cannot pair from the screen (fixed in 0.5.0).

## 0.3.0 (2026-12-12)

First public release.

- Linux 6.12 and the OpenP2000 system installed in the unit's flash. *On the car.*
- Wireless CarPlay with hardware H.264 decoding: music, Siri and calls. *On the car.*
- iDrive knob, keys and steering wheel buttons. *On the car.*
- Call echo cancellation. *On the car.*
- Reverse view with guide lines and parking sensors; the live camera picture is not confirmed. *On the car.*
- 16-band equalizer, on the screen and in a web interface. *On the car.*
- SSH access, off by default. *On the car.*
- Settings and the phone pairing kept across power-offs. *On the car.*
- Wi-Fi fixed to Australia (5 GHz, channel 36).
- Not working: Android Auto and wired CarPlay.

## Earlier releases (discontinued)

The earlier "P2000 Research" releases (up to 2026-11-19) modified the vendor's
firmware. They are discontinued and no longer part of this repository.
