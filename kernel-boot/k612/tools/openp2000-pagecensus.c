// SPDX-License-Identifier: GPL-2.0
// Copyright (C) 2026 Yoni Gozman
/*
 * openp2000-pagecensus - which files of a directory tree have pages in the page cache.
 *
 *   openp2000-pagecensus [-f] [-n LINES] DIR
 *
 * Walks DIR (one file system, no symbolic links followed) and, for every regular
 * file with at least one page in the page cache, prints the resident bytes, the
 * file size, the resident share in percent and the path (relative to DIR, with a
 * leading "/"), largest resident part first, then totals and the sums of the first
 * two path components. Plain text, one record per line:
 *
 *   resident <bytes> size <bytes> <pct>% <path>
 *   total files <n> with-pages <n> resident <bytes> size-of-those <bytes> size-of-all <bytes> unreadable <n>
 *   dir <path> files <n> resident <bytes> size-of-those <bytes>
 *
 * The census does not read a file's data: open() and mmap(PROT_NONE, MAP_SHARED)
 * do not fault a page in, mincore() only asks whether a page is there. It opens
 * everything read-only and writes nothing, so a read-only root is fine. It skips
 * what is not storage of the system: directories on another device than DIR
 * (a nested mount), and, as the root of the walk or below it, the file systems
 * proc, sysfs, devtmpfs, tmpfs, ramfs, overlayfs, cgroup, FAT (the stick) and
 * configfs, debugfs, devpts. The start directory must itself be one of the
 * accepted types unless -f is given (tests on a host's temporary directory).
 * -n LINES limits the per-file lines (default: all); the totals stay complete.
 *
 * Exit status: 0 done, 1 usage, 2 the start directory is not a storage file system.
 */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/types.h>
#include <unistd.h>

#define WINDOW (16UL << 20) /* map a file in windows of 16 MiB: 32-bit address space */
#define MAXGROUPS 128

struct ent {
	unsigned long long res, size;
	char *path;
};

struct grp {
	char name[64];
	unsigned long long files, res, size;
};

static struct ent *ents;
static size_t nent, capent;
static struct grp groups[MAXGROUPS];
static size_t ngroups;
static unsigned long long files_all, size_all, files_res, res_all, size_res, unreadable;
static unsigned char *vec;
static size_t vecsz;
static long pg;
static int force;
static dev_t rootdev;
static size_t rootlen;

static int skip_fs(unsigned long t)
{
	switch (t) {
	case 0x9fa0:     /* proc */
	case 0x62656572: /* sysfs */
	case 0x1373:     /* devtmpfs / devfs */
	case 0x01021994: /* tmpfs */
	case 0x858458f6: /* ramfs */
	case 0x794c7630: /* overlayfs */
	case 0x27e0eb:   /* cgroup */
	case 0x63677270: /* cgroup2 */
	case 0x4d44:     /* FAT */
	case 0x62656570: /* configfs */
	case 0x64626720: /* debugfs */
	case 0x1cd1:     /* devpts */
		return 1;
	}
	return 0;
}

static void add_group(const char *path, unsigned long long res, unsigned long long size)
{
	char name[64];
	size_t i, n = 0, slashes = 0;

	for (i = 0; path[i] && n < sizeof(name) - 1; i++) {
		if (path[i] == '/' && i > 0 && ++slashes == 2)
			break;
		name[n++] = path[i];
	}
	/* a file directly below the root, or below one directory: its parent */
	if (slashes < 2) {
		char *s = strrchr(path, '/');
		n = s && s != path ? (size_t)(s - path) : 1;
		if (n >= sizeof(name))
			n = sizeof(name) - 1;
		memcpy(name, path, n);
	}
	name[n] = 0;
	for (i = 0; i < ngroups; i++)
		if (!strcmp(groups[i].name, name))
			break;
	if (i == ngroups) {
		if (ngroups == MAXGROUPS)
			return;
		strcpy(groups[ngroups].name, name);
		groups[ngroups].files = groups[ngroups].res = groups[ngroups].size = 0;
		ngroups++;
	}
	groups[i].files++;
	groups[i].res += res;
	groups[i].size += size;
}

/* resident bytes of the open file fd of size sz, or -1 */
static long long resident(int fd, unsigned long long sz)
{
	unsigned long long off, res = 0;

	for (off = 0; off < sz; off += WINDOW) {
		size_t len = sz - off > WINDOW ? WINDOW : (size_t)(sz - off);
		size_t npg = (len + pg - 1) / pg, i;
		void *m;

		if (npg > vecsz) {
			unsigned char *nv = realloc(vec, npg);
			if (!nv)
				return -1;
			vec = nv;
			vecsz = npg;
		}
		m = mmap(NULL, len, PROT_NONE, MAP_SHARED, fd, (off_t)off);
		if (m == MAP_FAILED)
			return -1;
		if (mincore(m, len, vec) < 0) {
			munmap(m, len);
			return -1;
		}
		munmap(m, len);
		for (i = 0; i < npg; i++) {
			if (!(vec[i] & 1))
				continue;
			res += (i == npg - 1 && len % pg) ? len % pg : (unsigned long long)pg;
		}
	}
	return (long long)res;
}

static void record(const char *rel, unsigned long long sz, unsigned long long res)
{
	if (nent == capent) {
		size_t nc = capent ? capent * 2 : 1024;
		struct ent *ne = realloc(ents, nc * sizeof(*ents));
		if (!ne)
			return;
		ents = ne;
		capent = nc;
	}
	ents[nent].path = strdup(rel);
	if (!ents[nent].path)
		return;
	ents[nent].res = res;
	ents[nent].size = sz;
	nent++;
}

static void walk(const char *dir)
{
	DIR *d = opendir(dir);
	struct dirent *e;

	if (!d) {
		unreadable++;
		return;
	}
	while ((e = readdir(d))) {
		char path[PATH_MAX];
		struct stat st;

		if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, ".."))
			continue;
		if (snprintf(path, sizeof(path), "%s/%s", dir, e->d_name) >= (int)sizeof(path)) {
			unreadable++;
			continue;
		}
		if (lstat(path, &st) < 0) {
			unreadable++;
			continue;
		}
		if (S_ISDIR(st.st_mode)) {
			struct statfs sf;
			if (st.st_dev != rootdev)
				continue;
			if (!force && statfs(path, &sf) == 0 && skip_fs((unsigned long)sf.f_type))
				continue;
			walk(path);
		} else if (S_ISREG(st.st_mode)) {
			int fd;
			long long r;

			files_all++;
			size_all += (unsigned long long)st.st_size;
			if (st.st_size == 0)
				continue;
			fd = open(path, O_RDONLY | O_NOATIME | O_CLOEXEC);
			if (fd < 0 && errno == EPERM)
				fd = open(path, O_RDONLY | O_CLOEXEC);
			if (fd < 0) {
				unreadable++;
				continue;
			}
			r = resident(fd, (unsigned long long)st.st_size);
			close(fd);
			if (r < 0) {
				unreadable++;
				continue;
			}
			if (r > 0) {
				files_res++;
				res_all += (unsigned long long)r;
				size_res += (unsigned long long)st.st_size;
				record(path + rootlen, (unsigned long long)st.st_size, (unsigned long long)r);
				add_group(path + rootlen, (unsigned long long)r, (unsigned long long)st.st_size);
			}
		}
	}
	closedir(d);
}

static int cmp_ent(const void *a, const void *b)
{
	const struct ent *x = a, *y = b;

	if (x->res != y->res)
		return x->res < y->res ? 1 : -1;
	return strcmp(x->path, y->path);
}

static int cmp_grp(const void *a, const void *b)
{
	const struct grp *x = a, *y = b;

	if (x->res != y->res)
		return x->res < y->res ? 1 : -1;
	return strcmp(x->name, y->name);
}

int main(int argc, char **argv)
{
	long limit = -1;
	int i = 1;
	const char *dir;
	char root[PATH_MAX];
	struct stat st;
	struct statfs sf;
	size_t n;

	while (i < argc && argv[i][0] == '-' && argv[i][1]) {
		if (!strcmp(argv[i], "-f"))
			force = 1;
		else if (!strcmp(argv[i], "-n") && i + 1 < argc)
			limit = atol(argv[++i]);
		else
			break;
		i++;
	}
	if (i != argc - 1) {
		fprintf(stderr, "usage: %s [-f] [-n LINES] DIR\n", argv[0]);
		return 1;
	}
	dir = argv[i];
	pg = sysconf(_SC_PAGESIZE);
	if (pg <= 0)
		pg = 4096;
	if (stat(dir, &st) < 0 || !S_ISDIR(st.st_mode)) {
		fprintf(stderr, "%s: not a directory\n", dir);
		return 1;
	}
	if (statfs(dir, &sf) < 0 || (!force && skip_fs((unsigned long)sf.f_type))) {
		fprintf(stderr, "%s: not a storage file system (type 0x%lx)\n", dir, (unsigned long)sf.f_type);
		return 2;
	}
	rootdev = st.st_dev;
	snprintf(root, sizeof(root), "%s", dir);
	n = strlen(root);
	while (n > 1 && root[n - 1] == '/')
		root[--n] = 0;
	rootlen = strcmp(root, "/") ? n : 0;
	walk(root);
	qsort(ents, nent, sizeof(*ents), cmp_ent);
	for (size_t k = 0; k < nent && (limit < 0 || (long)k < limit); k++)
		printf("resident %llu size %llu %llu%% %s\n", ents[k].res, ents[k].size,
		       ents[k].size ? ents[k].res * 100 / ents[k].size : 0ULL, ents[k].path);
	printf("total files %llu with-pages %llu resident %llu size-of-those %llu size-of-all %llu unreadable %llu\n",
	       files_all, files_res, res_all, size_res, size_all, unreadable);
	qsort(groups, ngroups, sizeof(*groups), cmp_grp);
	for (size_t k = 0; k < ngroups; k++)
		printf("dir %s files %llu resident %llu size-of-those %llu\n", groups[k].name, groups[k].files,
		       groups[k].res, groups[k].size);
	return 0;
}
