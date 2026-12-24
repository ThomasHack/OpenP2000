# ArkMicro's LCD controller driver (Linux 4.19)

Five files of ArkMicro's Linux 4.19 SDK for the ARK1668, unchanged. `../../inner.sh` checks them
against `SHA256SUMS`, copies them and applies the patches that make them the driver for Linux 6.12.
**Do not edit them here:** changes go into `../../patches/`.

They come from `yogihybo/linux-arkmicro` (the P305 project's copy of the SDK) at commit
`fee2b89efd2ad51269e32789dc004aad5cfc3eca`. The build fetched them from there until that repository
was no longer on GitHub (24 December 2026).

| File | Path in that tree |
| --- | --- |
| `ark1668_lcdfb.c`, `ark1668_lcdc_funcs.c`, `ark1668_lcdc.h`, `ark_lcdc_common.h` | `linux/drivers/video/fbdev/arkmicro/` |
| `ark1668_lcdc_regs.h` | `linux/include/linux/soc/arkmicro/` |

Licence: GPL-2.0, as part of that kernel tree. The two C files say "Licensed under GPLv2 or later", and
`ark1668_lcdfb.c` ends with `MODULE_AUTHOR("Sim")` and `MODULE_LICENSE("GPL v2")`; the headers have no
notice of their own. See [PROVENANCE.md](../../../PROVENANCE.md).
