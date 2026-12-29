# Car settings sent to the MCU

The original firmware has a Car Setting page with six rows. Each is a one-byte
setting that Linux sends to the MCU as group 16 with the row's ID as the
command ([MCU.md](MCU.md)). OpenP2000 sends the same settings to the same MCU,
from `car-settings.conf`.

The six rows, their choices and defaults were seen with the original firmware
running in a simulator. The MCU's behaviour behind them comes from static
analysis. Only what [MCU.md](MCU.md) marks as observed was confirmed on the
car.

| Row | ID | Choices, index from 0 | Default | Purpose |
| --- | --- | --- | --- | --- |
| Reverse camera | `0x83` / 131 | `None`; `After loading Track`; `OE Camera`; `AfterMarket 360` | 1 | Which camera is used while reversing. "After loading Track" is the original's English label for an aftermarket camera. |
| Reverse condition | `0x8A` / 138 | `Parking Key`; `Reverse State`; `Gear Position` | 0 | What starts the reverse view: the parking sensor key, a reverse wire, or the gear on the CAN bus. |
| Front camera time out | `0x84` / 132 | `0S`, `5S`, `10S`, `15S`, `20S`, `25S`, `30S` | 0 | How long the front view stays. The value sent is in seconds (index × 5). |
| Dedicated right view | `0x87` / 135 | `Off`, `CAN Active`, `12V Active` | 0 | What starts the right view. |
| Reverse Guidelines | `0x93` / 147 | `Off`, `On` | 1 | Guide lines in the reverse view. They need the car's steering angle. |
| Reverse radar | `0x94` / 148 | `Off`, `On` | 1 | Parking sensor display. It needs the car's sensor data. |

## Other setting IDs

The original firmware knows these too but does not show them on this product.
That is no sign that this unit's MCU supports them.

| ID | Source label / function | Available choices or shape |
|---|---|---|
| `0x80` | Car type | Numeric modes 1–8; vehicle meanings are not encoded in the visible labels. |
| `0x81` | Display type | Numeric modes 1–8. |
| `0x82` | Sound type | Numeric modes 1–8. |
| `0x85` | Steering front view | 0–30 seconds in five-second steps; translated label is `Steering camera time out`. |
| `0x86` | Reversing front view | 0–30 seconds in five-second steps; translated label is `Front view after reversing`. |
| `0x88` | Front view after right view | 0–30 seconds in five-second steps. |
| `0x89` | Rear video format | CVBS / VGA. |
| `0x90` | Front view mirror | Off / Horizontal / Vertical / Horizontal and vertical. |
| `0x91` | Right view mirror | Off / Horizontal / Vertical / Horizontal and vertical. |
| `0x92` | Rear view mirror | Off / Horizontal / Vertical / Horizontal and vertical. |

Camera and radar switching with these settings, and what each value does on a
car other than the tested one, are not verified.
