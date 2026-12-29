# Original settings that matter for OpenP2000

This lists the settings of the unit's original firmware that explain its
hardware or its messages to the MCU. It does not describe OpenP2000, which
contains no vendor software.

The values come from the configuration files and programs of one unit (static
analysis) unless a row says **observed**. A setting being there does not prove
that the hardware for it is fitted.

## Product configuration

| Key | Value | Meaning |
| --- | --- | --- |
| `ProductId` | `Box-P260` | Product identity. |
| `ProductType` | 2 | A "box" product; byte 5 of the ready message 13/59 follows from it. |
| `McuType` | 16 | The kind of MCU link, see [MCU.md](MCU.md). |
| `CanType` | 0 | No separate CAN adapter on the Linux side. |
| `SoundType` | 0 in the package, 5 on the tested unit (observed) | 5: sound settings go to the MCU, which controls the DSP. |
| `BlueToothType` | 5 | Selects the Bluetooth module. |
| `RadioType` | 0 | No tuner on the Linux side. |
| `SettingItemTypes` | `0x83,0x8A,0x84,0x87,0x93,0x94` | The car settings sent to the MCU, see [VEHICLE.md](VEHICLE.md). |
| `CarSetDefValue` | `0x83=1`, `0x93=1`, `0x94=1` | Their defaults; the others default to 0. |

The unit's own settings are kept under `/data`, the packaged defaults under
`/msnprofile`.

## Reversing camera mode

The factory menu offers Auto, CVBS-PAL, CVBS-NTSC, AHD 720P 25 and 30 FPS, and
on some products AHD 1080P 25 and 30 FPS. The choice is stored as a list index
in the U-Boot environment variable `carback_camera_mode`, so Auto is 0.

## Audio

- **Capture** goes through ALSA `dsnoop`. The original settings have no
  microphone gain.
- **Echo delay** (`AECDelay`): 0 to 1500 ms in steps of 50, 150 if not set. It
  depends on the car's audio path and has to be measured there.
- **Equalizer**: 16 bands, computed by the MCU. The messages and limits are in
  the [equalizer note](../../kernel-boot/k612/research/dsp-eq/README.md).

## Display

The backlight is dimmed by a PWM of the SoC. The original firmware keeps
separate day and night levels, 100 and 30 by default.

## Actions with lasting effects

- **Factory reset** sets the U-Boot variable `factory_reset` and restarts; the
  start-up script then erases `/data`.
- **Boot logo** writes the bootlogo partition.
- **Phone link and factory settings** take effect after a restart.
