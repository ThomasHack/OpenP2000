// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Yoni Gozman
/*
 * Host test of ark_nand_ro.c's read timing: the block between
 * ARK-RTIMING-BEGIN and ARK-RTIMING-END is extracted from the driver source
 * unchanged (read-timing-test.sh, install/inner.sh) and compiled here against
 * a simulated controller: NAND_CR, and ECC page reads whose outcome depends
 * on the read timing in force when they run.
 *
 *   read-timing-test     prints "ok ..."/"FAIL ...", then "N ok, M failed"; exit 1 on any failure
 *
 * The simulator enforces, on every call: a write to NAND_CR changes nothing
 * but bits 19:12, and only to the stock or the asked-for read fields; after
 * every call into the block NAND_CR holds the stock read fields again (the
 * fast timing is never left in force).
 */
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef uint8_t u8;
typedef uint32_t u32;
typedef uint32_t __le32;
#define __iomem
#define cpu_to_le32(x) ((u32)(x))
#define IS_ALIGNED(x, a) (((x) & ((a) - 1)) == 0)

static u32 sim_data_read(const void *reg);
#define readl(p) sim_data_read(p)

#include "rtiming-defs.inc"	/* ARK_PAGE_SIZE, ARK_OOB_SIZE, ARK_NAND_CR_STOCK from the driver */
#include "rtiming.inc"

#define PAGE_ALL (ARK_PAGE_SIZE + ARK_OOB_SIZE)
#define NPAGES 8192

static int fails, oks;

static void check(bool ok, const char *what)
{
	printf("%s %s\n", ok ? "ok" : "FAIL", what);
	if (ok)
		oks++;
	else
		fails++;
}

/* ---- the simulated controller ---- */
enum { F_NONE, F_DATA, F_OOB, F_UNCORR, F_FLIPS, F_TIMEOUT, F_ERR, F_FF, F_FF1 };

static u32 sim_cr;
static u32 sim_allowed_bits[2];		/* the read fields a write may set */
static unsigned int sim_writes, sim_rule_broken;
static unsigned int reads_fast, reads_stock, reads_oob_null;
static int fault_fast[NPAGES], fault_stock[NPAGES], base_flips[NPAGES];
static int fault_fast_all;
static bool blank[NPAGES], bad_block[NPAGES / 64];
static int log_page[256];
static bool log_fast[256];
static unsigned int nlog;

static bool sim_is_fast(void)
{
	return (sim_cr & ARK_CR_RD_MASK) != (ARK_NAND_CR_STOCK & ARK_CR_RD_MASK);
}

static void sim_reset(u32 cr, unsigned int trp, unsigned int treh)
{
	sim_cr = cr;
	sim_allowed_bits[0] = cr & ARK_CR_RD_MASK;
	sim_allowed_bits[1] = ARK_CR_RD(trp, treh);
	sim_writes = sim_rule_broken = 0;
	reads_fast = reads_stock = reads_oob_null = 0;
	memset(fault_fast, 0, sizeof(fault_fast));
	memset(fault_stock, 0, sizeof(fault_stock));
	memset(base_flips, 0, sizeof(base_flips));
	memset(blank, 0, sizeof(blank));
	memset(bad_block, 0, sizeof(bad_block));
	fault_fast_all = F_NONE;
	nlog = 0;
}

static u32 ark_rt_hw_cr_read(struct ark_rt *rt)
{
	(void)rt;
	return sim_cr;
}

static void ark_rt_hw_cr_write(struct ark_rt *rt, u32 v)
{
	u32 rd = v & ARK_CR_RD_MASK;

	(void)rt;
	sim_writes++;
	if ((v & ~ARK_CR_RD_MASK) != (sim_cr & ~ARK_CR_RD_MASK)) {
		printf("     sim: write 0x%08x changes fields outside 19:12 of 0x%08x\n", v, sim_cr);
		sim_rule_broken++;
	}
	if (rd != sim_allowed_bits[0] && rd != sim_allowed_bits[1]) {
		printf("     sim: write 0x%08x sets read fields that were not asked for\n", v);
		sim_rule_broken++;
	}
	sim_cr = v;
}

static void content(u8 *buf, int page, unsigned int len)
{
	unsigned int i;

	for (i = 0; i < len; i++)
		buf[i] = blank[page] ? 0xff : (u8)(((unsigned int)page * PAGE_ALL + i) * 2654435761u >> 24);
}

static int ark_rt_hw_read(struct ark_rt *rt, u8 *buf, u8 *oob, int page, struct ark_page_res *r)
{
	bool fast = sim_is_fast();
	int f = fast ? (fault_fast[page] ? fault_fast[page] : fault_fast_all) : fault_stock[page];
	u8 tmp[PAGE_ALL];

	(void)rt;
	memset(r, 0, sizeof(*r));
	if (fast)
		reads_fast++;
	else
		reads_stock++;
	if (!oob)
		reads_oob_null++;
	if (nlog < 256) {
		log_page[nlog] = page;
		log_fast[nlog++] = fast;
	}
	content(tmp, page, PAGE_ALL);
	memcpy(buf, tmp, ARK_PAGE_SIZE);
	if (oob)
		memcpy(oob, tmp + ARK_PAGE_SIZE, ARK_OOB_SIZE);
	if (blank[page]) {
		r->erased_steps = 2;
		r->dirty = true;
	}
	if (base_flips[page]) {
		r->bitflips = r->data_bits = r->max_bitflips = base_flips[page];
		r->dirty = true;
	}
	switch (f) {
	case F_DATA:	/* a misread the decoder does not see */
		buf[100] ^= 0x10;
		break;
	case F_OOB:	/* a misread in the unprotected OOB */
		if (oob)
			oob[5] ^= 0x01;
		break;
	case F_UNCORR:
		r->failed++;
		r->dirty = true;
		break;
	case F_FLIPS:
		r->bitflips += 2;
		r->data_bits += 2;
		r->max_bitflips += 2;
		r->dirty = true;
		break;
	case F_FF:	/* sampled too early: the page reads as erased */
		memset(buf, 0xff, ARK_PAGE_SIZE);
		r->erased_steps = 2;
		r->dirty = true;
		break;
	case F_FF1:	/* only its second step does */
		memset(buf + ARK_PAGE_SIZE / 2, 0xff, ARK_PAGE_SIZE / 2);
		r->erased_steps = 1;
		r->dirty = true;
		break;
	case F_TIMEOUT:
		r->timeout = true;
		return -ETIMEDOUT;
	case F_ERR:
		return -EIO;
	}
	return r->max_bitflips;
}

static bool ark_rt_hw_usable(struct ark_rt *rt, int page)
{
	(void)rt;
	return !bad_block[page / 64];
}

/* data register stream for ark_read_words */
static u32 data_next, data_reads;

static u32 sim_data_read(const void *reg)
{
	(void)reg;
	data_reads++;
	return data_next++ * 0x01010101u + 0x03020100u;
}

/* ---- helpers ---- */
static struct ark_rt rt;
static u8 a[PAGE_ALL], b[PAGE_ALL], want[PAGE_ALL] __attribute__((aligned(4)));

static bool at_rest(void)
{
	return (sim_cr & ARK_CR_RD_MASK) == sim_allowed_bits[0];
}

static void setup(u32 cr, unsigned int trp, unsigned int treh)
{
	memset(&rt, 0, sizeof(rt));
	sim_reset(cr, trp, treh);
	ark_rt_init(&rt, cr, trp, treh);
}

/* with the driver's own candidate list (inside the block) */
static void selfcheck(void)
{
	ark_rt_selfcheck(&rt, ark_rt_check_pages, sizeof(ark_rt_check_pages) / sizeof(int), a, b);
}

static bool page_ok(int page, const u8 *buf, bool with_oob)
{
	u8 tmp[PAGE_ALL];

	content(tmp, page, PAGE_ALL);
	return !memcmp(buf, tmp, with_oob ? PAGE_ALL : ARK_PAGE_SIZE);
}

static void enable_fast(void)
{
	setup(ARK_NAND_CR_STOCK, 5, 4);
	selfcheck();
}

static void test_parse(void)
{
	static const struct { const char *s; int ok; unsigned int trp, treh; } t[] = {
		{ "stock", 1, 15, 15 }, { "stock\n", 1, 15, 15 }, { "5,4", 1, 5, 4 }, { "5,4\n", 1, 5, 4 },
		{ "4,3", 1, 4, 3 }, { "15,15", 1, 15, 15 }, { "12,12", 1, 12, 12 }, { "4,15", 1, 4, 15 },
		{ "3,3", 0, 0, 0 }, { "4,2", 0, 0, 0 }, { "2,1", 0, 0, 0 }, { "16,4", 0, 0, 0 },
		{ "5,16", 0, 0, 0 }, { "", 0, 0, 0 }, { "5", 0, 0, 0 }, { "5,", 0, 0, 0 }, { ",4", 0, 0, 0 },
		{ "a,b", 0, 0, 0 }, { "5,4,3", 0, 0, 0 }, { "5;4", 0, 0, 0 }, { " 5,4", 0, 0, 0 },
		{ "5,4\n\n", 0, 0, 0 }, { "0005,4", 0, 0, 0 }, { "-5,4", 0, 0, 0 }, { "stockx", 0, 0, 0 },
		{ "Stock", 0, 0, 0 }, { "4294967301,4", 0, 0, 0 },
	};
	unsigned int i, trp, treh;
	char what[80];

	for (i = 0; i < sizeof(t) / sizeof(t[0]); i++) {
		int ret;

		trp = treh = 99;
		ret = ark_rt_parse(t[i].s, &trp, &treh);
		snprintf(what, sizeof(what), "parse \"%s\" %s", t[i].s[0] == '\n' ? "\\n" : t[i].s,
			 t[i].ok ? "accepted" : "refused");
		for (char *c = what; *c; c++)
			if (*c == '\n')
				*c = '|';
		check(t[i].ok ? (ret == 0 && trp == t[i].trp && treh == t[i].treh) : (ret == -EINVAL && trp == 99),
		      what);
	}
}

static void test_enable(void)
{
	struct ark_page_res r;
	bool fell, order = true;
	unsigned int i;
	u8 *page = a;
	int ret;

	enable_fast();
	check(rt.state == ARK_RT_FAST && rt.fast, "normal: self-check passes, fast timing on");
	check(rt.sc_compared == ARK_RT_CHECK_PAGES && !rt.sc_blank && !rt.sc_skipped, "normal: 4 pages compared");
	check(reads_stock == 4 && reads_fast == 4, "normal: self-check costs 4 stock + 4 fast page reads");
	for (i = 0; i + 1 < nlog; i += 2)
		order = order && !log_fast[i] && log_fast[i + 1] && log_page[i] == log_page[i + 1];
	check(order && nlog == 8, "normal: each page read at stock directly before it is read fast");
	check(log_page[0] == 832 && log_page[1] == 832 && log_page[2] == 64, "normal: candidates kernel/U-Boot alternating");
	check(rt.fast_bits == 0x00054000 && rt.stock_bits == 0x000ff000, "normal: fields 5,4 and stock 15,15");
	check(sim_writes == 8 && rt.cr_writes == 8, "normal: 8 NAND_CR writes (fast, stock per page)");
	check(at_rest() && sim_cr == ARK_NAND_CR_STOCK, "normal: NAND_CR back at 0x006fffff after the self-check");
	sim_writes = 0;
	reads_fast = reads_stock = 0;
	ret = ark_rt_read(&rt, page, NULL, 2000, &r, &fell);
	check(ret == 0 && !fell && page_ok(2000, page, false), "normal: ECC page read returns the data");
	check(reads_fast == 1 && reads_stock == 0, "normal: the read ran at the fast timing");
	check(sim_writes == 2 && at_rest(), "normal: fast during the read, stock right after");
	check(reads_oob_null == 1, "normal: no OOB asked, none passed down (second OOB read skipped)");
	ret = ark_rt_read(&rt, a, a + ARK_PAGE_SIZE, 2001, &r, &fell);
	check(ret == 0 && page_ok(2001, a, true), "normal: with OOB asked, data and OOB returned");
	check(rt.fast_pages == 2 && rt.fallbacks == 0, "normal: counters");
	check(!sim_rule_broken, "normal: no NAND_CR write touched other fields");
}

static void test_wrong_start(void)
{
	static const u32 vals[] = { 0x00643334, 0x00ffffff, 0x006fffff | (1u << 23), 0x006ffffe, 0 };
	struct ark_page_res r;
	bool fell, all = true;
	unsigned int i;

	for (i = 0; i < sizeof(vals) / sizeof(vals[0]); i++) {
		setup(vals[i], 5, 4);
		selfcheck();
		ark_rt_read(&rt, a, NULL, 2000, &r, &fell);
		ark_rt_read_stock(&rt, a, NULL, 2000, &r);
		/* (the simulator calls any read field other than 15,15 "fast": not used here) */
		all = all && rt.state == ARK_RT_CR_UNEXPECTED && !rt.fast && sim_writes == 0 && sim_cr == vals[i] &&
		      reads_fast + reads_stock == 2 && !rt.cr_writes && !rt.fast_pages;
	}
	check(all, "wrong start value (5 values, incl. a chip select bit): NAND_CR never written, self-check not run");
	setup(ARK_NAND_CR_STOCK, 15, 15);
	selfcheck();
	ark_rt_read(&rt, a, NULL, 2000, &r, &fell);
	check(rt.state == ARK_RT_STOCK && sim_writes == 0 && reads_stock == 1 && reads_fast == 0,
	      "read_timing=stock: NAND_CR never written, no self-check reads");
}

static void test_selfcheck_fail(void)
{
	struct ark_page_res r;
	bool fell;

	setup(ARK_NAND_CR_STOCK, 5, 4);
	fault_fast[64] = F_DATA;
	selfcheck();
	check(rt.state == ARK_RT_CHECK_FAILED && !rt.fast && rt.sc_page == 64 && rt.sc_compared == 1 &&
	      !strcmp(rt.sc_why, "different data"), "self-check: different data at fast -> stock, page named");
	check(at_rest() && reads_fast == 2, "self-check: stops at the first difference, NAND_CR at stock");
	sim_writes = reads_fast = 0;
	ark_rt_read(&rt, a, NULL, 64, &r, &fell);
	check(reads_fast == 0 && sim_writes == 0 && !fell && page_ok(64, a, false),
	      "self-check failed: later reads at stock, no NAND_CR write");

	setup(ARK_NAND_CR_STOCK, 5, 4);
	fault_fast[833] = F_FLIPS;
	selfcheck();
	check(rt.state == ARK_RT_CHECK_FAILED && rt.sc_page == 833 && !strcmp(rt.sc_why, "more corrected bits"),
	      "self-check: extra corrected bits at fast -> stock");

	setup(ARK_NAND_CR_STOCK, 5, 4);
	fault_fast[65] = F_OOB;
	selfcheck();
	check(rt.state == ARK_RT_CHECK_FAILED && rt.sc_page == 65 && !strcmp(rt.sc_why, "different data"),
	      "self-check: a difference in the OOB alone at fast -> stock");

	setup(ARK_NAND_CR_STOCK, 5, 4);
	base_flips[832] = 1;
	base_flips[64] = 2;
	selfcheck();
	check(rt.state == ARK_RT_FAST, "self-check: worn pages with the same corrected bits at both timings pass");

	setup(ARK_NAND_CR_STOCK, 5, 4);
	fault_fast[832] = F_UNCORR;
	selfcheck();
	check(rt.state == ARK_RT_CHECK_FAILED && !strcmp(rt.sc_why, "uncorrectable step"),
	      "self-check: uncorrectable at fast -> stock");

	setup(ARK_NAND_CR_STOCK, 5, 4);
	fault_fast[65] = F_TIMEOUT;
	selfcheck();
	check(rt.state == ARK_RT_CHECK_FAILED && rt.sc_page == 65 && !strcmp(rt.sc_why, "read error or timeout"),
	      "self-check: decoder timeout at fast -> stock");

	setup(ARK_NAND_CR_STOCK, 5, 4);
	fault_fast[832] = F_ERR;
	selfcheck();
	check(rt.state == ARK_RT_CHECK_FAILED, "self-check: read error at fast -> stock");
	check(!sim_rule_broken && at_rest(), "self-check failures: no write touched other fields, NAND_CR at stock");
}

static void test_blank(void)
{
	int p;

	setup(ARK_NAND_CR_STOCK, 5, 4);
	for (p = 832; p < 836; p++)
		blank[p] = true;
	selfcheck();
	check(rt.state == ARK_RT_FAST && rt.sc_blank == 4 && rt.sc_compared == 4,
	      "blank: 4 blank kernel pages skipped, U-Boot pages compared, fast on");
	check(reads_fast == 4, "blank: blank pages are never read fast");

	setup(ARK_NAND_CR_STOCK, 5, 4);
	for (p = 0; p < NPAGES; p++)
		blank[p] = true;
	selfcheck();
	check(rt.state == ARK_RT_INCONCLUSIVE && !rt.fast && rt.sc_blank == 16 && reads_fast == 0 &&
	      reads_stock == 16 && sim_writes == 0, "blank: all candidates blank -> inconclusive, stock, no NAND_CR write");

	setup(ARK_NAND_CR_STOCK, 5, 4);
	bad_block[832 / 64] = true;
	selfcheck();
	check(rt.state == ARK_RT_FAST && rt.sc_skipped == 4 && reads_stock == 4,
	      "bad block: the kernel's first block is bad -> skipped unread, fast on with the next block and U-Boot");

	setup(ARK_NAND_CR_STOCK, 5, 4);
	fault_stock[832] = F_UNCORR;
	fault_stock[64] = F_TIMEOUT;
	selfcheck();
	check(rt.state == ARK_RT_FAST && rt.sc_skipped == 2 && reads_fast == 4,
	      "unreadable at stock: skipped (not a timing question), never read fast");

	setup(ARK_NAND_CR_STOCK, 5, 4);
	for (p = 0; p < NPAGES; p++)
		if (p != 832)
			blank[p] = true;
	selfcheck();
	check(rt.state == ARK_RT_INCONCLUSIVE && rt.sc_compared == 1, "one non-blank page only -> inconclusive, stock");
	check(!sim_rule_broken && at_rest(), "blank/bad: NAND_CR rules kept");
}

static void test_fallback(void)
{
	struct ark_page_res r;
	bool fell;
	unsigned int i, w;
	int ret;

	enable_fast();
	fault_fast[2000] = F_UNCORR;
	reads_fast = reads_stock = 0;
	ret = ark_rt_read(&rt, a, NULL, 2000, &r, &fell);
	check(fell && ret == 0 && r.failed == 0 && !r.timeout && page_ok(2000, a, false),
	      "run time: uncorrectable at fast, clean at stock -> the stock result is returned");
	check(reads_fast == 1 && reads_stock == 1 && log_page[nlog - 1] == 2000 && !log_fast[nlog - 1],
	      "run time: the same page read again at stock");
	check(rt.state == ARK_RT_FELL_BACK && !rt.fast && rt.fallbacks == 1 && rt.fallback_page == 2000 &&
	      rt.fallback_failed == 1, "run time: fallback recorded with its page");
	check(at_rest(), "run time: NAND_CR at stock after the fallback");

	/* permanent */
	w = sim_writes;
	reads_fast = 0;
	fault_fast[2000] = F_NONE;
	for (i = 0; i < 100; i++)
		ark_rt_read(&rt, a, NULL, 2100 + i, &r, &fell);
	selfcheck();
	ark_rt_read(&rt, a, NULL, 2000, &r, &fell);
	check(reads_fast == 0 && sim_writes == w && rt.fallbacks == 1 && rt.state == ARK_RT_FELL_BACK && !fell,
	      "fallback is permanent: 101 more reads at stock, no NAND_CR write, the self-check cannot re-enable");

	enable_fast();
	fault_fast[2001] = F_UNCORR;
	fault_stock[2001] = F_UNCORR;
	ret = ark_rt_read(&rt, a, NULL, 2001, &r, &fell);
	check(fell && ret == 0 && r.failed == 1 && rt.fallback_failed == 1,
	      "uncorrectable at both timings: the stock read's uncorrectable step is returned (counted once)");

	enable_fast();
	fault_fast[2002] = F_TIMEOUT;
	ret = ark_rt_read(&rt, a, NULL, 2002, &r, &fell);
	check(fell && ret == 0 && !r.timeout && rt.fallback_ret == -ETIMEDOUT && page_ok(2002, a, false),
	      "decoder timeout at fast: fallback, the stock result returned without the timeout");

	enable_fast();
	fault_fast[2003] = F_TIMEOUT;
	fault_stock[2003] = F_TIMEOUT;
	ret = ark_rt_read(&rt, a, NULL, 2003, &r, &fell);
	check(fell && ret == -ETIMEDOUT && r.timeout, "timeout at both timings: the stock timeout is returned");

	enable_fast();
	fault_fast[2004] = F_ERR;
	ret = ark_rt_read(&rt, a, a + ARK_PAGE_SIZE, 2004, &r, &fell);
	check(fell && ret == 0 && page_ok(2004, a, true), "any read error at fast: fallback, data and OOB from stock");

	enable_fast();
	fault_fast[2005] = F_FLIPS;
	ret = ark_rt_read(&rt, a, NULL, 2005, &r, &fell);
	check(!fell && ret == 2 && rt.fast, "corrected bits alone at run time do not end the fast timing");

	enable_fast();
	fault_fast[2007] = F_FF;
	ret = ark_rt_read(&rt, a, NULL, 2007, &r, &fell);
	check(fell && ret == 0 && !r.erased_steps && rt.fallbacks == 1 && page_ok(2007, a, false),
	      "a written page that reads as erased at fast: fallback, the stock data returned");
	enable_fast();
	fault_fast[2008] = F_FF1;
	ret = ark_rt_read(&rt, a, NULL, 2008, &r, &fell);
	check(fell && ret == 0 && rt.fallback_page == 2008 && page_ok(2008, a, false),
	      "the same with one step of the two");
	enable_fast();
	blank[2009] = true;
	reads_fast = reads_stock = 0;
	ret = ark_rt_read(&rt, a, NULL, 2009, &r, &fell);
	check(!fell && ret == 0 && rt.fast && r.erased_steps == 2 && reads_fast == 1 && reads_stock == 1 &&
	      page_ok(2009, a, false), "a page that is erased: confirmed at stock, the fast timing stays on");

	enable_fast();
	fault_fast[2006] = F_DATA;
	ark_rt_read(&rt, a, NULL, 2006, &r, &fell);
	check(!fell && !page_ok(2006, a, false),
	      "limit: a misread the decoder does not flag is not caught at run time (the self-check's job)");
	check(!sim_rule_broken && at_rest(), "fallback: NAND_CR rules kept");
}

static void test_verify(void)
{
	struct ark_page_res r;
	bool fell;
	int ret;

	enable_fast();
	content(want, 7000, ARK_PAGE_SIZE);
	fault_fast_all = F_FLIPS;	/* at fast every page has two extra corrected bits */
	fault_fast[7000] = F_UNCORR;
	reads_fast = reads_stock = 0;
	sim_writes = 0;
	ret = ark_rt_read_stock(&rt, a, NULL, 7000, &r);
	check(ark_rt_verify_ok(ret, &r, a, want) && reads_fast == 0 && reads_stock == 1 && sim_writes == 0,
	      "write read-back with fast on and faults at fast: read at stock, verify passes, no NAND_CR write");
	check(rt.fast && rt.fallbacks == 0, "write read-back: does not touch the fast timing or the fallback");
	want[5] ^= 1;
	ret = ark_rt_read_stock(&rt, a, NULL, 7000, &r);
	check(!ark_rt_verify_ok(ret, &r, a, want), "write read-back: a real difference still fails the verify");
	want[5] ^= 1;
	base_flips[7000] = 2;
	ret = ark_rt_read_stock(&rt, a, NULL, 7000, &r);
	check(!ark_rt_verify_ok(ret, &r, a, want), "write read-back: two corrected bits at stock still fail it");
	base_flips[7000] = 1;
	ret = ark_rt_read_stock(&rt, a, NULL, 7000, &r);
	check(ark_rt_verify_ok(ret, &r, a, want), "write read-back: one corrected bit at stock passes");
	base_flips[7000] = 0;
	fault_stock[7000] = F_TIMEOUT;
	ret = ark_rt_read_stock(&rt, a, NULL, 7000, &r);
	check(!ark_rt_verify_ok(ret, &r, a, want), "write read-back: a timeout at stock fails it");
	fault_stock[7000] = F_NONE;

	/* NAND_CR somehow at the fast timing: the read-back forces stock first */
	sim_cr = (sim_cr & ~ARK_CR_RD_MASK) | rt.fast_bits;
	reads_fast = 0;
	ret = ark_rt_read_stock(&rt, a, NULL, 7000, &r);
	check(ark_rt_verify_ok(ret, &r, a, want) && reads_fast == 0 && at_rest(),
	      "write read-back: forces the stock timing if the fast one were left in force");

	/* fallback during a write sequence: fast read fails, then the read-back */
	fault_fast_all = F_NONE;
	fault_fast[7001] = F_UNCORR;
	ark_rt_read(&rt, a, NULL, 7001, &r, &fell);
	ret = ark_rt_read_stock(&rt, a, NULL, 7000, &r);
	check(fell && rt.fallbacks == 1 && ark_rt_verify_ok(ret, &r, a, want),
	      "fallback during writing: the read-back after it is at stock and passes");
	check(!sim_rule_broken, "verify: NAND_CR rules kept");
}

static void test_other_fields(void)
{
	struct ark_page_res r;
	bool fell;

	enable_fast();
	sim_cr |= 1u << 23;	/* a chip select bit set by someone between reads */
	sim_rule_broken = 0;
	ark_rt_read(&rt, a, NULL, 2000, &r, &fell);
	check(!sim_rule_broken && (sim_cr & (1u << 23)) && at_rest(),
	      "other fields: a chip select bit set between reads survives the timing writes");
	sim_cr = (sim_cr & ~((1u << 23) | 0xfffu)) | 0x00000123;	/* write fields changed */
	ark_rt_read(&rt, a, NULL, 2001, &r, &fell);
	check(!sim_rule_broken && (sim_cr & 0xfff) == 0x123, "other fields: changed write fields survive too");
}

static void test_words(void)
{
	static u8 al[2112] __attribute__((aligned(8)));
	static u8 un[2120] __attribute__((aligned(8)));
	static const int lens[] = { 2048, 1024, 64, 13, 16, 3, 1, 0 };
	unsigned int i;
	int k, j;
	bool ok = true, count = true;

	for (k = 0; k < (int)(sizeof(lens) / sizeof(lens[0])); k++) {
		for (j = 1; j < 4; j++) {
			memset(al, 0xaa, sizeof(al));
			memset(un, 0xaa, sizeof(un));
			data_next = 0;
			data_reads = 0;
			ark_read_words(0, al, lens[k]);
			count = count && data_reads == (unsigned int)(lens[k] + 3) / 4;
			data_next = 0;
			ark_read_words(0, un + j, lens[k]);
			ok = ok && !memcmp(al, un + j, lens[k]) && un[j + lens[k]] == 0xaa && al[lens[k]] == 0xaa &&
			     un[j - 1] == 0xaa;
		}
	}
	data_next = 0;
	ark_read_words(0, al, 16);
	for (i = 0; i < 16; i++)
		ok = ok && al[i] == (u8)(i % 4 + i / 4);	/* little-endian: word n = n*0x01010101 + 0x03020100 */
	check(ok, "read words: aligned (word stores) and unaligned (byte stores) give the same bytes, no overrun");
	check(count, "read words: one register read per word, one more for a partial word");
}

int main(void)
{
	test_parse();
	test_enable();
	test_wrong_start();
	test_selfcheck_fail();
	test_blank();
	test_fallback();
	test_verify();
	test_other_fields();
	test_words();
	printf("%d ok, %d failed\n", oks, fails);
	return fails ? 1 : 0;
}
