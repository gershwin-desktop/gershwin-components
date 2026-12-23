/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Keeps code the program maps, and its signals, under the loader's control. */

#include "system.h"
#include "ehranges.h"
#include "scan.h"
#include "sites.h"

#define PROT_READ 1
#define PROT_WRITE 2
#define PROT_EXEC 4

static long eh_rd_host(void *c, void *buf, size_t n, uint64_t off)
{
	return lf_os_pread(*(int *)c, buf, n, off);
}

static void eh_free(void *p, size_t n)
{
	lf_os_munmap(p, n);
}

/* The tables of finished trees, which say where a library calls the kernel. */
#define MAX_TABLES 4

static struct {
	const lf_sites_t *head;
	const char *folder;
} g_table[MAX_TABLES];
static int g_tables;

/* file is a table; it speaks of the files in the folder it is in */
void lf_mapping_add_table(char *file)
{
	unsigned char st[256];
	size_t end = lf_length(file);
	long fd = sys4(SYS_openat, LF_AT_FDCWD, (long)file, 02000000 /* O_CLOEXEC */, 0), m = -1;
	const lf_sites_t *head;
	uint64_t size = 0;

	if (fd >= 0 && sys2(SYS_fstat, fd, (long)st) == 0) {
		size = *(uint64_t *)(st + LF_STAT_SIZE);
		m = lf_os_mmap(0, size, PROT_READ, MAP_PRIVATE, (int)fd, 0);
	}
	head = (const lf_sites_t *)m;
	if (g_tables == MAX_TABLES || size < sizeof(*head) || lf_mmap_failed((unsigned long)m) ||
	    head->magic != LF_SITES_MAGIC || size != sizeof(*head) + head->libraries * sizeof(lf_library_t) +
	    head->sites * sizeof(lf_site_t)) {
		lf_die("cannot use the table of system calls", file);
	}
	sys1(SYS_close, fd);
	while (file[end] != '/') {
		end--;
	}
	file[end] = 0;
	g_table[g_tables].head = head;
	g_table[g_tables++].folder = file;
}

/* the entry for an open file, or NULL when it is in no finished tree */
static const lf_library_t *listed(int fd, uint64_t size, const lf_site_t **sites)
{
	char path[LF_PATH];
	int i;

	if (!g_tables || lf_fd_path(fd, path) <= 0) {
		return 0;
	}
	for (i = 0; i < g_tables; i++) {
		const lf_sites_t *head = g_table[i].head;
		const lf_library_t *all = (const lf_library_t *)(head + 1);
		uint32_t from = 0, to = head->libraries;
		uint64_t key;

		if (!lf_begins(path, g_table[i].folder) || path[lf_length(g_table[i].folder)] != '/') {
			continue;
		}
		key = lf_sites_key(path + lf_length(g_table[i].folder));
		while (from < to) {
			uint32_t middle = from + (to - from) / 2;

			if (all[middle].key < key) {
				from = middle + 1;
			} else {
				to = middle;
			}
		}
		if (from == head->libraries || all[from].key != key || all[from].size != size) {
			lf_die("a library is not the one its finished tree was made with", path);
		}
		*sites = (const lf_site_t *)(all + head->libraries) + all[from].first;
		return &all[from];
	}
	return 0;
}

/* 1 with sh filled (and eh to be freed with eh_hint_free), 0 without */
static int eh_for_map(eh_read_fn rd, void *ctx, uint64_t off, eh_hint_t *eh, size_t *cap,
	scan_hint_t *sh)
{
	uint64_t v;

	if (eh_hint_load(rd, ctx, lf_memory, eh_free, eh, cap) < 0)
		return 0;
	v = eh_vaddr_of(eh, off);
	if (v == ~(uint64_t)0) {
		eh_hint_free(eh, *cap, eh_free);
		return 0;
	}
	lf_dbgn("loader: function ranges ", (long)eh->n);
	sh->rng = eh->rng;
	sh->n = eh->n;
	sh->vbase = v;
	return 1;
}

/* for a library that is in no finished tree */
static void patch_by_search(unsigned char *text, uint64_t len, int fd, uint64_t offset)
{
	eh_hint_t eh;
	scan_hint_t sh;
	size_t cap = 0;
	int bare = 0, have = eh_for_map(eh_rd_host, &fd, offset, &eh, &cap, &sh);

	if (intercept_patch_range_h(text, len, &bare, have ? &sh : 0) < 0) {
		lf_die("no room for the system calls of a library", 0);
	}
	if (have) {
		eh_hint_free(&eh, cap, eh_free);
	}
}

static int h_mmap(syscall_frame_t *f, long *res)
{
	long addr;

	/*
	 * The loader of a shared object reserves its address space first, with a
	 * PROT_NONE anonymous mapping at an address of its choosing, and then
	 * fills it. That reservation is the only memory in reach of the object
	 * that is provably not the guest's - the guest has not been told about
	 * it yet - so take the first INTERCEPT_POOL_BYTES of it for the
	 * trampolines of whatever gets mapped there, and hand the guest the
	 * address just past them. It believes its span starts where we say it
	 * does, and every address it maps is above that.
	 */
	if ((int)f->a[4] == -1 && (f->a[2] & (PROT_READ | PROT_WRITE | PROT_EXEC)) == 0 &&
	    (uint64_t)f->a[3] & MAP_ANONYMOUS) {
		long flags = (long)f->a[3];

		if ((flags & MAP_FIXED) == 0) {
			uint64_t len = (uint64_t)f->a[1];

			addr = lf_os_mmap((const void *)f->a[0], len + INTERCEPT_POOL_BYTES,
				PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
			if (!lf_mmap_failed((unsigned long)addr)) {
				uint64_t pool = (uint64_t)addr;
				uint64_t user = (pool + INTERCEPT_POOL_BYTES) &
					~(uint64_t)(LF_PAGE - 1);

				if (user - pool >= INTERCEPT_POOL_BYTES - LF_PAGE &&
				    intercept_pool_claim(pool, user - pool) == 0) {
					lf_dbgn("loader: pool from a reservation at ", (long)pool);
					*res = (long)user;
					return LF_HANDLED;
				}
				lf_os_munmap((void *)addr, len + INTERCEPT_POOL_BYTES);
			}
			return LF_PROCEED;
		}
	}
	/*
	 * The text of a library must carry the loader's system call stubs before
	 * any of it runs. Only the pages that hold such a call become memory of
	 * this process; all others stay shared by every program that runs.
	 */
	if ((f->a[2] & PROT_EXEC) && (int)f->a[4] >= 0 &&
	    ((uint64_t)f->a[3] & MAP_ANONYMOUS) == 0) {
		uint64_t delta, map_len;
		unsigned char magic[4], st[256];
		uint64_t text_len = (uint64_t)f->a[1], file_len;
		const lf_library_t *library;
		const lf_site_t *sites;

		/* Windows code makes no system calls of this kernel; mapped as it is,
		 * its pages stay shared between all programs that run. */
		if (lf_os_pread((int)f->a[4], magic, 4, 0) != 4 || memcmp(magic, "\177ELF", 4) != 0) {
			return LF_PROCEED;
		}

		/* The mapping may be longer than the file, for what follows the text;
		 * reading there is an error. */
		if (sys2(SYS_fstat, f->a[4], (long)st) < 0) {
			return LF_PROCEED;
		}
		file_len = *(uint64_t *)(st + LF_STAT_SIZE);
		if ((uint64_t)f->a[5] >= file_len) {
			return LF_PROCEED;
		}
		if (text_len > file_len - (uint64_t)f->a[5]) {
			text_len = file_len - (uint64_t)f->a[5];
		}

		delta = (uint64_t)f->a[5] & (uint64_t)(LF_PAGE - 1);
		map_len = (uint64_t)f->a[1] + delta;
		addr = lf_os_mmap((const void *)f->a[0], map_len,
			PROT_READ | PROT_WRITE,
			MAP_PRIVATE | (((uint64_t)f->a[3] & MAP_FIXED) ? MAP_FIXED : 0),
			(int)f->a[4], (uint64_t)f->a[5] - delta);
		if (lf_mmap_failed((unsigned long)addr))
			return LF_PROCEED;   /* let the kernel report the failure */
		library = listed((int)f->a[4], file_len, &sites);
		if (library) {
			if (intercept_patch_sites((unsigned char *)addr + delta, text_len,
					(uint64_t)f->a[5], sites, library->count) < 0) {
				lf_die("a table of system calls does not fit its library", 0);
			}
		} else {
			patch_by_search((unsigned char *)addr + delta, text_len, (int)f->a[4], (uint64_t)f->a[5]);
		}
		/* the bits mmap honours, as for a member below: anything else
		 * would leave the file to the kernel, mapped without our stubs
		 * (make coverage: on a mapping of our own, these do not fail) */
		if (sys3(SYS_mprotect, addr + delta, f->a[1],
				(int)f->a[2] & (PROT_READ | PROT_WRITE | PROT_EXEC)) < 0) {
			lf_os_munmap((void *)addr, map_len);
			return LF_PROCEED;
		}
		*res = addr + (long)delta;
		return LF_HANDLED;
	}
	return LF_PROCEED;
}


static int h_mprotect(syscall_frame_t *f, long *res)
{
	long r = sys3(SYS_mprotect, f->a[0], f->a[1], f->a[2]);

	/* SELinux (enforcing) refuses execute on a file-backed private mapping whose
	 * pages were written (execmod; Wine relocates the PE files it maps from a
	 * memfd, then makes them executable): EACCES. Move the pages into anonymous
	 * memory, which needs only execmem, and ask again. */
	if (r == -13 /* EACCES */ && (f->a[2] & PROT_EXEC) && f->a[1] > 0 &&
	    !(f->a[0] & (LF_PAGE - 1))) {
		size_t len = ((size_t)f->a[1] + LF_PAGE - 1) & ~(size_t)(LF_PAGE - 1);
		unsigned long tmp = (unsigned long)lf_os_mmap(0, len, PROT_READ | PROT_WRITE,
			MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);

		if (!lf_mmap_failed(tmp)) {
			memcpy((void *)tmp, (void *)f->a[0], len);
			if (!lf_mmap_failed((unsigned long)lf_os_mmap((const void *)f->a[0], len,
				PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0))) {
				memcpy((void *)f->a[0], (void *)tmp, len);
				r = sys3(SYS_mprotect, f->a[0], f->a[1], f->a[2]);
			}
			lf_os_munmap((void *)tmp, len);
		}
	}
	*res = r;
	return LF_HANDLED;
}

void lf_mapping_install(void)
{
	handlers_set(SYS_mmap, h_mmap, 0);
	handlers_set(SYS_mprotect, h_mprotect, 0);
}
