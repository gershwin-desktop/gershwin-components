/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef LF_ARCH_SYSCALL_H
#define LF_ARCH_SYSCALL_H

#include <stdint.h>

/*
 * The register convention is the kernel's: the number goes in x8, the six
 * arguments in x0..x5 and the result comes back in x0, with the kernel's
 * negative errno on failure. The kernel preserves every other caller-saved
 * register across svc, and the syscall number register x8 is input only.
 */

#define LF_SYSCALL_CLOBBERS "memory"

static inline long sys0(long n)
{
	register long x8 __asm__("x8") = n;
	long r;
	__asm__ volatile ("svc #0" : "=r"(r) : "r"(x8) : LF_SYSCALL_CLOBBERS);
	return r;
}

static inline long sys1(long n, long a)
{
	register long x8 __asm__("x8") = n;
	register long x0 __asm__("x0") = a;
	__asm__ volatile ("svc #0" : "+r"(x0)
		: "r"(x8)
		: LF_SYSCALL_CLOBBERS);
	return x0;
}

static inline long sys2(long n, long a, long b)
{
	register long x8 __asm__("x8") = n;
	register long x0 __asm__("x0") = a, x1 __asm__("x1") = b;
	__asm__ volatile ("svc #0" : "+r"(x0)
		: "r"(x8), "r"(x1)
		: LF_SYSCALL_CLOBBERS);
	return x0;
}

static inline long sys3(long n, long a, long b, long c)
{
	register long x8 __asm__("x8") = n;
	register long x0 __asm__("x0") = a, x1 __asm__("x1") = b,
		x2 __asm__("x2") = c;
	__asm__ volatile ("svc #0" : "+r"(x0)
		: "r"(x8), "r"(x1), "r"(x2)
		: LF_SYSCALL_CLOBBERS);
	return x0;
}

static inline long sys4(long n, long a, long b, long c, long d)
{
	register long x8 __asm__("x8") = n;
	register long x0 __asm__("x0") = a, x1 __asm__("x1") = b,
		x2 __asm__("x2") = c, x3 __asm__("x3") = d;
	__asm__ volatile ("svc #0" : "+r"(x0)
		: "r"(x8), "r"(x1), "r"(x2), "r"(x3)
		: LF_SYSCALL_CLOBBERS);
	return x0;
}

static inline long sys6(long n, long a, long b, long c, long d, long e, long f)
{
	register long x8 __asm__("x8") = n;
	register long x0 __asm__("x0") = a, x1 __asm__("x1") = b,
		x2 __asm__("x2") = c, x3 __asm__("x3") = d,
		x4 __asm__("x4") = e, x5 __asm__("x5") = f;
	__asm__ volatile ("svc #0" : "+r"(x0)
		: "r"(x8), "r"(x1), "r"(x2), "r"(x3), "r"(x4), "r"(x5)
		: LF_SYSCALL_CLOBBERS);
	return x0;
}

/* sys5 does not exist on Linux's convention-only names; calls with five
 * arguments go through sys6 with the last one zero */
static inline long sys5(long n, long a, long b, long c, long d, long e)
{
	return sys6(n, a, b, c, d, e, 0);
}

#endif
