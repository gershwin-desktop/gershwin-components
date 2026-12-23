/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Keeps code the program maps, and its signals, under the loader's control. */

#include "system.h"
#include "ehranges.h"
#include "scan.h"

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
	 * any of it runs: copy it into memory of our own, patch the copy, and hand
	 * back the addresses the dynamic loader asked for.
	 */
	if ((f->a[2] & PROT_EXEC) && (int)f->a[4] >= 0 &&
	    ((uint64_t)f->a[3] & MAP_ANONYMOUS) == 0) {
		uint64_t delta, map_len;
		unsigned char magic[4];

		/* Windows code makes no system calls of this kernel; mapped as it is,
		 * its pages stay shared between all programs that run. */
		if (lf_os_pread((int)f->a[4], magic, 4, 0) != 4 || memcmp(magic, "\177ELF", 4) != 0) {
			return LF_PROCEED;
		}

		delta = (uint64_t)f->a[5] & (uint64_t)(LF_PAGE - 1);
		map_len = (uint64_t)f->a[1] + delta;
		addr = lf_os_mmap((const void *)f->a[0], map_len,
			PROT_READ | PROT_WRITE,
			MAP_PRIVATE | MAP_ANONYMOUS |
				(((uint64_t)f->a[3] & MAP_FIXED) ? MAP_FIXED : 0),
			-1, 0);
		if (lf_mmap_failed((unsigned long)addr))
			return LF_PROCEED;   /* let the kernel report the failure */
		if (lf_os_pread((int)f->a[4], (void *)addr, map_len,
				(uint64_t)f->a[5] - delta) < 0) {
			lf_os_munmap((void *)addr, map_len);
			return LF_PROCEED;   /* not a readable file either */
		}
		{
			int patched = 0;
			eh_hint_t eh;
			scan_hint_t sh;
			size_t cap = 0;
			int fdv = (int)f->a[4];
			int have = eh_for_map(eh_rd_host, &fdv, (uint64_t)f->a[5], &eh, &cap, &sh);

			intercept_patch_range_h((unsigned char *)addr + delta,
				(uint64_t)f->a[1], &patched, have ? &sh : 0);
			if (have)
				eh_hint_free(&eh, cap, eh_free);
			lf_dbgn("loader: patched host exec map at ", (long)addr);
			lf_dbgn("loader: patched host exec map sites ", patched);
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
