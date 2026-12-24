# OpenP2000 for the Porsche PCM 3.0

**A fork of [OpenP2000](https://github.com/gozmanyoni/OpenP2000), an open source alternative
operating system for P2000 MMI head units, for a P2000 in a Porsche PCM 3.0.**

P2000 units are aftermarket CarPlay and Android Auto boxes that plug into a car's original screen
and controls. OpenP2000 by Yoni Gozman replaces the unit's Linux system with a Linux 6.12 kernel, a
small Debian-based root file system and a new user interface. It is made for the BMW CIC: a wide
1280x480 screen and the iDrive knob. The PCM 3.0 has a 400x240 touchscreen, so this fork changes the
screen, the input and the interface. It is based on OpenP2000 0.8.0-alpha.

> [!IMPORTANT]
> **This fork runs on one unit, since 2026-12-24 with OpenP2000 0.8.0.** Picture, touch, the reverse
> camera and wireless Android Auto with sound work there. CarPlay worked with the version before and
> has not been tried again yet. The unit froze once, right after the first start; after a power-off it
> started normally. The cause is not known.

| Home | Connections | CarPlay |
| --- | --- | --- |
| <img src="pcm30/images/home.png" width="270" alt="Home screen with a car, and a bar at the bottom: Android Auto, CarPlay, Media and Settings"> | <img src="pcm30/images/phones.png" width="270" alt="List of paired phones with buttons to forget or open each one"> | <img src="pcm30/images/carplay.png" width="270" alt="CarPlay page, no phone connected"> |

| Media | Settings | Equalizer |
| --- | --- | --- |
| <img src="pcm30/images/media.png" width="270" alt="Media player with album art, title, artist and controls"> | <img src="pcm30/images/settings.png" width="270" alt="Settings list: Connections, Android Auto and Apple CarPlay, Car, Media, Audio"> | <img src="pcm30/images/equalizer.png" width="270" alt="16-band equalizer"> |

| Media sources | USB drive | Phone settings |
| --- | --- | --- |
| <img src="pcm30/images/sources.png" width="270" alt="Media sources: phone, DAB+ radio, USB drives, AirPlay"> | <img src="pcm30/images/usb.png" width="270" alt="Folders and songs of a USB drive"> | <img src="pcm30/images/phone-settings.png" width="270" alt="Settings for Android Auto and CarPlay: wireless on or off, auto connect, appearance, volume"> |

| Reverse view | Touch calibration | First start |
| --- | --- | --- |
| <img src="pcm30/images/reverse.png" width="270" alt="Reverse view with guide lines that follow the steering wheel"> | <img src="pcm30/images/touch-calibration.png" width="270" alt="Touch calibration, first of four crosses"> | <img src="pcm30/images/first-start.png" width="270" alt="Welcome page of the first start"> |

The pictures come from the interface's own test at 400x240, not from a car. Phone names, songs and
album art are test data. They show the interface as it is built from this repository. The car on
Home, the icons and the font can be yours: see [Your own look](#your-own-look).

## What this fork changes

| | OpenP2000 (BMW CIC) | This fork (PCM 3.0) |
| --- | --- | --- |
| Screen | 1280x480 | 400x240, with a look of its own: a bar on Home, a slim top row on the pages, large rows |
| Input | iDrive knob and keys | touch, with a calibration at the first start; the PCM's knob and keys use the same codes |
| Phone picture | 1280x480 | 800x480, scaled down by the display controller; touches go to the phone |
| Android Auto | off | on, wireless and by cable |
| Reverse view | guide lines, parking sensors | guide lines only: the PCM 3.0's MCU firmware reads no parking sensors |
| Reverse camera | driver on, 848x480 | driver on, 400x240 |
| Sent to the MCU | ready message, BMW car settings | ready message and the reverse camera's settings at every start; equalizer and overall volume when they are changed |
| Driving side at first start | right-hand drive | left-hand drive |

How the PCM 3.0's MCU reports touch and buttons is described in
[docs/vendor-system/MCU.md](docs/vendor-system/MCU.md), and `kernel-boot/k612/tools/p2000-mcu-sim.py`
simulates it for tests.

## Status

| | Status |
| --- | --- |
| Picture, touch, calibration | Work on the unit |
| Reverse view and camera picture | Work on the unit with an NTSC camera; 720p cameras not tried |
| Wireless CarPlay | Worked on the unit, with sound, before 0.8.0; not tried since. Calls and Siri not checked yet |
| Android Auto, wireless | Works on the unit, with sound; dropped and came back by itself on one drive before 0.8.0; calls not checked yet |
| Android Auto by cable | Worked on the unit, with sound, before 0.8.0; not tried since |
| Music and video from a USB stick, DAB+ radio, AirPlay (new in OpenP2000 0.8.0) | Folders on a stick are listed on the unit. Video, radio and AirPlay only tested on a computer |
| Restart from the settings | Worked on the unit before 0.8.0; not tried since |
| Installing from a USB stick | Works on the unit with a USB 2.0 stick; a USB 3.2 stick was not picked up |
| Keeping settings across power cuts | Tested with simulated flash |
| New interface | On the unit. Tapping a choice in the settings did nothing there; fixed since, the fix is only tested on a computer |
| Overall volume, camera format, CarPlay by cable only | Tested on a computer, not on the unit |
| Equalizer | Confirmed on upstream's car; not on this unit |

Upstream's status of everything else, tested on a BMW: [docs/STATUS.md](docs/STATUS.md).

> [!WARNING]
> **UNOFFICIAL EXPERIMENTAL SOFTWARE. INSTALL AND USE AT YOUR OWN RISK.**
>
> - Installing rewrites the kernel and root file system partitions of the unit's flash. It can erase
>   settings and pairings, stop functions the unit had, or leave the unit unable to start. Going back
>   needs the vendor's own update package for your car, which is not included here.
> - **P2000 only. Never install it on a P3000 (green case)**: different hardware, it would very likely
>   not start any more. This fork is for the PCM 3.0 only, not the PCM 3.1 (800x480) or another car.
> - Do not rely on the reverse view: the camera picture can be late, wrong or missing.
> - It comes as is, with no warranty and no promise of support. The full terms are in
>   [LICENSE](LICENSE), sections 15 to 17. Rights the law gives you that cannot be excluded are not
>   affected.
> - In the car, you are responsible: for driving safely, and for the road, radio and other rules where
>   you live.
>
> Read [docs/SAFETY.md](docs/SAFETY.md) and [docs/LEGAL.md](docs/LEGAL.md) first.

## Build

There are no ready-made images here, and upstream's releases are for the BMW CIC, not for a PCM 3.0.

```sh
sh release/build-release.sh
```

It needs Docker; the result is in `release/out/`. [docs/BUILDING.md](docs/BUILDING.md) has the details.

> [!NOTE]
> **This build stops at the kernel source at the moment** (step `k419-src`, seen on 2026-12-24): it
> fetches the chip maker's drivers from `yogihybo/linux-arkmicro`, and that repository is no longer on
> GitHub. The plan is to keep the few files it needs in this repository.

## Your own look

The start picture, the picture on Home, the icons, the font and its weights, the phone logos and the
picture of CarPlay's button back to the car can be replaced without changing any code:

1. Make the folder `pcm30/assets/`. Git ignores it, so your files stay on your computer.
2. Put in only what you want to change, under the names in
   [pcm30/README.md](pcm30/README.md#your-own-pictures-icons-and-font). For example `splash.png`
   (400x240) for the start picture, or the `.ttf` files of another font.
3. Build. Everything you did not replace stays as it is. The build stops if a file has a wrong name or
   size, and says which.

Do not publish an image that contains logos, fonts or pictures you have no right to pass on.

## This repository

| Page | What it covers |
| --- | --- |
| [pcm30/README.md](pcm30/README.md) | The PCM 3.0's values; your own pictures, icons and font; taking over upstream's changes |
| [patches-proposed/README.md](kernel-boot/k612/research/patches-proposed/README.md) | The changes to LIVI as patches; ours are 0501 and up |
| [docs/README.md](docs/README.md) | Index of all documentation |
| [docs/INSTALL.md](docs/INSTALL.md), [docs/RECOVERY.md](docs/RECOVERY.md) | Installing, and what to do when the unit does not start |
| [docs/HARDWARE.md](docs/HARDWARE.md) | What is inside the unit |

Apart from the MCU notes, the pages in `docs/` are upstream's. They describe the BMW version, and "I"
in them is Yoni Gozman. The screens in [docs/SCREENSHOTS.md](docs/SCREENSHOTS.md) are the BMW version's
too.

## Independent project

This fork is not affiliated with, sponsored by or endorsed by Porsche, BMW, Apple, Google, Mr12Volt (the
unit's maker), any other seller of the unit, ArkMicro, or the LIVI project. None of them supports it, so
do not ask them for help with a unit that runs it. Please do not report problems of this fork to upstream
either. The names only say what the software runs on and works with.

Porsche is a trademark of Dr. Ing. h.c. F. Porsche AG. BMW and iDrive are trademarks of BMW AG. Apple,
CarPlay, iPhone and Siri are trademarks of Apple Inc., registered in the U.S. and other countries and
regions. Android Auto is a trademark of Google LLC. Other names belong to their owners. This software is
not certified by any of them.

The project is free and non-commercial.

## Licence

OpenP2000 is free software under the GPL: GPL-3.0-or-later for the
project's own programs and documentation, GPL-2.0 for everything that is part of the Linux
kernel. The ported ArkMicro kernel drivers keep their original GPL notices.
Details in [LICENSING.md](LICENSING.md), the parts of an image and their
licences in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md), where to get the
corresponding source in [SOURCE.md](SOURCE.md), and the origin of every kernel
file in [kernel-boot/PROVENANCE.md](kernel-boot/PROVENANCE.md).

## Credits

- **OpenP2000 by Yoni Gozman** ([gozmanyoni/OpenP2000](https://github.com/gozmanyoni/OpenP2000)): the
  kernel port, the installer, the system image, the interface and the CarPlay work this fork builds on.
- **Based on LIVI by Lasse Heitgres (https://github.com/f-io/LIVI).** The
  OpenP2000 user interface, with LIVI's CarPlay and Android Auto stacks, is
  a fork of LIVI, used under GPL-3.0-or-later with LIVI's attribution term. The About screen on the unit carries the same
  line and LIVI's copyright notice.
- **ArkMicro's Linux 4.19 SDK for the ARK1668**, as published by Wh1terat in
  [`Wh1terat/linux-arkmicro`](https://github.com/Wh1terat/linux-arkmicro).
  It is the source of the chip maker's GPL drivers (display, NAND, USB,
  sound, timer, GPIO, Hantro decoder access) that OpenP2000 ported to Linux 6.12.
- **yogihybo's P305 project** (an independent open source project for the Limcet P305 unit, not affiliated with Limcet): the copy of that SDK at
  [`yogihybo/linux-arkmicro`](https://github.com/yogihybo/linux-arkmicro),
  which carries the same ArkMicro history plus that project's own
  changes and is the tree the build reads at a pinned commit, and the
  [P305 research notes](https://github.com/yogihybo/Limcet-P305-Box-Android-Auto-Carplay)
  on a sister unit with the same SoC and boot chain, which helped
  OpenP2000 understand the boot loaders, the NAND layout and the video decoder.
- The Linux kernel and its mainline drivers (`hantro`, `rtw88`, `musb`,
  `btrtl` and others), Debian, BusyBox, PipeWire, GStreamer, BlueZ, WebRTC
  audio processing, Dropbear and [Monocypher](kernel-boot/k612/ota/monocypher/README.md).
