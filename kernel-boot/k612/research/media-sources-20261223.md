# Media sources beyond CarPlay: USB drive, DAB+, AirPlay

Date: 2026-12-23. Design and offline work. The test build 0.7.3-alpha.media1 ran on the car on 2026-12-24 and
works well by the owner's report; which of these parts were tried there is not recorded, and nothing
was measured. Released as 0.8.0.

## What LIVI has, and why the P2000 does not show it

The fork's base (LIVI `6f08c8c8`, 2026-12-09) already contains the media sources of LIVI
10.7/10.8. Read in the source of fork `openp2000/revcam1` (170c8972):

| Source | LIVI's code | State on the P2000 today |
| --- | --- | --- |
| USB drive, music | `livi-core/src/{library,local,queue}.rs`, `livi-audio/src/file.rs` (playbin3 to PCM) | Compiled in. Nothing mounts a drive where core looks (`/media/`, `/run/media/`, `/mnt/` in core's own root); the image has no MP3, FLAC, Vorbis or WAV elements; no UI |
| USB drive, video | the same, `livi-video-player/src/url_player.rs` on `PLANE_VIDEO` | Compiled in (`video-files`). The URL player does not know the `arkfb` sink, so it has no output |
| DAB+ | `livi-core/src/radio/`, `livi-dab`, `livi-raon`, `livi-rtlsdr` | Compiled in (`sdr`). Settings hidden, no UI, station list not kept |
| AirPlay 2 audio and mirroring | `livi-core/src/projection/airplay.rs`, `livi-cp/src/airplay*` | Compiled in, `airplayEnabled` false, setting hidden; no ALAC decoder in the image |

The P2000 UI is its own program (`livi-ui/examples/openp2000_simulator.rs`), so LIVI's source
picker, file browser and DAB page (`sources.slint`, `files.slint`, `dab.slint`) are not reached.

## Limits of this unit

- One Cortex-A5 core, about 174 MiB of RAM. Video: H.264 in hardware (Hantro G1) only.
  A file with another video codec must be refused with a message, never decoded in software.
- DAB+: a Raontech stick (USB 16c0:05dc, such as the wRadio C100) demodulates in the stick and
  hands over about 100 kbit/s. An RTL-SDR stick needs the whole OFDM/Viterbi chain in software
  at 2.048 MS/s; whether one Cortex-A5 can do that is to be measured, not assumed.
- One external USB port, shared with wired CarPlay and the diagnostic/installer stick.
- Kernel partition: 0x3E0000 bytes; root volume: 254 of 664 blocks free at 0.7.0.

## Contract between the parts

1. **Mounts.** The system mounts each USB partition read-only at `/media/usb/<LABEL>` inside
   core's root (label sanitised, made unique; `USB` without one) and removes it when the drive
   goes. FAT and exFAT. Core finds it by itself. A drive is never written to for media, and
   the installer/diagnostic stick's present behaviour stays.
2. **Core state** is the only interface to the UI: `library.volumes`, `files`, `dab`, `fm`,
   `nowPlaying`, `sessions`. The UI acts with the existing `Action`s.
3. **The video layer** (`/dev/fb4`) has one owner at a time: the phone's screen, AirPlay's
   screen or a file. Leaving the video page pauses the file and gives the layer back. CarPlay's
   picture must come back as before, and its start path may not get slower.
4. **Kept across a power-off:** `airplayEnabled` joins the kept settings (`settings/kept.rs`,
   `carplay-config.sh`); core's station list and resume point join the flash state.
5. **AirPlay is off by default.** Switched on in Settings; costs nothing while off.
6. **Start-up:** none of this may do work before the first CarPlay picture.
7. **Video and driving:** no handbrake or speed signal is confirmed on this unit, so video
   cannot be locked while driving. The first video after each start asks for a confirmation
   that the car is parked; the same goes for AirPlay's picture. Music is not affected.

## Result (offline, 2026-12-23)

- Fork patches 0126 to 0133 (`patches-proposed/`); system side: `usb-media-20261223.md`.
  Screens: `screens-openp2000/9-media/` (simulator).
- **RTL-SDR is out for DAB+.** Decoding synthetic IQ of one 96 kbit/s service took a measured
  249 M instructions per 0.192 s of radio, about 1.3 G instructions/s; estimated 280 to 380 %
  of the Cortex-A5, before AAC. The UI says "Stick too slow" for such a stick. FM through one
  was not measured and is hidden.
- **Video:** the real armv7 `livi-gst-host` under qemu-arm played 1280x480, 720p and 1080p
  H.264/AAC in time, with stand-ins for the decoder, the audio sink and `/dev/fb4`. HEVC, VP9,
  MPEG-4, high-10 and 2560x1440 were refused in about 0.6 s.
- **AirPlay:** switching it needs a restart of core; while off there is no listener.
- Left out: LIVI 01fd439c (vehicle state only for a phone that is offered it), because it
  changes the start of every CarPlay session.

To check on the unit first: CarPlay's start time against 0.7.1; a song, then CarPlay music;
a 1280x480 clip, then 720p and 1080p (scaler ioctls never used on the unit, decoder memory);
CarPlay's picture after a video; processor load of MP3, FLAC and ALAC; a drive's power draw;
CarPlay coming in front of AirPlay; wheel keys with a drive or the radio playing.
