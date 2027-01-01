/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The aarch64 patching backend: the seccomp-free way to intercept a guest's
 * system calls, for hosts that cannot filter them (FreeBSD and NextBSD
 * running aarch64 Linux programs through their Linux layer, locked-down
 * containers).
 *
 * Every "svc #0" the guest would issue is replaced by one "b" to a small
 * per-site shim in a trampoline pool within +/-128 MB of the code. ARM
 * instructions are fixed width, so unlike x86 nothing is stolen from the
 * neighbours and no instruction has to be decoded. The shim is:
 *
 *    0  str  x30, [sp, #-16]!   keep the guest's link register
 *    4  bl   common             x30 = shim + 8; common is shared, per pool
 *    8  ldr  x30, [sp], #16     handled: the result is in x0
 *   12  b    site + 4           back to the instruction after the svc
 *   16  ldr  x30, [sp], #16     native: common gave every register back
 *   20  svc  #0                 the guest's own call, issued where it stood
 *   24  b    site + 4
 *   28  nop
 *
 * The call number is read from x8 at run time, so one shim serves a site
 * whose number is a constant and a site whose number is computed alike.
 * "common" saves the integer registers, the flags and the SIMD registers
 * the C ABI may clobber (the kernel preserves all of them across a syscall,
 * and compiled code relies on it), hands the number and the argument block
 * to lf_dispatch and returns the result in x0. rt_sigreturn, clone and
 * clone3 are never dispatched: they must run on the guest's own stack at
 * the guest's own site, so common returns into the native path (shim + 16)
 * with the registers exactly as they were.
 *
 * Sites whose number is a constant with no handler are left alone, so the
 * rest of a program's system calls run as they always did.
 */

#include "syscall.h"
#include "../intercept.h"
#include "../scan.h"
#include "../sites.h"
#include "../system.h"

#define PROT_READ 0x1
#define PROT_WRITE 0x2
#define PROT_EXEC 0x4
#define PAGE 4096

void *memcpy(void *, const void *, size_t);
void *memset(void *, int, size_t);

#define SVC0 0xD4000001u
#define SHIM_BYTES 32

/* the one dispatcher routine, shared by every shim of a pool */
extern const unsigned char lf_a64_common[];
extern const unsigned char lf_a64_common_end[];
extern const unsigned char lf_a64_common_lit[];

#define FRAME "592"

__asm__(
	".text\n"
	".balign 16\n"
	".hidden lf_a64_common\n"
	"lf_a64_common:\n"
	"	sub	sp, sp, #" FRAME "\n"
	"	stp	x0, x1, [sp, #0]\n"
	"	stp	x2, x3, [sp, #16]\n"
	"	stp	x4, x5, [sp, #32]\n"
	"	stp	x6, x7, [sp, #48]\n"
	"	stp	x8, x9, [sp, #64]\n"
	"	stp	x10, x11, [sp, #80]\n"
	"	stp	x12, x13, [sp, #96]\n"
	"	stp	x14, x15, [sp, #112]\n"
	"	stp	x16, x17, [sp, #128]\n"
	"	mrs	x16, nzcv\n"
	"	stp	x29, x30, [sp, #144]\n"
	"	str	x16, [sp, #160]\n"
	"	cmp	x8, #139\n"          /* rt_sigreturn */
	"	b.eq	9f\n"
	"	cmp	x8, #220\n"          /* clone */
	"	b.eq	9f\n"
	"	cmp	x8, #435\n"          /* clone3 */
	"	b.eq	9f\n"
	"	stp	q0, q1, [sp, #176]\n"
	"	stp	q2, q3, [sp, #208]\n"
	"	stp	q4, q5, [sp, #240]\n"
	"	stp	q6, q7, [sp, #272]\n"
	"	stp	q16, q17, [sp, #304]\n"
	"	stp	q18, q19, [sp, #336]\n"
	"	stp	q20, q21, [sp, #368]\n"
	"	stp	q22, q23, [sp, #400]\n"
	"	stp	q24, q25, [sp, #432]\n"
	"	stp	q26, q27, [sp, #464]\n"
	"	stp	q28, q29, [sp, #496]\n"
	"	stp	q30, q31, [sp, #528]\n"
	"	str	x19, [sp, #560]\n"
	"	str	x20, [sp, #568]\n"
	"	str	x21, [sp, #576]\n"
	"	mov	x19, sp\n"
	"	mov	x0, x8\n"
	"	mov	x1, sp\n"
	"	mov	x21, #-1\n"
	"	cmp	x8, #93\n"           /* exit, exit_group: never come back here */
	"	b.eq	14f\n"
	"	cmp	x8, #94\n"
	"	b.eq	14f\n"
	"	cmp	x8, #221\n"          /* execve */
	"	b.eq	14f\n"
	"	ldr	x20, 5f\n"
	"10:	ldxr	x9, [x20]\n"      /* take a free side stack: lowest clear bit */
	"	mvn	x10, x9\n"
	"	cbz	x10, 14f\n"          /* all in use: the guest's stack */
	"	rbit	x11, x10\n"
	"	clz	x21, x11\n"
	"	mov	x12, #1\n"
	"	lsl	x12, x12, x21\n"
	"	orr	x13, x9, x12\n"
	"	stxr	w14, x13, [x20]\n"
	"	cbnz	w14, 10b\n"
	"	ldr	x12, 6f\n"
	"	add	x11, x21, #1\n"
	"	add	x12, x12, x11, lsl #16\n"
	"	mov	sp, x12\n"
	"14:	ldr	x16, 2f\n"
	"	blr	x16\n"
	"	mov	sp, x19\n"
	"	tbnz	x21, #63, 13f\n"
	"	mov	x12, #1\n"
	"	lsl	x12, x12, x21\n"
	"11:	ldxr	x9, [x20]\n"      /* give it back */
	"	bic	x9, x9, x12\n"
	"	stxr	w14, x9, [x20]\n"
	"	cbnz	w14, 11b\n"
	"13:	ldr	x19, [sp, #560]\n"
	"	ldr	x20, [sp, #568]\n"
	"	ldr	x21, [sp, #576]\n"
	"	ldp	q0, q1, [sp, #176]\n"
	"	ldp	q2, q3, [sp, #208]\n"
	"	ldp	q4, q5, [sp, #240]\n"
	"	ldp	q6, q7, [sp, #272]\n"
	"	ldp	q16, q17, [sp, #304]\n"
	"	ldp	q18, q19, [sp, #336]\n"
	"	ldp	q20, q21, [sp, #368]\n"
	"	ldp	q22, q23, [sp, #400]\n"
	"	ldp	q24, q25, [sp, #432]\n"
	"	ldp	q26, q27, [sp, #464]\n"
	"	ldp	q28, q29, [sp, #496]\n"
	"	ldp	q30, q31, [sp, #528]\n"
	"	ldr	x16, [sp, #160]\n"
	"	msr	nzcv, x16\n"
	"	ldr	x1, [sp, #8]\n"           /* x0 stays: it is the result */
	"	ldp	x2, x3, [sp, #16]\n"
	"	ldp	x4, x5, [sp, #32]\n"
	"	ldp	x6, x7, [sp, #48]\n"
	"	ldp	x8, x9, [sp, #64]\n"
	"	ldp	x10, x11, [sp, #80]\n"
	"	ldp	x12, x13, [sp, #96]\n"
	"	ldp	x14, x15, [sp, #112]\n"
	"	ldp	x16, x17, [sp, #128]\n"
	"	ldp	x29, x30, [sp, #144]\n"
	"	add	sp, sp, #" FRAME "\n"
	"	ret\n"
	"9:\n"                                /* native: nothing was changed */
	"	ldr	x16, [sp, #160]\n"
	"	msr	nzcv, x16\n"
	"	ldp	x0, x1, [sp, #0]\n"
	"	ldp	x2, x3, [sp, #16]\n"
	"	ldp	x4, x5, [sp, #32]\n"
	"	ldp	x6, x7, [sp, #48]\n"
	"	ldp	x8, x9, [sp, #64]\n"
	"	ldp	x10, x11, [sp, #80]\n"
	"	ldp	x12, x13, [sp, #96]\n"
	"	ldp	x14, x15, [sp, #112]\n"
	"	ldp	x16, x17, [sp, #128]\n"
	"	ldp	x29, x30, [sp, #144]\n"
	"	add	sp, sp, #" FRAME "\n"
	"	add	x30, x30, #8\n"        /* shim + 16 */
	"	ret\n"
	".balign 8\n"
	".hidden lf_a64_common_lit\n"
	"lf_a64_common_lit:\n"
	"2:	.quad 0\n"          /* lf_dispatch */
	"5:	.quad 0\n"          /* lf_side_busy */
	"6:	.quad 0\n"          /* lf_side_stk */
	".hidden lf_a64_common_end\n"
	"lf_a64_common_end:\n"
);

/*
 * The dispatcher's handlers keep path buffers on the stack (an open that
 * resolves links uses some 26 KB) and a guest thread may have only 29 KB, so
 * "common" runs the dispatcher on a 64 KB stack taken from this pool (one bit
 * per stack, taken and returned with exclusive load/store), falling back to
 * the guest's own stack when all are in use. exit and exit_group never come
 * back and are not switched.
 */
#define SIDE_STACKS 64
#define SIDE_SIZE 65536
unsigned long lf_side_busy;
char lf_side_stk[SIDE_STACKS][SIDE_SIZE] __attribute__((aligned(4096)));

int intercept_guard_stacks(void)
{
	int i;

	for (i = 0; i < SIDE_STACKS; i++) {
		if (sys3(SYS_mprotect, (long)lf_side_stk[i], 4096, 0) < 0) {
			return -1;
		}
	}
	return 0;
}

/* The stack of the caller has to do here: 32 KB are enough for execve. */
long lf_dispatch_side(long nr, void *args)
{
	return lf_dispatch(nr, args);
}

/*
 * Trampoline pools, one per object patched: memory the stub already owns
 * (the tail of the span reserved for the program and the loader, or the
 * first block of the reservation a library's loader made), as on x86_64.
 * Each begins with its own copy of "common", so a shim's "bl" always
 * reaches it. A "b" reaches +/-128 MB.
 */
#define POOL_MAX 32
#define POOL_BYTES (64 * 1024)
#define REACH 0x7f00000ULL

static unsigned char *g_pool[POOL_MAX];
static size_t g_pool_used[POOL_MAX];
static size_t g_pool_cap[POOL_MAX];
static int g_npool;

static void cache_flush(const void *start, size_t len)
{
	unsigned long ctr, d, i, a, e;

	__asm__ volatile ("mrs %0, ctr_el0" : "=r"(ctr));
	d = 4UL << ((ctr >> 16) & 15);
	i = 4UL << (ctr & 15);
	a = (unsigned long)start;
	e = a + len;
	for (a &= ~(d - 1); a < e; a += d)
		__asm__ volatile ("dc cvau, %0" :: "r"(a) : "memory");
	__asm__ volatile ("dsb ish" ::: "memory");
	a = (unsigned long)start;
	for (a &= ~(i - 1); a < e; a += i)
		__asm__ volatile ("ic ivau, %0" :: "r"(a) : "memory");
	__asm__ volatile ("dsb ish\n isb" ::: "memory");
}

/* register memory we own as a pool, and make it executable */
int intercept_pool_claim(uint64_t addr, size_t len)
{
	size_t clen = (size_t)(lf_a64_common_end - lf_a64_common);
	unsigned char *p = (unsigned char *)addr;

	if (g_npool >= POOL_MAX || len < clen + SHIM_BYTES)
		return -1;
	if (sys3(SYS_mprotect, (long)addr, (long)len,
		 PROT_READ | PROT_WRITE | PROT_EXEC) < 0)
		return -1;
	memcpy(p, lf_a64_common, clen);
	{
		/* the dispatcher's address, in the literal at the end */
		uint64_t d = (uint64_t)(uintptr_t)&lf_dispatch;

		uint64_t bz = (uint64_t)(uintptr_t)&lf_side_busy;
		uint64_t sk = (uint64_t)(uintptr_t)lf_side_stk;

		memcpy(p + (lf_a64_common_lit - lf_a64_common), &d, 8);
		memcpy(p + (lf_a64_common_lit - lf_a64_common) + 8, &bz, 8);
		memcpy(p + (lf_a64_common_lit - lf_a64_common) + 16, &sk, 8);
	}
	cache_flush(p, clen);
	g_pool[g_npool] = p;
	g_pool_used[g_npool] = (clen + 15) & ~(size_t)15;
	g_pool_cap[g_npool] = len;
	g_npool++;
	return 0;
}

/* best effort, for a range nothing else gave us a pool for */
int intercept_pool_init(uint64_t near_addr)
{
	int attempt;

	if (g_npool >= POOL_MAX)
		return -1;
	for (attempt = 0; attempt < 16; attempt++) {
		uint64_t at = (near_addr + 0x1000000 + (uint64_t)attempt * 0x1000000)
			& ~(uint64_t)(PAGE - 1);
		long m = sys6(SYS_mmap, (long)at, POOL_BYTES,
			PROT_READ | PROT_WRITE | PROT_EXEC,
			MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
		uint64_t got;

		if (m < 0)
			return -1;
		got = (uint64_t)m;
		if (got <= at + REACH && at <= got + REACH)
			return intercept_pool_claim(got, POOL_BYTES);
		sys2(SYS_munmap, m, POOL_BYTES);
	}
	return -1;
}

static int has_pool_for(uint64_t code, size_t len)
{
	int i;

	for (i = 0; i < g_npool; i++) {
		uint64_t a = (uint64_t)g_pool[i], b = a + g_pool_cap[i];

		if (b + REACH > code && a < code + len + REACH)
			return 1;
	}
	return 0;
}

/* which pool a site can reach, and the room for one shim in it */
static unsigned char *pool_for(uint64_t site, unsigned char **common)
{
	int i;

	for (i = 0; i < g_npool; i++) {
		uint64_t a = (uint64_t)g_pool[i], b = a + g_pool_cap[i];
		size_t at;

		if (g_pool_used[i] + SHIM_BYTES > g_pool_cap[i])
			continue;
		/* both ends of the pool must be within reach of the site */
		if (!((a > site ? a - site : site - a) < REACH &&
		      (b > site ? b - site : site - b) < REACH))
			continue;
		at = __sync_fetch_and_add(&g_pool_used[i], (size_t)SHIM_BYTES);
		if (at + SHIM_BYTES > g_pool_cap[i])
			continue;
		*common = g_pool[i];
		return g_pool[i] + at;
	}
	return 0;
}

static int imm26(int64_t from, int64_t to, uint32_t *out)
{
	int64_t d = to - from;

	if (d % 4 || d >= (1LL << 27) || d < -(1LL << 27))
		return -1;
	*out = (uint32_t)((d >> 2) & 0x3ffffff);
	return 0;
}

static void put32(unsigned char *p, uint32_t w)
{
	p[0] = (unsigned char)w;
	p[1] = (unsigned char)(w >> 8);
	p[2] = (unsigned char)(w >> 16);
	p[3] = (unsigned char)(w >> 24);
}

static uint32_t get32(const unsigned char *p)
{
	return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) |
		((uint32_t)p[3] << 24);
}

/*
 * The number is a compile-time constant at "movz w8/x8, #N; svc #0": only
 * those with a handler are patched. Any other svc (number computed, or
 * held in a register for a wrapper such as syscall()) is patched
 * unconditionally and judged at run time from x8.
 */

/*
 * Guest signal handlers, behind a wrapper.
 *
 * FreeBSD's Linux layer returns EINVAL from rt_sigreturn for a frame Linux
 * would take: the saved pstate has a mode or DAIF bit set, or the __reserved
 * records are not exactly ESR/FPSIMD ending in a zero record. A program that
 * builds or edits its own frame (Wine and Box64 do) then dies on the return
 * from its handler. The Linux layer returns through its own vdso, whose svc is
 * not in guest text, so the call cannot be patched; the handler can be
 * wrapped instead. Every guest handler is installed as wrap_h(), which runs
 * it and then makes the frame what both kernels accept. A frame that was
 * already acceptable is left alone, so Linux hosts are unaffected.
 */
#define SC_PSTATE_QW 34
static struct { long handler; unsigned long flags; long restorer; unsigned char mask[8]; } g_ga[65];

static void frame_fix(unsigned char *uc, uint64_t daif)
{
	uint64_t *sc = (uint64_t *)(uc + 176);
	unsigned char *res = (unsigned char *)sc + 288;
	uint64_t ps = sc[SC_PSTATE_QW];
	size_t off = 0;
	int ok = 0, n, k;
	unsigned char *fp = 0;

	/* the mode bits must be EL0t and the DAIF bits those the kernel
	 * delivered the signal with (FreeBSD's user mode runs with D set, and
	 * its sigreturn compares them): a handler that switches to another
	 * context (Wine, Box64) leaves the other context's bits */
	if ((ps & 0x3df) != daif) {
		sc[SC_PSTATE_QW] = (ps & ~(uint64_t)0x3df) | daif;
		lf_dbgn("loader: sigreturn: pstate set, was ", (long)ps);
	}
	for (n = 0; n < 32; n++) {
		uint32_t magic, size;

		if ((off & 15) || off + 8 > 4096)
			break;
		magic = *(uint32_t *)(res + off);
		size = *(uint32_t *)(res + off + 4);
		if (off + size > 4096)
			break;
		if (magic == 0) {
			ok = size == 0;
			break;
		}
		if (magic == 0x46508001 && size == 528)
			fp = res + off;
		else if (magic != 0x45535201)
			break;
		if (size == 0)
			break;
		off += size;
	}
	if (ok)
		return;
	lf_dbgn("loader: sigreturn: bad record at ", (long)off);
	lf_dbgn("loader: sigreturn: magic ", (long)*(uint32_t *)(res + off));
	if (fp) {
		if (fp != res)
			for (k = 0; k < 528; k++) {
				unsigned char t = res[k];
				res[k] = fp[k];
				fp[k] = t;
			}
		off = 528;
	} else {
		off = 0;
	}
	for (k = 0; k < 8; k++)
		res[off + k] = 0;
}

static void wrap_h(int sig, void *si, void *uc)
{
	long h = g_ga[sig].handler;
	uint64_t *sc0 = (uint64_t *)((unsigned char *)uc + 176);
	unsigned char *rs0 = (unsigned char *)sc0 + 288;
	uint64_t daif = sc0[34] & 0x3c0;

	lf_dbgn("loader: sig ", sig);
	lf_dbgn("loader: sig pstate before ", (long)sc0[34]);
	lf_dbgn("loader: sig rec0 ", (long)*(uint32_t *)rs0);
	lf_dbgn("loader: sig pc before ", (long)sc0[33]);

	if (h > 1) {
		if (g_ga[sig].flags & 4)
			((void (*)(int, void *, void *))h)(sig, si, uc);
		else
			((void (*)(int))h)(sig);
	}
	lf_dbgn("loader: sig pstate after ", (long)sc0[34]);
	lf_dbgn("loader: sig rec0 after ", (long)*(uint32_t *)rs0);
	lf_dbgn("loader: sig rec0 size ", (long)*(uint32_t *)(rs0 + 4));
	lf_dbgn("loader: sig pc after ", (long)sc0[33]);
	frame_fix((unsigned char *)uc, daif);
}

static int h_sigaction(syscall_frame_t *f, long *res)
{
	int sig = (int)f->a[0];
	struct { long handler; unsigned long flags; long restorer; unsigned char mask[8]; } k;
	const unsigned char *act = (const unsigned char *)f->a[1];
	unsigned char *oact = (unsigned char *)f->a[2];
	size_t i;

	if (sig <= 0 || sig >= 65 || sig == 9 || sig == 19 || f->a[3] != 8)
		return LF_PROCEED;
	if (oact && (g_ga[sig].handler || g_ga[sig].flags)) {
		for (i = 0; i < sizeof(k); i++)
			oact[i] = ((unsigned char *)&g_ga[sig])[i];
		oact = 0;
		if (!act) {
			*res = 0;
			return LF_HANDLED;
		}
	}
	if (!act)
		return LF_PROCEED;
	for (i = 0; i < sizeof(k); i++)
		((unsigned char *)&k)[i] = act[i];
	for (i = 0; i < sizeof(k); i++)
		((unsigned char *)&g_ga[sig])[i] = ((unsigned char *)&k)[i];
	if (k.handler > 1) {
		k.handler = (long)wrap_h;
		k.flags |= 4;
	}
	*res = sys6(SYS_rt_sigaction, sig, (long)&k, (long)oact, 8, 0, 0);
	return LF_HANDLED;
}

int intercept_patch_range2(unsigned char *code, size_t len, int *bare)
{
	static int hooked;

	if (!hooked) {
		hooked = 1;
		handlers_set(SYS_rt_sigaction, h_sigaction, 0);
	}
	int patched = 0, nbare = 0, counted = 0, dync = 0, unreach = 0;
	uint64_t pstart = (uint64_t)code & ~(uint64_t)(PAGE - 1);
	uint64_t pend = ((uint64_t)code + len + PAGE - 1) & ~(uint64_t)(PAGE - 1);
	size_t i;

	if (!has_pool_for((uint64_t)code, len) &&
	    intercept_pool_init((uint64_t)code) < 0)
		return -1;

	if (sys3(SYS_mprotect, (long)pstart, pend - pstart,
		 PROT_READ | PROT_WRITE | PROT_EXEC) < 0)
		return -1;

	for (i = 0; i + 4 <= len; i += 4) {
		unsigned char *site = code + i;
		unsigned char *sh, *common;
		uint32_t b_in, bl, back, m;
		int is_static = 0;
		long nr = 0;

		if (get32(site) != SVC0)
			continue;
		counted++;
		if (i >= 4) {
			m = get32(site - 4);
			/* movz w8/x8, #imm16, no shift */
			if ((m & 0xFFE0001F) == 0x52800008 ||
			    (m & 0xFFE0001F) == 0xD2800008) {
				is_static = 1;
				nr = (m >> 5) & 0xFFFF;
			}
		}
		if (is_static && !handlers_have(nr))
			continue;       /* not virtualized: the real syscall */

		sh = pool_for((uint64_t)site, &common);
		if (!sh || imm26((int64_t)(uintptr_t)site, (int64_t)(uintptr_t)sh, &b_in) < 0 ||
		    imm26((int64_t)(uintptr_t)(sh + 4), (int64_t)(uintptr_t)common, &bl) < 0 ||
		    imm26((int64_t)(uintptr_t)(sh + 12), (int64_t)(uintptr_t)(site + 4), &back) < 0) {
			nbare++;        /* out of reach: left as it was */
			unreach++;
			continue;
		}
		put32(sh + 0, 0xF81F0FFE);                    /* str x30,[sp,#-16]! */
		put32(sh + 4, 0x94000000 | bl);               /* bl  common */
		put32(sh + 8, 0xF84107FE);                    /* ldr x30,[sp],#16 */
		put32(sh + 12, 0x14000000 | back);            /* b   site+4 */
		put32(sh + 16, 0xF84107FE);                   /* ldr x30,[sp],#16 */
		put32(sh + 20, SVC0);                         /* svc #0 */
		{
			uint32_t b2;

			if (imm26((int64_t)(uintptr_t)(sh + 24), (int64_t)(uintptr_t)(site + 4), &b2) < 0) {
				nbare++;   /* GCOVR_EXCL_LINE */
				continue;  /* GCOVR_EXCL_LINE */
			}
			put32(sh + 24, 0x14000000 | b2);      /* b   site+4 */
		}
		put32(sh + 28, 0xD503201F);                   /* nop */
		cache_flush(sh, SHIM_BYTES);
		put32(site, 0x14000000 | b_in);               /* b   shim */
		if (!is_static)
			dync++;
		patched++;
	}
	cache_flush(code, len);

	if (sys3(SYS_mprotect, (long)pstart, pend - pstart,
		 PROT_READ | PROT_EXEC) < 0)
		return -1;

	if (lf_dbg_enabled()) {
		lf_dbgn("loader: sites found ", (long)counted);
		lf_dbgn("loader: sites patched ", (long)patched);
		lf_dbgn("loader: sites bare ", (long)nbare);
		lf_dbgn("loader: sites dyn ", (long)dync);
	}
	if (bare)
		*bare = nbare;
	if (unreach) {
		/* a site we cannot reach would reach the host's kernel unchecked:
		 * say so, and refuse the object, rather than run half-intercepted */
		static const char m[] = "loader: an aarch64 object is too large for the patch "
			"backend's 128 MB branch reach: some syscalls could not be intercepted "
			"(repack with --backend seccomp)\n";
		sys3(SYS_write, 2, (long)m, (long)sizeof(m) - 1);
		return -1;
	}
	return patched;
}

/* the strict variant has nothing to refuse: every site can be patched */

/*
 * The x86_64 patcher asks each object for the start of its functions (from
 * the unwind tables) to tell instructions from data that looks like one.
 * ARM instructions are fixed width and word aligned, so the aarch64 patcher
 * needs no such hint: these answer "none", and the hint argument is ignored.
 */
#include "../ehranges.h"

int intercept_patch_range_h(unsigned char *code, size_t len, int *bare,
	const struct scan_hint *hint)
{
	(void)hint;
	return intercept_patch_range2(code, len, bare);
}

int eh_hint_mem(const unsigned char *phdr, size_t phnum, size_t phentsize,
	uint64_t bias, eh_alloc_fn al, eh_free_fn fr, eh_hint_t *h, size_t *cap)
{
	(void)phdr; (void)phnum; (void)phentsize; (void)bias; (void)al; (void)fr;
	(void)h; (void)cap;
	return -1;
}

void eh_hint_free(eh_hint_t *h, size_t cap, eh_free_fn fr)
{
	(void)h; (void)cap; (void)fr;
}

int eh_hint_load(eh_read_fn rd, void *ctx, eh_alloc_fn al, eh_free_fn fr,
	eh_hint_t *h, size_t *cap)
{
	(void)rd; (void)ctx; (void)al; (void)fr; (void)h; (void)cap;
	return -1;
}

uint64_t eh_vaddr_of(const eh_hint_t *h, uint64_t off)
{
	(void)h; (void)off;
	return ~(uint64_t)0;
}

/* Not there yet for this processor: without a table libraries are searched. */
int intercept_patch_sites(unsigned char *code, size_t len, uint64_t offset, const lf_site_t *sites, uint32_t n)
{
	(void)code;
	(void)len;
	(void)offset;
	(void)sites;
	(void)n;
	return -1;
}
