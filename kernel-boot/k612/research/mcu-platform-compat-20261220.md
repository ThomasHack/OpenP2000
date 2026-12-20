# MCU serial frames across vendor platforms (2026-12-20)

Status: offline static analysis of the vendor MCU update packages. Not run on
a unit; confirmed on the car for CIC only.

Method: decoded all 20 packages (CIC v1.5 to v3.8, CCC, NBT, MMI 2G and 3G,
NTG 3.0, 3.5, 4.5, PCM3x, XF) with `scripts/mcu_xor_decode.py`'s mask (PCM3x
and XF have a NUL-padded header, so the mask was applied directly), disassembled
the Thumb code and compared the functions that build the SoC UART frames.

| Frame | Result |
| --- | --- |
| 13/21 key event | One send site per package. Internal id to key code map identical in all 20 (8>1 9>2 6>3 7>4 a>c b>d c>5 d>6 e>7 f>8 10>9 11>a 12>b, 13 to 17 unchanged). Function body identical on MMI 2G/3G, CCC, CIC v3.7/3.8, NBT, PCM3x; NTG and XF differ only in compiler register and stack use. |
| 16/16 reverse | Identical on MMI 2G/3G, CCC, CIC v3.7/3.8, NBT, PCM3x; close on the rest. |
| 16/10 radar | Same 8-byte layout. Distance scaling constant differs: CIC 0xa8, NBT 0xb4, PCM 0x80, MMI 3G 0x8a, NTG 4.5 6. |
| 16/11 steering | Sign bit plus 6-bit magnitude on all but CIC v1.5 and v2.0. |
| 13/20 | Present on all; layout suggests position data, not decoded. |

Not examined: CAN-side meaning per car, 13/13 and the setting commands per
platform, resolution (not in the MCU).
