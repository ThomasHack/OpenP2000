// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Yoni Gozman
/*
 * nand-timing: measure NAND page reads on the P2000 at shorter read timings.
 * Nothing is flashed and nothing is kept: the timing is in force only during
 * short bursts of reads, and a power cycle always brings back the old value.
 *
 *   nand-timing check   [options]   no register write: geometry, speed now
 *   nand-timing sweep   [options]   the same, then shorter timings step by step
 *   nand-timing restore             write the stock value back (after a kill)
 *   options: --mtd /dev/mtd5ro  --pages 512  --passes 4  --floor TRP,TREH (4,3)
 *
 * NAND_CR (0xec000000, word 0) is the only register touched. Only its read
 * fields change: RD_TRP [19:16] and RD_TREH [15:12] (names from the chip
 * maker's U-Boot header ark-nand.h). Stock is 15,15. The SDK's loader uses
 * 4,3 and its U-Boot 2,1 on the ARK1668; whether the controller clock is the
 * same on this unit is not known, hence the sweep from slow to fast.
 *
 * Flash is opened read-only, through the odd (read-only) MTD node.
 *
 * Why a burst is safe for the rest of the system: one CPU, PREEMPT_NONE, and
 * ark_nand_ro busy-waits during a read. This process runs SCHED_FIFO, locked
 * in RAM; a page read at the stock timing directly before the switch takes
 * and releases the controller, so no other operation is in flight. Left over:
 * a burst's own small kmalloc could sleep under memory pressure and let
 * another reader in at the test timing (its data is still ECC checked), and
 * a SIGKILL inside a burst would leave the timing set ("restore" repairs it).
 *
 * Exit: 0 done, 1 refused or failed, 2 usage, 3 sweep stopped at a bad step.
 * Test: nand-timing-test.sh builds this file with -DNAND_TIMING_TEST.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define PAGE		2048u
#define BURST		8u		/* pages per burst: about 6 ms at stock */
#define MAX_PAGES	2048u		/* one 4 MiB partition */
#define CR_STOCK	0x006fffffu
#define CR_READ_MASK	0x000ff000u
#define CR_READ(trp, treh) ((uint32_t)(trp) << 16 | (uint32_t)(treh) << 12)

struct stats { uint32_t corrected, failed; };

/* Hardware side; the test replaces these. Return 0, or -1 with a message. */
static int hw_open(const char *mtd, int need_write);
static uint32_t cr_read(void);
static void cr_write(uint32_t v);
static int flash_read(void *buf, uint32_t page, uint32_t count);
static int flash_stats(struct stats *s);
static uint64_t now_ns(void);
static void rest(void);

#ifndef NAND_TIMING_TEST
#include <sched.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <time.h>
#include <mtd/mtd-user.h>

static volatile uint32_t *cr;
static int fd = -1;

static int hw_open(const char *mtd, int need_write)
{
	struct sched_param sp = { .sched_priority = 50 };
	struct mtd_info_user mi;
	struct stat st;
	int m;

	m = open("/dev/mem", (need_write ? O_RDWR : O_RDONLY) | O_SYNC | O_CLOEXEC);
	if (m < 0) {
		perror("nand-timing: /dev/mem");
		return -1;
	}
	cr = mmap(NULL, 4096, need_write ? PROT_READ | PROT_WRITE : PROT_READ, MAP_SHARED, m, 0xec000000);
	close(m);
	if (cr == MAP_FAILED) {
		perror("nand-timing: mmap");
		return -1;
	}
	if (!mtd)
		return 0;
	fd = open(mtd, O_RDONLY | O_CLOEXEC);
	if (fd < 0 || fstat(fd, &st)) {
		perror("nand-timing: flash");
		return -1;
	}
	if (!S_ISCHR(st.st_mode) || major(st.st_rdev) != 90 || !(minor(st.st_rdev) & 1)) {
		fprintf(stderr, "nand-timing: %s is not a read-only MTD node (/dev/mtdNro)\n", mtd);
		return -1;
	}
	if (ioctl(fd, MEMGETINFO, &mi) || mi.type != MTD_NANDFLASH || mi.writesize != PAGE) {
		fprintf(stderr, "nand-timing: %s: not NAND with 2048-byte pages\n", mtd);
		return -1;
	}
	if (mlockall(MCL_CURRENT | MCL_FUTURE) || sched_setscheduler(0, SCHED_FIFO, &sp)) {
		perror("nand-timing: mlockall/SCHED_FIFO");
		return -1;
	}
	return 0;
}

static uint32_t cr_read(void) { return *cr; }
static void cr_write(uint32_t v) { *cr = v; __sync_synchronize(); (void)*cr; }

static int flash_read(void *buf, uint32_t page, uint32_t count)
{
	return pread(fd, buf, count * PAGE, (off_t)page * PAGE) == (ssize_t)(count * PAGE) ? 0 : -1;
}

static int flash_stats(struct stats *s)
{
	struct mtd_ecc_stats es;

	if (ioctl(fd, ECCGETSTATS, &es))
		return -1;
	s->corrected = es.corrected;
	s->failed = es.failed;
	return 0;
}

static uint64_t now_ns(void)
{
	struct timespec t;

	clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec * 1000000000ull + t.tv_nsec;
}

static void rest(void) { usleep(5000); }	/* let the system run between bursts */
#else
#include "nand-timing-sim.h"
#endif

static unsigned char ref[MAX_PAGES * PAGE], got[BURST * PAGE];

/* One burst at timing v; the stock value is back whatever the read returned. */
static int burst(uint32_t v, uint32_t page, uint32_t n, uint64_t *ns)
{
	static unsigned char sync_page[PAGE];
	uint64_t t;
	int ret, stuck = 0;

	/* at every timing, stock too: its corrected bits count in both totals */
	if (flash_read(sync_page, page, 1))
		return -1;
	if (v != CR_STOCK) {
		cr_write(v);
		stuck = cr_read() != v;
	}
	t = now_ns();
	ret = stuck ? -1 : flash_read(got, page, n);
	*ns += now_ns() - t;
	if (v != CR_STOCK) {
		cr_write(CR_STOCK);
		if (cr_read() != CR_STOCK) {
			fprintf(stderr, "nand-timing: NAND_CR does not read back as stock: power cycle the unit\n");
			exit(1);
		}
	}
	if (stuck)
		fprintf(stderr, "nand-timing: NAND_CR did not take 0x%08x\n", v);
	return ret;
}

struct result { uint64_t ns; uint32_t bad_pages, corrected, failed; int err; };

/* All pages once at timing v; compared with ref, or stored in it. */
static void pass(uint32_t v, uint32_t pages, int store, struct result *r)
{
	struct stats a, b;
	uint32_t p, i, n;

	if (flash_stats(&a)) {
		r->err = 1;
		return;
	}
	for (p = 0; p < pages && !r->err && !r->bad_pages; p += n) {
		n = pages - p < BURST ? pages - p : BURST;
		if (burst(v, p, n, &r->ns)) {
			r->err = 1;
			break;
		}
		if (store)
			memcpy(ref + p * PAGE, got, n * PAGE);
		else
			for (i = 0; i < n; i++)
				r->bad_pages += !!memcmp(ref + (p + i) * PAGE, got + i * PAGE, PAGE);
		/* stop at once on an uncorrectable page, not at the end of the pass */
		if (flash_stats(&b)) {
			r->err = 1;
			break;
		}
		if (b.failed != a.failed)
			break;
		rest();
	}
	if (flash_stats(&b)) {
		r->err = 1;
		return;
	}
	r->corrected += b.corrected - a.corrected;
	r->failed += b.failed - a.failed;
}

static void report(unsigned int trp, unsigned int treh, uint32_t reads, const struct result *r, const char *verdict)
{
	uint64_t us10 = r->ns / 100 / reads;

	if (!us10)
		us10 = 1;
	printf("trp=%-2u treh=%-2u  %4llu.%llu us/page  %5.2f MB/s  corrected %u  uncorrectable %u  different %u  %s\n",
	       trp, treh, (unsigned long long)(us10 / 10), (unsigned long long)(us10 % 10),
	       PAGE * 10.0 / us10, r->corrected, r->failed, r->bad_pages, verdict);
	fflush(stdout);
}

static int usage(void)
{
	fprintf(stderr, "usage: nand-timing check|sweep|restore [--mtd /dev/mtdNro] [--pages N] [--passes N] [--floor TRP,TREH]\n");
	return 2;
}

int main(int argc, char **argv)
{
	static const unsigned char steps[][2] = { {12, 12}, {10, 10}, {8, 8}, {6, 6}, {5, 4}, {4, 3}, {3, 2}, {2, 1} };
	const char *mtd = "/dev/mtd5ro";
	unsigned int pages = 512, passes = 4, ftrp = 4, ftreh = 3, i, k, erased = 0;
	struct result base = { 0 }, first = { 0 };
	int sweep, good = -1;
	sigset_t all;
	uint32_t v;
	char junk;

	if (argc < 2)
		return usage();
	sweep = !strcmp(argv[1], "sweep");
	if (!sweep && strcmp(argv[1], "check") && strcmp(argv[1], "restore"))
		return usage();
	for (i = 2; i < (unsigned int)argc; i += 2) {
		if (i + 1 >= (unsigned int)argc)
			return usage();
		if (!strcmp(argv[i], "--mtd"))
			mtd = argv[i + 1];
		else if (!strcmp(argv[i], "--pages") && sscanf(argv[i + 1], "%u%c", &pages, &junk) == 1)
			;
		else if (!strcmp(argv[i], "--passes") && sscanf(argv[i + 1], "%u%c", &passes, &junk) == 1)
			;
		else if (!strcmp(argv[i], "--floor") && sscanf(argv[i + 1], "%u,%u%c", &ftrp, &ftreh, &junk) == 2)
			;
		else
			return usage();
	}
	if (pages < 1 || pages > MAX_PAGES || passes < 1 || passes > 1000 ||
	    ftrp < 2 || ftrp > 15 || ftreh < 1 || ftreh > 15)
		return usage();

	sigfillset(&all);
	sigprocmask(SIG_BLOCK, &all, NULL);	/* no Ctrl-C or hang-up inside a burst */

	if (!strcmp(argv[1], "restore")) {
		if (hw_open(NULL, 1))
			return 1;
		v = cr_read();
		if ((v & ~CR_READ_MASK) != (CR_STOCK & ~CR_READ_MASK)) {
			fprintf(stderr, "nand-timing: NAND_CR 0x%08x: not a value this tool sets, left alone\n", v);
			return 1;
		}
		cr_write(CR_STOCK);
		printf("NAND_CR 0x%08x -> 0x%08x\n", v, cr_read());
		return cr_read() == CR_STOCK ? 0 : 1;
	}

	if (hw_open(mtd, sweep))
		return 1;
	v = cr_read();
	printf("NAND_CR 0x%08x, %s, %u pages, %u passes\n", v, mtd, pages, passes);
	if (v != CR_STOCK) {
		fprintf(stderr, "nand-timing: expected 0x%08x: nothing done\n", CR_STOCK);
		return 1;
	}

	pass(CR_STOCK, pages, 1, &first);
	for (k = 0; k < passes && !first.err && !first.failed; k++)
		pass(CR_STOCK, pages, 0, &base);
	if (first.err || first.failed || base.err || base.failed || base.bad_pages) {
		fprintf(stderr, "nand-timing: reads at the stock timing are not clean: nothing changed\n");
		return 1;
	}
	for (i = 0; i < pages; i++) {
		for (k = 0; k < PAGE && ref[i * PAGE + k] == 0xff; k++)
			;
		erased += k == PAGE;
	}
	if (erased > pages / 4) {
		fprintf(stderr, "nand-timing: %u of %u pages are blank and prove nothing: choose other pages\n", erased, pages);
		return 1;
	}
	report(15, 15, pages * passes, &base, "stock");
	if (!sweep)
		return 0;

	for (i = 0; i < sizeof(steps) / sizeof(steps[0]); i++) {
		struct result r = { 0 };
		int bad;

		if (steps[i][0] < ftrp || steps[i][1] < ftreh)
			break;
		v = (CR_STOCK & ~CR_READ_MASK) | CR_READ(steps[i][0], steps[i][1]);
		for (k = 0; k < passes && !r.err && !r.failed && !r.bad_pages; k++)
			pass(v, pages, 0, &r);
		/* worn cells flip at any timing; a timing error adds to them */
		bad = r.err || r.failed || r.bad_pages || r.corrected > base.corrected + 2;
		if (bad) {
			printf("trp=%u treh=%u  STOP: read error %d, corrected %u (stock %u), uncorrectable %u, different %u\n",
			       steps[i][0], steps[i][1], r.err, r.corrected, base.corrected, r.failed, r.bad_pages);
			break;
		}
		report(steps[i][0], steps[i][1], pages * passes, &r, "ok");
		good = i;
	}
	printf("NAND_CR 0x%08x (stock value back)\n", cr_read());
	if (good >= 0)
		printf("fastest clean step: trp=%u treh=%u; a permanent setting should keep a margin above it\n",
		       steps[good][0], steps[good][1]);
	return i < sizeof(steps) / sizeof(steps[0]) && steps[i][0] >= ftrp && steps[i][1] >= ftreh ? 3 : 0;
}
