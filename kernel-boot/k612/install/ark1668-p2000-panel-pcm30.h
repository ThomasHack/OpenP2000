/* SPDX-License-Identifier: GPL-2.0 */
/*
 * Panel values for a P2000 in a Porsche PCM 3.0 (400x240). OFFLINE ONLY: from
 * static analysis of the vendor's files, never run on a unit
 * (docs/vendor-system/MCU.md, "Panel profile").
 *
 * The porches and sync lengths follow the same mapping as the tested CIC panel:
 * the vendor's horizontal values and vertical sync length plus one, vertical
 * porches as they are. The vendor's sync polarities are 0/0.
 *
 * U-Boot sets the panel clock from the profile stored on the unit, so the
 * cold-boot step leaves it as found (mask 0). P2000_PANEL_CLOCK is nominal
 * and inferred (324 MHz / 10 / 2, about 61 Hz): nothing programs it.
 *
 * No splash picture exists in this size: OSD1 shows the boot console.
 */
#define P2000_PANEL		30
#define P2000_PANEL_CLOCK	16200000
#define P2000_PANEL_W		400
#define P2000_PANEL_H		240
#define P2000_PANEL_STRIDE	1600
#define P2000_PANEL_HFP		480
#define P2000_PANEL_HBP		92
#define P2000_PANEL_HSW		47
#define P2000_PANEL_VFP		2
#define P2000_PANEL_VBP		14
#define P2000_PANEL_VSW		4
#define P2000_PANEL_HSYNC	0
#define P2000_PANEL_VSYNC	0
#define P2000_PANEL_OSD1_ADDR	0x0b658000
#define P2000_PANEL_OSD_SIZE	0x000f0190
#define P2000_PANEL_CLK_MASK	0x00000000
#define P2000_PANEL_CLK_VALUE	0x00000000
