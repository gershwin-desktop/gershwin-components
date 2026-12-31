/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "system.h"

static int g_debug;

void *memcpy(void *d, const void *s, size_t n)
{
	unsigned char *dp = d;
	const unsigned char *sp = s;

	while (n--)
		*dp++ = *sp++;
	return d;
}

void *memmove(void *d, const void *s, size_t n)
{
	unsigned char *a = d;
	const unsigned char *b = s;

	if (a < b) {
		while (n--)
			*a++ = *b++;
	} else {
		a += n;
		b += n;
		while (n--)
			*--a = *--b;
	}
	return d;
}

void *memset(void *d, int c, size_t n)
{
	unsigned char *dp = d;

	while (n--)
		*dp++ = (unsigned char)c;
	return d;
}

int memcmp(const void *a, const void *b, size_t n)
{
	const unsigned char *x = a, *y = b;

	for (; n--; x++, y++) {
		if (*x != *y)
			return (int)*x - (int)*y;
	}
	return 0;
}

size_t ov_length(const char *s)
{
	size_t n = 0;

	while (s[n])
		n++;
	return n;
}

long ov_os_mmap(const void *addr, unsigned long len, int prot, int flags,
	int fd, uint64_t off)
{
	return sys6(SYS_mmap, (long)addr, (long)len, prot, flags, fd, (long)off);
}

long ov_os_munmap(void *addr, unsigned long len)
{
	return sys2(SYS_munmap, (long)addr, (long)len);
}

/*
 * The kernel may leave words of its own below argc, and how many depends on
 * the randomized stack base, so the start of the vector has to be found.
 */
unsigned long *ov_os_stack_args(unsigned long *ksp)
{
	int i;

	for (i = 0; i < 8; i++) {
		unsigned long *p = ksp + i;
		unsigned long n = p[0];
		unsigned long j;
		int ok = 1;

		if (n < 1 || n > 4096)
			continue;
		for (j = 1; j <= n; j++) {
			if (p[j] < 0x1000) {
				ok = 0;
				break;
			}
		}
		if (ok && p[n + 1] == 0)
			return p;
	}
	return ksp;
}

static void say(const char *s)
{
	sys3(SYS_write, 2, (long)s, (long)ov_length(s));
}

void ov_dbg_on(int on)
{
	g_debug = on;
}

int ov_dbg_enabled(void)
{
	return g_debug;
}

void ov_dbg(const char *s)
{
	if (g_debug)
		say(s);
}

void ov_dbgn(const char *s, long v)
{
	char b[24];
	int k = sizeof(b);
	unsigned long u = v < 0 ? 0UL - (unsigned long)v : (unsigned long)v;

	if (!g_debug)
		return;
	b[--k] = 0;
	b[--k] = '\n';
	do {
		b[--k] = (char)('0' + u % 10);
		u /= 10;
	} while (u);
	if (v < 0)
		b[--k] = '-';
	say(s);
	say(b + k);
}

void ov_die(const char *message, const char *detail)
{
	say("overlay-run: ");
	say(message);
	if (detail) {
		say(": ");
		say(detail);
	}
	say("\n");
	sys1(SYS_exit, 127);
	for (;;)
		;
}
