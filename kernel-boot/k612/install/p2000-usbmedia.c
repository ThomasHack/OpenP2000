// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Yoni Gozman
/*
 * p2000-usbmedia: mounts USB drives for the media player
 * (research/usb-media-20261223.md). Static ARM binary in the install-nand
 * initramfs (/bin/p2000-usbmedia), started by init (install/usb-media.sh)
 * once a root is in use.
 *
 *   p2000-usbmedia MEDIADIR [INITMNT [NOTBEFORE_S [MODHELPER]]]
 *
 * Every partition of a USB disk (sd*), or the disk itself if it has none, with
 * a FAT or exFAT file system is mounted read-only, nosuid, nodev, noexec at
 * MEDIADIR/<LABEL>; the mount is detached (lazily: a player may hold a file
 * open) and its directory removed when the device goes. Nothing is ever
 * written to a drive.
 *
 * It blocks on the kernel's uevent socket and does nothing between events. An
 * event only says "look again": each look compares /sys/class/block with what
 * is mounted (by name and disk sequence number, so a drive pulled and plugged
 * in again under the same name is noticed), so lost or merged events do no
 * harm. Only block events count: a phone in the port causes none.
 *
 * INITMNT (/mnt): where init mounts OpenP2000's own sticks. The kernel refuses
 * a read-only mount of a device that init has read-write at that moment
 * (EBUSY); then INITMNT is bind-mounted, and the bind made read-only.
 * NOTBEFORE_S: no drive is touched before this uptime, so that a drive present
 * at power-on costs nothing while the phone's session starts.
 * MODHELPER: run (without arguments but "usbfs") once when the kernel does not
 * know exFAT yet; it loads the module.
 *
 * Drives without a file system it knows (NTFS, HFS+, APFS, ext4) are named in
 * the kernel log and left alone. Labels are not logged.
 */
#ifndef P2000_NOLIBC
/* host build (tests); the unit's binary is built with the kernel's nolibc (-DP2000_NOLIBC) */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>
#define raw_getdents(fd, b, n) syscall(SYS_getdents64, fd, b, n)
#define raw_socket(a, b, c) socket(a, b, c)
#define raw_bind(fd, a, n) bind(fd, a, n)
#else
#define raw_getdents(fd, b, n) getdents64(fd, (void *)(b), n)
#define raw_socket(a, b, c) nl_ret(my_syscall3(__NR_socket, a, b, c))
#define raw_bind(fd, a, n) nl_ret(my_syscall3(__NR_bind, fd, a, n))
static int nl_ret(long r)
{
	if (r < 0) {
		errno = -r;
		return -1;
	}
	return r;
}
#define AF_NETLINK 16
#define SOCK_DGRAM 2
#define SOCK_CLOEXEC 02000000
struct sockaddr;
#endif
#include <linux/types.h>
#ifdef P2000_NOLIBC
typedef unsigned short p2000_sa_family;
struct p2000_nl { p2000_sa_family family; unsigned short pad; __u32 pid, groups; };
#else
struct p2000_nl { sa_family_t family; unsigned short pad; __u32 pid, groups; };
#endif
#define NL_UEVENT 15

/* <sys/mount.h> values, the same on every architecture */
#define M_RDONLY 1UL
#define M_NOSUID 2UL
#define M_NODEV 4UL
#define M_NOEXEC 8UL
#define M_REMOUNT 32UL
#define M_NOATIME 1024UL
#define M_BIND 4096UL
#define M_FLAGS (M_RDONLY | M_NOSUID | M_NODEV | M_NOEXEC | M_NOATIME)
#define M_DETACH 2

#define SYSBLK "/sys/class/block/"
#define LABEL_MAX 64		/* bytes of UTF-8 */
#define NVOL 32
#define SETTLE_MS 250		/* quiet time after an event before a look */
#define SETTLE_MAX 12		/* at most this many settles in a row */

enum { FS_NONE, FS_FAT, FS_EXFAT, FS_OTHER };

struct vol {
	char dev[16];		/* sda1 */
	char seq[24];		/* the disk's sequence number */
	char dir[LABEL_MAX + 8];	/* below MEDIADIR; empty: seen, nothing mounted */
	int seen;
};
static struct vol vols[NVOL];
static const char *mediadir, *initmnt, *modhelper;
static int modtried;
static unsigned char sec[4096], dirbuf[32768];

/* ---- small helpers (nolibc has no snprintf) ---- */
struct str { char *b; size_t n, max; };
static void s_init(struct str *s, char *b, size_t max) { s->b = b; s->n = 0; s->max = max; b[0] = 0; }
static void s_add(struct str *s, const char *t)
{
	while (*t && s->n + 1 < s->max)
		s->b[s->n++] = *t++;
	s->b[s->n] = 0;
}
static void s_num(struct str *s, unsigned long v)
{
	char t[24];
	int i = sizeof(t) - 1;

	t[i] = 0;
	do {
		t[--i] = '0' + v % 10;
		v /= 10;
	} while (v);
	s_add(s, t + i);
}
static void path3(char *out, size_t max, const char *a, const char *b, const char *c)
{
	struct str s;

	s_init(&s, out, max);
	s_add(&s, a);
	s_add(&s, b);
	s_add(&s, c);
}

static void copy(char *out, const char *a, size_t max) { path3(out, max, a, "", ""); }

static void say(const char *a, const char *b, const char *c, int err)
{
	char m[256];
	struct str s;
	int fd;

	s_init(&s, m, sizeof(m) - 1);
	s_add(&s, "p2000-612: usb-media: ");
	s_add(&s, a);
	s_add(&s, b);
	s_add(&s, c);
	if (err) {
		s_add(&s, " (error ");
		s_num(&s, err);
		s_add(&s, ")");
	}
	m[s.n++] = '\n';
	fd = open("/dev/kmsg", O_WRONLY);
	if (fd < 0)
		fd = dup(2);
	if (write(fd, m, s.n) < 0) { /* nowhere else to say it */ }
	close(fd);
}

/* read a small file; the length read, 0 if there is none; always terminated */
static size_t slurp(const char *p, char *b, size_t max)
{
	int fd = open(p, O_RDONLY);
	ssize_t n = 0;
	size_t t = 0;

	if (fd >= 0) {
		while (t + 1 < max && (n = read(fd, b + t, max - 1 - t)) > 0)
			t += n;
		close(fd);
	}
	b[t] = 0;
	return t;
}

static int up_s(void)
{
	char b[64];

	slurp("/proc/uptime", b, sizeof(b));
	return atoi(b);
}

static unsigned le16(const unsigned char *p) { return p[0] | p[1] << 8; }
static uint32_t le32(const unsigned char *p) { return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24; }
static int pow2(unsigned v) { return v && !(v & (v - 1)); }

/* bytes at a sector: no 64-bit lseek in nolibc on ARM, so _llseek there */
static size_t read_at(int fd, uint64_t off, unsigned char *b, size_t n)
{
	size_t t = 0;
	ssize_t r;

#ifdef P2000_NOLIBC
	long long res;

	if (my_syscall5(__NR__llseek, fd, (unsigned long)(off >> 32), (unsigned long)off, &res, 0) < 0)
		return 0;
#else
	if (lseek(fd, off, SEEK_SET) < 0)
		return 0;
#endif
	while (t < n && (r = read(fd, b + t, n - t)) > 0)
		t += r;
	return t;
}

/* ---- labels ---- */
static size_t utf8(uint32_t c, char *o)
{
	if (c < 0x80) { o[0] = c; return 1; }
	if (c < 0x800) { o[0] = 0xc0 | c >> 6; o[1] = 0x80 | (c & 63); return 2; }
	if (c < 0x10000) { o[0] = 0xe0 | c >> 12; o[1] = 0x80 | (c >> 6 & 63); o[2] = 0x80 | (c & 63); return 3; }
	o[0] = 0xf0 | c >> 18; o[1] = 0x80 | (c >> 12 & 63); o[2] = 0x80 | (c >> 6 & 63); o[3] = 0x80 | (c & 63);
	return 4;
}

/* One directory name: no '/', no control character, no leading dot or space, no
 * trailing space; "USB" if nothing is left. In place, valid UTF-8 in and out. */
static void sanitise(char *l)
{
	char *i = l, *o = l;

	while (*i == ' ' || *i == '.')
		i++;
	for (; *i; i++)
		*o++ = (unsigned char)*i < 0x20 || *i == 0x7f || *i == '/' || *i == '\\' ? '_' : *i;
	while (o > l && o[-1] == ' ')
		o--;
	*o = 0;
	if (!l[0])
		strcpy(l, "USB");
}

static void fat_label(const unsigned char *raw, char *out)
{
	int i;

	for (i = 0; i < 11; i++)	/* the OEM code page is unknown: ASCII only */
		out[i] = raw[i] >= 0x80 ? '_' : raw[i];
	out[11] = 0;
}

/* The file system on fd, and its label (empty if none). */
static int probe(int fd, char *label)
{
	unsigned bps, spc, res, nfat, rootent, i, n;
	uint64_t off;
	size_t got, o;

	label[0] = 0;
	if (read_at(fd, 0, sec, 512) != 512)
		return FS_NONE;
	if (!memcmp(sec + 3, "EXFAT   ", 8)) {
		if (sec[108] < 9 || sec[108] > 12 || sec[109] > 25 - sec[108] || le32(sec + 96) < 2)
			return FS_OTHER;
		off = ((uint64_t)le32(sec + 88) + ((uint64_t)(le32(sec + 96) - 2) << sec[109])) << sec[108];
		n = 1U << (sec[108] + sec[109]);
		got = read_at(fd, off, dirbuf, n < sizeof(dirbuf) ? n : sizeof(dirbuf));
		for (i = 0; i + 32 <= got && dirbuf[i]; i += 32) {
			if (dirbuf[i] != 0x83 || dirbuf[i + 1] > 11)
				continue;
			for (o = 0, n = 0; n < dirbuf[i + 1]; n++) {
				uint32_t c = le16(dirbuf + i + 2 + 2 * n), d;

				if (c >= 0xd800 && c < 0xdc00 && n + 1 < dirbuf[i + 1] &&
				    (d = le16(dirbuf + i + 4 + 2 * n)) >= 0xdc00 && d < 0xe000) {
					c = 0x10000 + ((c - 0xd800) << 10) + (d - 0xdc00);
					n++;
				} else if (c >= 0xd800 && c < 0xe000) {
					c = '_';
				}
				if (!c)
					break;
				o += utf8(c, label + o);
			}
			label[o] = 0;
			break;
		}
		return FS_EXFAT;
	}
	bps = le16(sec + 11);
	spc = sec[13];
	res = le16(sec + 14);
	nfat = sec[16];
	if (sec[510] != 0x55 || sec[511] != 0xaa)
		return FS_OTHER;
	if (!pow2(bps) || bps < 512 || bps > 4096 || !pow2(spc) || !res || nfat < 1 || nfat > 2 || sec[21] < 0xf0)
		return FS_OTHER;
	rootent = le16(sec + 17);
	if (le16(sec + 22)) {		/* FAT12, FAT16: a fixed root directory */
		off = (uint64_t)(res + nfat * le16(sec + 22)) * bps;
		n = rootent * 32;
		fat_label(sec + 43, label);
		if (sec[38] != 0x29)
			label[0] = 0;
	} else {			/* FAT32: the root directory's first cluster */
		if (!le32(sec + 36) || le32(sec + 44) < 2)
			return FS_OTHER;
		off = ((uint64_t)res + (uint64_t)nfat * le32(sec + 36) + (uint64_t)(le32(sec + 44) - 2) * spc) * bps;
		n = spc * bps;
		fat_label(sec + 71, label);
		if (sec[66] != 0x29)
			label[0] = 0;
	}
	if (!strncmp(label, "NO NAME", 7))
		label[0] = 0;
	got = read_at(fd, off, dirbuf, n < sizeof(dirbuf) ? n : sizeof(dirbuf));
	/* the entry in the root directory is the one every system shows and changes */
	for (i = 0; i + 32 <= got && dirbuf[i]; i += 32)
		if (dirbuf[i] != 0xe5 && (dirbuf[i + 11] & 0x3f) == 0x08) {
			fat_label(dirbuf + i, label);
			break;
		}
	return FS_FAT;
}

/* ---- /sys ---- */
static int digit(char c) { return c >= '0' && c <= '9'; }
static int part_of(const char *part, const char *disk)
{
	size_t n = strlen(disk);

	return !strncmp(part, disk, n) && digit(part[n]);
}
static void disk_of(const char *dev, char *disk)
{
	while (*dev && !digit(*dev))
		*disk++ = *dev++;
	*disk = 0;
}

/* An EFI System Partition (every GPT drive made on a Mac has an empty one) is no drive of the user's. */
static int is_esp(const char *uevent)
{
	static const char want[] = "\npartname=efi system partition";
	size_t i, k;

	for (i = 0; uevent[i]; i++) {
		for (k = 0; want[k]; k++) {
			char c = uevent[i + k];

			if (c >= 'A' && c <= 'Z')
				c += 32;
			if (c != want[k])
				break;
		}
		if (!want[k])
			return 1;
	}
	return 0;
}

/* ---- mounts ---- */
static int name_used(const char *name)
{
	int i;

	for (i = 0; i < NVOL; i++) {
		const char *a = vols[i].dir, *b = name;

		while (*a && (*a | (*a >= 'A' && *a <= 'Z' ? 32 : 0)) == (*b | (*b >= 'A' && *b <= 'Z' ? 32 : 0)))
			a++, b++;
		if (vols[i].dir[0] && *a == *b)
			return 1;
	}
	return 0;
}

static void load_exfat(void)
{
	char *av[3], *ev[2];
	int st, pid;

	if (!modhelper || modtried)
		return;
	modtried = 1;
	pid = fork();
	if (pid == 0) {
		av[0] = (char *)modhelper;
		av[1] = "usbfs";
		av[2] = NULL;
		ev[0] = "PATH=/bin";
		ev[1] = NULL;
		execve(modhelper, av, ev);
		exit(127);
	}
	if (pid > 0)
		waitpid(pid, &st, 0);
}

/* INITMNT is on this device right now (/proc/mounts: "/dev/sda1 /mnt vfat ...") */
static int init_has(const char *node)
{
	static char m[16384];
	size_t nl = strlen(node), ml;
	char *p;

	if (!initmnt)
		return 0;
	ml = strlen(initmnt);
	slurp("/proc/mounts", m, sizeof(m));
	for (p = m; p && *p; p = strchr(p, '\n') ? strchr(p, '\n') + 1 : NULL)
		if (!strncmp(p, node, nl) && p[nl] == ' ' && !strncmp(p + nl + 1, initmnt, ml) && p[nl + 1 + ml] == ' ')
			return 1;
	return 0;
}

static int do_mount(const char *node, const char *dst, int fs)
{
	const char *type = fs == FS_FAT ? "vfat" : "exfat", *opt = fs == FS_FAT ? "utf8=1" : "iocharset=utf8";
	int i;

	for (i = 0; i < 4; i++) {
		if (!mount(node, dst, type, M_FLAGS, opt))
			return 0;
		if (errno == ENODEV && fs == FS_EXFAT && !modtried) {
			load_exfat();
			continue;
		}
		if (errno != EBUSY)
			return errno;
		if (init_has(node) && !mount(initmnt, dst, NULL, M_BIND, NULL)) {
			if (!mount(NULL, dst, NULL, M_BIND | M_REMOUNT | M_FLAGS, NULL))
				return 0;
			i = errno;
			umount2(dst, M_DETACH);
			return i;
		}
		usleep(200000);	/* init is mounting or unmounting it at this moment */
	}
	return errno;
}

static void vol_add(const char *dev, const char *seq)
{
	char node[32], dst[256], label[LABEL_MAX], name[LABEL_MAX + 8];
	struct vol *v = NULL;
	struct str s;
	int i, fd, fs, e;

	for (i = 0; i < NVOL && !v; i++)
		if (!vols[i].dev[0])
			v = &vols[i];
	if (!v)
		return;
	path3(node, sizeof(node), "/dev/", dev, "");
	fd = open(node, O_RDONLY);
	if (fd < 0)
		return;		/* gone again, or its node not there yet: the next event */
	fs = probe(fd, label);
	close(fd);
	if (fs == FS_NONE)
		return;		/* unreadable */
	copy(v->dev, dev, sizeof(v->dev));
	copy(v->seq, seq, sizeof(v->seq));
	v->dir[0] = 0;
	v->seen = 1;
	if (fs == FS_OTHER) {
		say(dev, ": no FAT or exFAT file system: not mounted", "", 0);
		return;
	}
	sanitise(label);
	copy(name, label, sizeof(name));
	for (i = 2; name_used(name); i++) {
		s_init(&s, name, sizeof(name));
		s_add(&s, label);
		s_add(&s, "-");
		s_num(&s, i);
	}
	path3(dst, sizeof(dst), mediadir, "/", name);
	mkdir(mediadir, 0755);
	if (mkdir(dst, 0755) && errno != EEXIST) {
		say(dev, ": no directory for it", "", errno);
		return;
	}
	e = do_mount(node, dst, fs);
	if (e) {
		rmdir(dst);
		say(dev, ": not mounted", fs == FS_FAT ? " (FAT)" : " (exFAT)", e);
		return;
	}
	copy(v->dir, name, sizeof(v->dir));
	say(dev, fs == FS_FAT ? " (FAT)" : " (exFAT)", " mounted read-only for the media player", 0);
}

static void vol_drop(struct vol *v)
{
	char dst[256];

	if (v->dir[0]) {
		path3(dst, sizeof(dst), mediadir, "/", v->dir);
		umount2(dst, M_DETACH);
		rmdir(dst);
		say(v->dev, " removed", "", 0);
	}
	memset(v, 0, sizeof(*v));
}

struct ent { __u64 ino; __s64 off; unsigned short reclen; unsigned char type; char name[]; };

/* names in a directory that begin with "sd" (sd_only) or all, at most max */
static int list(const char *path, int sd_only, char (*out)[LABEL_MAX + 8], int max)
{
	static char b[4096] __attribute__((aligned(8)));
	int fd = open(path, O_RDONLY | O_DIRECTORY), n = 0;
	long r, i;

	if (fd < 0)
		return 0;
	while ((r = raw_getdents(fd, b, sizeof(b))) > 0)
		for (i = 0; i < r; i += ((struct ent *)(b + i))->reclen) {
			const char *nm = ((struct ent *)(b + i))->name;

			if (nm[0] == '.' || (sd_only && (nm[0] != 's' || nm[1] != 'd')) || n >= max || strlen(nm) >= sizeof(out[0]))
				continue;
			copy(out[n++], nm, sizeof(out[0]));
		}
	close(fd);
	return n;
}

/* What is there against what is mounted. */
static void look(void)
{
	static char names[64][LABEL_MAX + 8];
	char p[160], seq[24], disk[16];
	static char ue[1024];
	int n = list(SYSBLK, 1, names, 64), i, k, pass;

	/* alphabetical: the first partition gets the plain label */
	for (i = 1; i < n; i++)
		for (k = i; k > 0 && strcmp(names[k - 1], names[k]) > 0; k--) {
			char t[LABEL_MAX + 8];

			memcpy(t, names[k], sizeof(t));
			memcpy(names[k], names[k - 1], sizeof(t));
			memcpy(names[k - 1], t, sizeof(t));
		}
	for (i = 0; i < NVOL; i++)
		vols[i].seen = 0;
	/* first who is still there, then (after the others are gone) the new ones */
	for (pass = 0; pass < 2; pass++) {
		for (i = 0; i < n; i++) {
			if (strlen(names[i]) >= sizeof(disk))
				continue;
			disk_of(names[i], disk);
			if (!strcmp(disk, names[i])) {
				for (k = 0; k < n && !part_of(names[k], disk); k++)
					;
				if (k < n)
					continue;	/* it has partitions */
			}
			path3(p, sizeof(p), SYSBLK, disk, "/diskseq");
			k = slurp(p, seq, sizeof(seq));
			if (k && seq[k - 1] == '\n')
				seq[k - 1] = 0;
			for (k = 0; k < NVOL; k++)
				if (!strcmp(vols[k].dev, names[i]) && !strcmp(vols[k].seq, seq))
					break;
			if (k < NVOL) {
				vols[k].seen = 1;
				continue;
			}
			if (!pass)
				continue;
			path3(p, sizeof(p), SYSBLK, names[i], "/size");
			slurp(p, ue, sizeof(ue));
			if (atoi(ue) <= 0 && strlen(ue) < 10)
				continue;	/* a card reader without a card */
			path3(p, sizeof(p), SYSBLK, names[i], "/uevent");
			slurp(p, ue, sizeof(ue));
			if (!is_esp(ue))
				vol_add(names[i], seq);
		}
		if (!pass)
			for (i = 0; i < NVOL; i++)
				if (vols[i].dev[0] && !vols[i].seen)
					vol_drop(&vols[i]);
	}
}

/* the first string of a uevent ("add@/devices/.../block/sda/sda1") is of a block device */
static int is_block(const char *s)
{
	for (; *s; s++)
		if (!strncmp(s, "/block/", 7))
			return 1;
	return 0;
}

/* Read what is queued; 1 if a block event (or a lost one) was among it. */
static int drain(int fd)
{
	static char b[4096];
	int hit = 0;
	ssize_t n;
	struct pollfd pf = { .fd = fd, .events = POLLIN };

	while (poll(&pf, 1, 0) > 0) {
		n = read(fd, b, sizeof(b) - 1);
		if (n < 0) {
			if (errno != ENOBUFS)
				return hit;
			hit = 1;
			continue;
		}
		b[n] = 0;
		if (is_block(b))
			hit = 1;
	}
	return hit;
}

int main(int argc, char **argv)
{
	static char old[NVOL][LABEL_MAX + 8];
	struct p2000_nl sa = { .family = AF_NETLINK, .groups = 1 };
	struct pollfd pf = { .events = POLLIN };
	char p[256];
	int fd, i, n, t;

	if (argc < 2 || argv[1][0] != '/') {
		say("usage: p2000-usbmedia MEDIADIR [INITMNT [NOTBEFORE_S [MODHELPER]]]", "", "", 0);
		return 2;
	}
	mediadir = argv[1];
	initmnt = argc > 2 && argv[2][0] ? argv[2] : NULL;
	modhelper = argc > 4 ? argv[4] : NULL;
	/* the socket first: what comes after the first look is then in it */
	fd = raw_socket(AF_NETLINK, SOCK_DGRAM | SOCK_CLOEXEC, NL_UEVENT);
	if (fd < 0 || raw_bind(fd, (void *)&sa, sizeof(sa))) {
		say("no uevent socket", "", "", errno);
		return 1;
	}
	while (argc > 3 && (t = atoi(argv[3]) - up_s()) > 0)
		poll(NULL, 0, t * 1000);
	/* what an earlier run left (init starts it again if it ever ends) */
	n = list(mediadir, 0, old, NVOL);
	for (i = 0; i < n; i++) {
		path3(p, sizeof(p), mediadir, "/", old[i]);
		umount2(p, M_DETACH);
		rmdir(p);
	}
	drain(fd);
	look();
	pf.fd = fd;
	for (;;) {
		if (poll(&pf, 1, -1) < 0 && errno != EINTR)
			return 1;
		if (!drain(fd))
			continue;
		/* a drive announces the disk, then its partitions: wait until it is quiet */
		for (i = 0; i < SETTLE_MAX; i++) {
			poll(NULL, 0, SETTLE_MS);
			if (!drain(fd))
				break;
		}
		look();
	}
}
