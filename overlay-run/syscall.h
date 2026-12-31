/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef OV_ARCH_SYSCALL_H
#define OV_ARCH_SYSCALL_H

#include <stdint.h>

/*
 * The register convention is the kernel's, not the C library's: rax holds the
 * number and the six arguments are in rdi, rsi, rdx, r10, r8, r9 on every
 * system this loader targets. The numbers come from the OS layer, which includes
 * this header.
 */

#ifdef __linux__

/* Linux preserves every register but these and returns errno negated. */
static inline long sys6(long n, long a, long b, long c, long d, long e, long f)
{
	register long rax __asm__("rax") = n, rdi __asm__("rdi") = a,
		rsi __asm__("rsi") = b, rdx __asm__("rdx") = c,
		r10 __asm__("r10") = d, r8 __asm__("r8") = e, r9 __asm__("r9") = f;
	__asm__ volatile ("syscall" : "+r"(rax)
		: "r"(rdi), "r"(rsi), "r"(rdx), "r"(r10), "r"(r8), "r"(r9)
		: "rcx", "r11", "memory", "cc");
	return rax;
}
#define sys0(n) sys6((n), 0, 0, 0, 0, 0, 0)
#define sys1(n, a) sys6((n), (a), 0, 0, 0, 0, 0)
#define sys2(n, a, b) sys6((n), (a), (b), 0, 0, 0, 0)
#define sys3(n, a, b, c) sys6((n), (a), (b), (c), 0, 0, 0)
#define sys4(n, a, b, c, d) sys6((n), (a), (b), (c), (d), 0, 0)

#else

/*
 * FreeBSD and its derivatives do not preserve the argument registers across a
 * syscall the way Linux does: the kernel returns a second value in rdx and may
 * leave other caller-saved registers altered. Declaring the argument registers
 * as read-write and clobbering the rest keeps the compiler from assuming a
 * value survives the call. Without this, an optimised loop that keeps a pointer
 * in such a register silently stops advancing.
 */

#define OV_SYSCALL_CLOBBERS "rcx", "r11", "r8", "r9", "r10", "memory", "cc"

/*
 * FreeBSD reports failure in the carry flag and returns the positive errno,
 * where Linux returns the errno negated. Every caller above this header reads
 * a negative return as the error, so the flag is folded into the value here:
 * without it a failed open comes back as a small positive number and is taken
 * for a file descriptor.
 */
#define OV_BSD_RET(cf, rax) ((cf) ? -(rax) : (rax))

static inline long sys0(long n)
{
	register long rax __asm__("rax") = n;
	unsigned char cf;
	__asm__ volatile ("syscall; setc %0" : "=q"(cf), "+r"(rax)
		: : OV_SYSCALL_CLOBBERS);
	return OV_BSD_RET(cf, rax);
}
static inline long sys1(long n, long a)
{
	register long rax __asm__("rax") = n, rdi __asm__("rdi") = a;
	unsigned char cf;
	__asm__ volatile ("syscall; setc %0" : "=q"(cf), "+r"(rax), "+r"(rdi)
		: : OV_SYSCALL_CLOBBERS);
	return OV_BSD_RET(cf, rax);
}
static inline long sys2(long n, long a, long b)
{
	register long rax __asm__("rax") = n, rdi __asm__("rdi") = a,
		rsi __asm__("rsi") = b;
	unsigned char cf;
	__asm__ volatile ("syscall; setc %0" : "=q"(cf), "+r"(rax), "+r"(rdi),
		"+r"(rsi) : : OV_SYSCALL_CLOBBERS);
	return OV_BSD_RET(cf, rax);
}
static inline long sys3(long n, long a, long b, long c)
{
	register long rax __asm__("rax") = n, rdi __asm__("rdi") = a,
		rsi __asm__("rsi") = b, rdx __asm__("rdx") = c;
	unsigned char cf;
	__asm__ volatile ("syscall; setc %0" : "=q"(cf), "+r"(rax), "+r"(rdi),
		"+r"(rsi), "+r"(rdx) : : OV_SYSCALL_CLOBBERS);
	return OV_BSD_RET(cf, rax);
}
static inline long sys4(long n, long a, long b, long c, long d)
{
	register long rax __asm__("rax") = n, rdi __asm__("rdi") = a,
		rsi __asm__("rsi") = b, rdx __asm__("rdx") = c,
		r10 __asm__("r10") = d;
	unsigned char cf;
	__asm__ volatile ("syscall; setc %0" : "=q"(cf), "+r"(rax), "+r"(rdi),
		"+r"(rsi), "+r"(rdx), "+r"(r10)
		: : "rcx", "r11", "r8", "r9", "memory", "cc");
	return OV_BSD_RET(cf, rax);
}
static inline long sys6(long n, long a, long b, long c, long d, long e, long f)
{
	register long rax __asm__("rax") = n, rdi __asm__("rdi") = a,
		rsi __asm__("rsi") = b, rdx __asm__("rdx") = c,
		r10 __asm__("r10") = d, r8 __asm__("r8") = e, r9 __asm__("r9") = f;
	unsigned char cf;
	__asm__ volatile ("syscall; setc %0" : "=q"(cf), "+r"(rax), "+r"(rdi),
		"+r"(rsi), "+r"(rdx), "+r"(r10), "+r"(r8), "+r"(r9)
		: : "rcx", "r11", "memory", "cc");
	return OV_BSD_RET(cf, rax);
}

#endif

#endif
