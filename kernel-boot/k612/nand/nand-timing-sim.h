/* SPDX-License-Identifier: GPL-2.0-or-later */
/* Copyright (C) 2026 Yoni Gozman */
/*
 * Simulated hardware for nand-timing.c (nand-timing-test.sh only). Settings
 * come from the environment: SIM_CR (value at start), SIM_LIMIT (lowest
 * TRP+TREH that reads cleanly), SIM_FAULT (what happens below it: data, ecc,
 * flips, err, stuck), SIM_BASEFLIPS (corrected bits per page 0 read at any
 * timing), SIM_BLANK=1, SIM_STOCKBAD=1. At exit the simulator checks what it
 * saw and prints "sim: ..." lines; a broken rule exits 99.
 */
static uint32_t sim_cr, sim_fast_reads, sim_writes, sim_min = 30, sim_corr, sim_fail;
static uint64_t sim_ns;
static int sim_synced;

static int sim_env(const char *n, int d) { const char *s = getenv(n); return s ? (int)strtol(s, NULL, 0) : d; }
static uint32_t sim_t(void) { return (sim_cr >> 16 & 15) + (sim_cr >> 12 & 15); }

static void sim_rule(int ok, const char *what)
{
	if (!ok) {
		printf("sim: RULE BROKEN: %s\n", what);
		fflush(stdout);
		_exit(99);
	}
}

static void sim_end(void)
{
	printf("sim: end cr 0x%08x writes %u fast_reads %u min %u\n", sim_cr, sim_writes, sim_fast_reads, sim_min);
}

static int hw_open(const char *mtd, int need_write)
{
	(void)mtd; (void)need_write;
	sim_cr = sim_env("SIM_CR", CR_STOCK);
	atexit(sim_end);
	return 0;
}

static uint32_t cr_read(void) { return sim_cr; }

static void cr_write(uint32_t v)
{
	const char *f = getenv("SIM_FAULT");

	sim_writes++;
	sim_rule((v & ~CR_READ_MASK) == (CR_STOCK & ~CR_READ_MASK), "a write changed more than the read fields");
	if (v != CR_STOCK) {
		sim_rule(sim_cr == CR_STOCK, "switched from one test timing to another");
		sim_rule(sim_synced, "no stock-timing read directly before the switch");
		if (f && !strcmp(f, "stuck"))
			return;
	}
	sim_synced = 0;
	sim_cr = v;
}

static int flash_read(void *buf, uint32_t page, uint32_t count)
{
	const char *f = getenv("SIM_FAULT");
	int slow = sim_cr == CR_STOCK, bad = !slow && (int)sim_t() < sim_env("SIM_LIMIT", 0);
	unsigned char *b = buf;
	uint32_t i;

	for (i = 0; i < count * PAGE; i++)
		b[i] = sim_env("SIM_BLANK", 0) ? 0xff : (page * PAGE + i) * 2654435761u >> 24;
	sim_ns += count * (170000ull + 2144 * sim_t() * 8);
	if (page == 0)
		sim_corr += sim_env("SIM_BASEFLIPS", 0);
	if (slow) {
		sim_synced = count == 1;
		sim_fail += sim_env("SIM_STOCKBAD", 0);
		return 0;
	}
	sim_fast_reads += count;
	if (sim_t() < sim_min)
		sim_min = sim_t();
	if (bad && f) {
		if (!strcmp(f, "data"))
			b[count * PAGE - 1] ^= 1;
		else if (!strcmp(f, "ecc"))
			sim_fail++;
		else if (!strcmp(f, "flips"))
			sim_corr++;
		else if (!strcmp(f, "err"))
			return -1;
	}
	return 0;
}

static int flash_stats(struct stats *s) { s->corrected = sim_corr; s->failed = sim_fail; return 0; }
static uint64_t now_ns(void) { return sim_ns; }
static void rest(void) { sim_rule(sim_cr == CR_STOCK, "the system ran with a test timing in force"); }
