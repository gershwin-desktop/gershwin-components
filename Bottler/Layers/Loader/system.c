/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The few things the loader needs from a C library and from the kernel. */

#include "system.h"
#include "ehranges.h"
#include "scan.h"

#define PROT_READ 1
#define PROT_WRITE 2

/*
 * A word at a time: names are copied and compared for every call of a program.
 * The compiler must not make these loops calls of the functions they are in,
 * and no vector registers are used, as the jump code does not save them.
 */
typedef unsigned long __attribute__((may_alias, aligned(1))) word_t;
#define WORD sizeof(word_t)
#if defined(__GNUC__) && !defined(__clang__)
#define PLAIN_LOOPS __attribute__((optimize("no-tree-loop-distribute-patterns")))
#else
#define PLAIN_LOOPS
#endif

PLAIN_LOOPS void *memmove(void *d, const void *s, size_t n)
{
	unsigned char *a = d;
	const unsigned char *b = s;

	if (a <= b) {
		for (; n >= WORD; n -= WORD, a += WORD, b += WORD) {
			*(word_t *)a = *(const word_t *)b;
		}
		while (n--) {
			*a++ = *b++;
		}
	} else {
		a += n;
		b += n;
		for (; n >= WORD; n -= WORD) {
			a -= WORD;
			b -= WORD;
			*(word_t *)a = *(const word_t *)b;
		}
		while (n--) {
			*--a = *--b;
		}
	}
	return d;
}

PLAIN_LOOPS void *memcpy(void *d, const void *s, size_t n)
{
	unsigned char *a = d;
	const unsigned char *b = s;

	for (; n >= WORD; n -= WORD, a += WORD, b += WORD) {
		*(word_t *)a = *(const word_t *)b;
	}
	while (n--) {
		*a++ = *b++;
	}
	return d;
}

PLAIN_LOOPS void *memset(void *d, int c, size_t n)
{
	unsigned char *dp = d;
	word_t all = (word_t)-1 / 255 * (unsigned char)c;

	for (; n >= WORD; n -= WORD, dp += WORD) {
		*(word_t *)dp = all;
	}
	while (n--) {
		*dp++ = (unsigned char)c;
	}
	return d;
}

int memcmp(const void *a, const void *b, size_t n)
{
	const unsigned char *x = a, *y = b;

	for (; n >= WORD && *(const word_t *)x == *(const word_t *)y; n -= WORD) {
		x += WORD;
		y += WORD;
	}
	while (n--) {
		if (*x != *y) {
			return (int)*x - (int)*y;
		}
		x++;
		y++;
	}
	return 0;
}

/* Whole words are read at their own boundary only, so never beyond the page
 * the end of the text is in. */
size_t lf_length(const char *s)
{
	const word_t ones = (word_t)-1 / 255, tops = ones << 7;
	const char *p = s;

	for (; (uintptr_t)p % WORD; p++) {
		if (!*p) {
			return (size_t)(p - s);
		}
	}
	for (;;) {
		word_t w = *(const word_t *)p;

		if ((w - ones) & ~w & tops) {
			break;          /* one of its bytes is zero */
		}
		p += WORD;
	}
	while (*p) {
		p++;
	}
	return (size_t)(p - s);
}

int lf_begins(const char *s, const char *start)
{
	while (*start) {
		if (*s++ != *start++) {
			return 0;
		}
	}
	return 1;
}

int lf_equal(const char *a, const char *b)
{
	while (*a == *b) {
		if (*a == 0) {
			return 1;
		}
		a++;
		b++;
	}
	return 0;
}

long lf_os_mmap(const void *addr, unsigned long len, int prot, int flags, int fd, uint64_t off)
{
	return sys6(SYS_mmap, (long)addr, (long)len, prot, flags, fd, (long)off);
}

long lf_os_munmap(void *addr, unsigned long len)
{
	return sys2(SYS_munmap, (long)addr, (long)len);
}

void *lf_memory(size_t bytes)
{
	long m = lf_os_mmap(0, bytes, PROT_READ | PROT_WRITE,
		MAP_PRIVATE | MAP_ANONYMOUS | 0x4000 /* MAP_NORESERVE */, -1, 0);

	return lf_mmap_failed((unsigned long)m) ? 0 : (void *)m;
}

static void eh_free_os(void *p, size_t n)
{
	lf_os_munmap(p, n);
}

/* The compiler may read a stack guard relative to the thread pointer, which is
 * not set before the program's own loader has run. */
static unsigned char g_tcb[512] __attribute__((aligned(64)));

void lf_os_setup_tls(void)
{
	*(void **)g_tcb = (void *)g_tcb;
	*(unsigned long *)(g_tcb + 0x28) = 0x5a5a5a5a5a5a5a5aUL;
#if defined(__aarch64__)
	__asm__ volatile ("msr tpidr_el0, %0" : : "r"(g_tcb) : "memory");
#else
	sys2(SYS_arch_prctl, ARCH_SET_FS, (long)g_tcb);
#endif
}

/*
 * The Linux layer of FreeBSD refuses every pread with EINVAL; there the
 * position is moved, read from, and moved back.
 */
long lf_os_pread(int fd, void *buf, unsigned long n, uint64_t off)
{
	long r;

	r = sys6(SYS_pread, fd, (long)buf, (long)n, (long)off, 0, 0);
	/* any other refusal (a bad buffer, a descriptor that cannot seek) is
	 * the answer, as the kernel gave it */
	if (r >= 0 || r != -22 /* EINVAL */)
		return r;
	{   /* whence: 0 = SEEK_SET, 1 = SEEK_CUR */
		long saved = sys3(SYS_lseek, fd, 0, 1);
		long total = 0;

		if (saved < 0)
			return r;
		if (sys3(SYS_lseek, fd, (long)off, 0) < 0)
			return r;
		while ((unsigned long)total < n) {
			long g = sys3(SYS_read, fd,
				(long)((unsigned char *)buf + total),
				(long)(n - (unsigned long)total));

			/* the end of the file ends it; an error is the answer
			 * when nothing was read, as for pread itself */
			if (g <= 0) {
				if (g < 0 && total == 0)
					total = g;
				break;
			}
			total += g;
		}
		sys3(SYS_lseek, fd, saved, 0);
		return total;
	}
}

int lf_os_patch_object(uint64_t bias, const loader_plan_t *pl)
{
	int i;
	eh_hint_t eh;
	size_t cap = 0;
	int have = 0;

	/* where the functions are, from the object's own unwind tables, in memory
	 * by now (ehranges.h) */
	if (pl->phdr_vaddr && pl->phentsize >= 56)
		have = eh_hint_mem((const unsigned char *)(uintptr_t)(pl->phdr_vaddr + bias),
			pl->phnum, pl->phentsize, bias, lf_memory, eh_free_os, &eh, &cap) == 0;

	/*
	 * Rewrites the system calls of what the loader maps itself, the program
	 * and its dynamic loader; libraries follow when they are mapped (see
	 * mapping.c). Only calls that have a handler are touched.
	 */
	for (i = 0; i < pl->nseg; i++) {
		const loader_seg_t *s = &pl->seg[i];
		unsigned char *text;
		int bare = 0;

		if (!(s->prot & LF_PROT_EXEC))
			continue;
		text = (unsigned char *)(uintptr_t)(s->map_addr + bias);
		lf_dbg("loader: scanning text\n");
		lf_dbgn("loader: text at ", (long)text);
		lf_dbgn("loader: text len ", (long)s->file_len);
		/* a failed patch leaves the object issuing its real syscalls, which
		 * would quietly pass the layers by: refuse */
		{
			scan_hint_t sh;
			int r;

			sh.rng = have ? eh.rng : 0;
			sh.n = have ? eh.n : 0;
			sh.vbase = s->map_addr;
			r = intercept_patch_range_h(text, s->file_len, &bare, have ? &sh : 0);
			if (r < 0) {
				if (have)
					eh_hint_free(&eh, cap, eh_free_os);
				return -1;
			}
		}
		lf_dbgn("loader: bare sites ", bare);
	}
	if (have)
		eh_hint_free(&eh, cap, eh_free_os);
	return 0;
}

static int g_debug;

void lf_dbg_on(int on)
{
	g_debug = on;
}

int lf_dbg_enabled(void)
{
	return g_debug;
}

static void say(const char *s)
{
	sys3(SYS_write, 2, (long)s, (long)lf_length(s));
}

void lf_dbg(const char *s)
{
	if (g_debug) {
		say(s);
	}
}

void lf_dbgn(const char *s, long v)
{
	char digits[24];
	size_t at = sizeof(digits) - 1;
	unsigned long u = (unsigned long)v;

	if (!g_debug) {
		return;
	}
	digits[at--] = 0;
	digits[at] = '\n';
	do {
		digits[--at] = "0123456789abcdef"[u & 15];
		u >>= 4;
	} while (u);
	say(s);
	say(digits + at);
}

void lf_warn(const char *message, const char *detail)
{
	say("loader: ");
	say(message);
	if (detail) {
		say(": ");
		say(detail);
	}
	say("\n");
}

void lf_die(const char *message, const char *detail)
{
	lf_warn(message, detail);
	sys1(SYS_exit_group, 127);
	for (;;) {
	}
}

static handler_t g_handlers[LF_NR_MAX];

int handlers_have(long nr)
{
	return nr >= 0 && nr < LF_NR_MAX && (g_handlers[nr].before != 0 || g_handlers[nr].after != 0);
}

void handlers_set(long nr, before_fn before, after_fn after)
{
	if (nr >= 0 && nr < LF_NR_MAX) {
		g_handlers[nr].before = before;
		g_handlers[nr].after = after;
	}
}

/* Where every intercepted system call of the program arrives. The loader's own
 * calls are never intercepted, so nothing recurses. */
long lf_dispatch(long nr, long *args)
{
	syscall_frame_t f;
	handler_t *h = nr >= 0 && nr < LF_NR_MAX ? &g_handlers[nr] : 0;
	long result;
	int i;

	f.nr = nr;
	for (i = 0; i < 6; i++) {
		f.a[i] = args[i];
	}
	if (!h || !h->before || h->before(&f, &result) != LF_HANDLED) {
		result = sys6(nr, args[0], args[1], args[2], args[3], args[4], args[5]);
	}
	return h && h->after ? h->after(&f, result) : result;
}
