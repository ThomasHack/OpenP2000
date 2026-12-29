# Vendor system research

These files describe the unit's original firmware, as examined on one unit. They
are kept as research for reference. They do not describe OpenP2000, which
contains no vendor software. The one exception is the MCU: OpenP2000 talks to
the same original MCU firmware, so the messages in `MCU.md` still apply.

The findings come from watching the unit and from static analysis of the
original software, so this is not clean-room work. Only what OpenP2000 needs to
work with the hardware is kept here. Notes on the original user interface and
on the inside of its programs were removed on 2026-12-29.

| File | Scope |
| --- | --- |
| [SYSTEM.md](SYSTEM.md) | Platform overview: SoC, memory, storage, startup, phone integration, original microphone processing. |
| [MCU.md](MCU.md) | Vehicle MCU: serial protocol, reverse gear, screen switching, key codes, touch, CAN messages and what is known about MOST. |
| [SETTINGS.md](SETTINGS.md) | Original settings that explain the hardware or the messages to the MCU. |
| [VEHICLE.md](VEHICLE.md) | The car settings sent to the MCU: IDs, choices and defaults. |
| [FIRMWARE.md](FIRMWARE.md) | Flash layout, UBI and UBIFS geometry, the vendor update package and what the vendor updater does. |
| [STARTUP_NOTES.md](STARTUP_NOTES.md) | What paced start-up and the wireless CarPlay connection on the original system; controller input findings. |
