/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "syscall.h"
#include "../intercept.h"
#include "../scan.h"
#include "../ehranges.h"
#include "../sites.h"
#include "../system.h"

#define PROT_READ 0x1
#define PROT_WRITE 0x2
#define PROT_EXEC 0x4
#define PAGE 4096

void *memcpy(void *, const void *, size_t);
void *memset(void *, int, size_t);

/*
 * The handlers keep path buffers on the stack (an open that resolves links
 * uses some 26 KB), and a site is patched in programs whose threads were
 * given far less: Chromium's helper threads get 29 KB, so a readlinkat there
 * ran off the end of the stack. The trampolines therefore call
 * lf_dispatch_side, which runs the dispatcher on a 64 KB stack taken from
 * a small pool (one bit per stack, taken and given back with lock bts/btr)
 * and falls back to the caller's stack when all are in use. Calls that never
 * return to this frame (exit, exit_group, the clone family, rt_sigreturn)
 * are not switched, so no stack is lost to them.
 */
#define SIDE_STACKS 256
#define SIDE_SIZE 65536
unsigned long lf_side_busy[SIDE_STACKS / 64];
char lf_side_stk[SIDE_STACKS][SIDE_SIZE] __attribute__((aligned(4096)));
long lf_dispatch_side(long nr, void *args);
__asm__(
	".text\n"
	".globl lf_dispatch_side\n"
	".type lf_dispatch_side,@function\n"
	"lf_dispatch_side:\n"
	"	cmpl $60,%edi\n	je lf_dispatch\n"
	"	cmpl $231,%edi\n	je lf_dispatch\n"
	"	cmpl $15,%edi\n	je lf_dispatch\n"
	"	cmpl $56,%edi\n	je lf_dispatch\n"
	"	cmpl $57,%edi\n	je lf_dispatch\n"
	"	cmpl $58,%edi\n	je lf_dispatch\n"
	"	cmpl $435,%edi\n	je lf_dispatch\n"
	"	push %rbp\n	mov %rsp,%rbp\n	push %rbx\n	push %r12\n"
	"	lea lf_side_busy(%rip),%r12\n"
	"	xor %r8d,%r8d\n"
	"1:	mov (%r12,%r8,8),%rax\n	not %rax\n	bsf %rax,%rcx\n	jz 5f\n"
	"	lea (%r12,%r8,8),%rdx\n"
	"	lock btsq %rcx,(%rdx)\n	jc 1b\n"
	"	mov %r8,%rbx\n	shl $6,%rbx\n	add %rcx,%rbx\n"
	"	lea 1(%rbx),%rcx\n	shl $16,%rcx\n	lea lf_side_stk(%rip),%rax\n	add %rax,%rcx\n"
	"	mov %rcx,%rsp\n"
	"	call lf_dispatch\n"
	"	mov %rbp,%rsp\n	sub $16,%rsp\n"
	"	mov %rbx,%rcx\n	shr $6,%rcx\n	lea (%r12,%rcx,8),%rdx\n	and $63,%ebx\n"
	"	lock btrq %rbx,(%rdx)\n"
	"	jmp 4f\n"
	"5:	inc %r8\n	cmp $4,%r8\n	jb 1b\n"
	"	call lf_dispatch\n"
	"4:	pop %r12\n	pop %rbx\n	pop %rbp\n	ret\n"
	".size lf_dispatch_side,.-lf_dispatch_side\n"
);

/*
 * One trampoline per patched site. It saves the six syscall-argument registers,
 * calls lf_dispatch(nr, &args), restores those registers exactly (matching
 * the kernel's syscall contract, which preserves everything but rax/rcx/r11),
 * and returns with the result in rax.
 *
 * The tail recomputes the carry flag from the result exactly as the kernel
 * sets it - set when the call failed, that is when the result is in
 * [-4095, -1] - because FreeBSD's syscall stubs branch on carry rather than
 * comparing the result. On FreeBSD the failing value itself is the positive
 * errno, so the tail also negates it there; a C library handed the negated
 * form reports nonsense ("Unknown error: -2" for a missing file). Linux
 * returns the negative value as it is. The number is IMM32 at +14, the
 * dispatcher at +27.
 */
static const unsigned char BODY[] = {
	0x53,                               /* push rbx                     */
	0x41, 0x51, 0x41, 0x50, 0x41, 0x52, /* push r9; push r8; push r10   */
	0x52, 0x56, 0x57,                   /* push rdx; push rsi; push rdi */
	0x48, 0x89, 0xe6,                   /* mov rsi, rsp   (args*)       */
	0xbf, 0, 0, 0, 0,                   /* mov edi, NR    (@14)         */
	0x48, 0x89, 0xe3,                   /* mov rbx, rsp                 */
	0x48, 0x83, 0xe4, 0xf0,             /* and rsp, -16                 */
	0x48, 0xb8, 0, 0, 0, 0, 0, 0, 0, 0, /* movabs rax, DISPATCH (@27)   */
	0xff, 0xd0,                         /* call rax                     */
	0x48, 0x3d, 0x3d, 0xf0, 0xff, 0xff, /* cmp  $-4095, %rax   (@37)   */
	0x72, 0x09,                         /* jb   clear                  */
	0x48, 0x83, 0xf8, 0x00,             /* cmp  $0, %rax               */
	0x79, 0x03,                         /* jns  clear                  */
	0xf9,                               /* stc                         */
	0xeb, 0x01,                         /* jmp  done                   */
	0xf8,                               /* clear: clc                  */
	0x48, 0x89, 0xdc,                   /* mov rsp, rbx                */
	0x5f, 0x5e, 0x5a,                   /* pop rdi; pop rsi; pop rdx    */
	0x41, 0x5a, 0x41, 0x58, 0x41, 0x59, /* pop r10; pop r8; pop r9      */
	0x5b,                               /* pop rbx                     */
	0xc3,                               /* ret                         */
};
#define BODY_LEN (int)sizeof(BODY)
#define NR_OFF 14
#define DISP_OFF 27

/*
 * The dynamic form: the number is already in %rax when the syscall runs - the
 * kernel's own convention - so the trampoline saves it on the stack, reads it
 * from there into %edi, and dispatches. The result replaces %rax (the number
 * is dead the moment the call is made), so the saved copy is popped into %r11.
 * The stolen tail instructions are appended by make_tramp_dyn before the ret,
 * so they reissue on the restored registers and leave the flags exactly as
 * the guest's next instruction expects them. The saved number lives at
 * 56(%rsp) once eight pushes have run.
 */
static const unsigned char BODY_DYN[] = {
	0x50,                               /* push rax                     */
	0x53,                               /* push rbx                     */
	0x41, 0x51, 0x41, 0x50, 0x41, 0x52, /* push r9; push r8; push r10   */
	0x52, 0x56, 0x57,                   /* push rdx; push rsi; push rdi */
	0x48, 0x89, 0xe6,                   /* mov rsi, rsp   (args*)       */
	0x8b, 0x7c, 0x24, 0x38,             /* mov edi, 56(%rsp) (the nr)   */
	0x48, 0x89, 0xe3,                   /* mov rbx, rsp                 */
	0x48, 0x83, 0xe4, 0xf0,             /* and rsp, -16                 */
	0x48, 0xb8, 0, 0, 0, 0, 0, 0, 0, 0, /* movabs rax, DISPATCH (@27)   */
	0xff, 0xd0,                         /* call rax                     */
	0x48, 0x3d, 0x3d, 0xf0, 0xff, 0xff, /* cmp  $-4095, %rax   (@37)    */
	0x72, 0x09,                         /* jb   clear                   */
	0x48, 0x83, 0xf8, 0x00,             /* cmp  $0, %rax               */
	0x79, 0x03,                         /* jns  clear                   */
	0xf9,                               /* stc                          */
	0xeb, 0x01,                         /* jmp  done                    */
	0xf8,                               /* clear: clc                   */
	0x48, 0x89, 0xdc,                   /* mov rsp, rbx                 */
	0x5f, 0x5e, 0x5a,                   /* pop rdi; pop rsi; pop rdx    */
	0x41, 0x5a, 0x41, 0x58, 0x41, 0x59, /* pop r10; pop r8; pop r9      */
	0x5b,                               /* pop rbx                      */
	0x41, 0x5b,                         /* pop r11 (the saved number)   */
};
#define BODY_DYN_LEN (int)sizeof(BODY_DYN)
#define DYNDISP_OFF 27

/*
 * FreeBSD's stubs move the fourth argument into %r10 before entering the
 * kernel, and that instruction is part of the site we overwrite, so the
 * trampoline does the move itself before it reads the arguments.
 */
static const unsigned char PRE_R10[] = { 0x49, 0x89, 0xca };   /* mov %rcx,%r10 */
#define PRE_R10_LEN (int)sizeof(PRE_R10)

/*
 * Trampoline pools, one per object patched. A 5-byte relative call reaches only
 * +/-2GB, and the loader puts each object wherever it likes - and on FreeBSD a
 * mapping hint is not a promise, so a pool cannot be asked for at a chosen
 * address. Instead the pool is a corner of memory the stub already owns: the
 * tail of the span reserved for the program and the loader, and, for a library,
 * the first page-block of the reservation its loader made (see the virtual
 * mmap). Nothing is mapped MAP_FIXED and nothing is guessed at.
 */
#define POOL_MAX 32
#define POOL_BYTES (64 * 1024)

static unsigned char *g_pool[POOL_MAX];
static size_t g_pool_used[POOL_MAX];
static size_t g_pool_cap[POOL_MAX];
static int g_npool;

/* a 5-byte relative call can reach this far in either direction */
#define REACH 0x7ffff000ULL

/* register memory we own as a pool, and make it executable */
int intercept_pool_claim(uint64_t addr, size_t len)
{
	if (g_npool >= POOL_MAX || len == 0)
		return -1;
	if (sys3(SYS_mprotect, (long)addr, (long)len,
		 PROT_READ | PROT_WRITE | PROT_EXEC) < 0)
		return -1;
	g_pool[g_npool] = (unsigned char *)addr;
	g_pool_used[g_npool] = 0;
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
		uint64_t at = (near_addr + 0x1000000 + (uint64_t)attempt * 0x20000000)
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
		/* make coverage: the kernel put it out of reach of the hint */
		sys2(SYS_munmap, m, POOL_BYTES);   /* GCOVR_EXCL_LINE */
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

/*
 * Only the calls the virtual filesystem actually rewrites are patched; every
 * other syscall an object makes is left as the object wrote it, so the rest of
 * a program's system calls run exactly as they did before. A syscall with a
 * handler is a syscall we virtualize: the handler table is the only place that
 * says so, and resetting it stops the patching along with it.
 */
static int wanted(long nr)
{
	return handlers_have(nr);
}

/* take len bytes from a pool the 5-byte call can reach; the atomic step
 * means two threads patching at once each get their own space */
static unsigned char *pool_take(int len, uint64_t code)
{
	int i;

	for (i = 0; i < g_npool; i++) {
		uint64_t a = (uint64_t)g_pool[i], b = a + g_pool_cap[i];
		size_t at;

		if (g_pool_used[i] + len > g_pool_cap[i])
			continue;
		if (!(b + REACH > code && a < code + REACH))
			continue;
		at = __sync_fetch_and_add(&g_pool_used[i], (size_t)len);
		/* make coverage: another thread took the last of it in between */
		if (at + len > g_pool_cap[i])
			continue;   /* GCOVR_EXCL_LINE */
		return g_pool[i] + at;
	}
	return 0;
}

static unsigned char *make_tramp(uint32_t nr, int with_r10, uint64_t code,
	const unsigned char *mid, int midlen, int *far)
{
	int skip;
	int len;
	uint64_t disp = (uint64_t)(void *)lf_dispatch_side;
	unsigned char *t;

	if (midlen < 0)
		midlen = 0;
	skip = (with_r10 ? PRE_R10_LEN : 0) + midlen;
	len = BODY_LEN + skip;

	/* only a pool the 5-byte call can actually reach */
	t = pool_take(len, code);
	if (!t)
		return t;
	/* the copied register operations run first, so the argument
	 * frame is read with the state the original syscall saw */
	if (midlen > 0) {
		size_t at = 0, n, rip;

		memcpy(t, mid, (size_t)midlen);
		/* a rip-relative lea computes from where it runs: re-aim it from
		 * the copy at the same target; a target the copy cannot reach
		 * leaves the site as it was */
		while (at < (size_t)midlen &&
		       (n = lf_x86_mid_op_len(mid + at, (size_t)midlen - at, &rip)) > 0) {
			if (rip & (LF_MID_RSP8 | LF_MID_RSP32)) {
				if (rip & LF_MID_RSP8) {
					t[at + (rip & 0xfff)] = (unsigned char)(mid[at + (rip & 0xfff)] + 8);
				} else {
					int32_t d;

					memcpy(&d, mid + at + (rip & 0xfff), 4);
					d += 8;
					memcpy(t + at + (rip & 0xfff), &d, 4);
				}
			} else if (rip) {
				int32_t d;
				int64_t nd;

				memcpy(&d, mid + at + rip, 4);
				nd = (int64_t)d + (int64_t)((uint64_t)mid - (uint64_t)t);
				if (nd != (int32_t)nd) {
					*far = 1;
					return 0;
				}
				d = (int32_t)nd;
				memcpy(t + at + rip, &d, 4);
			}
			at += n;
		}
	}
	if (with_r10)
		memcpy(t + midlen, PRE_R10, PRE_R10_LEN);
	memcpy(t + skip, BODY, BODY_LEN);
	t[skip + NR_OFF + 0] = nr & 0xff;
	t[skip + NR_OFF + 1] = (nr >> 8) & 0xff;
	t[skip + NR_OFF + 2] = (nr >> 16) & 0xff;
	t[skip + NR_OFF + 3] = (nr >> 24) & 0xff;
	memcpy(t + skip + DISP_OFF, &disp, 8);
	return t;
}

/* the dynamic form: the whole body plus the stolen tail instructions and
 * the ret that ends it. A stolen tail that closes with a ret (a DYN_RET
 * site) makes its own return: the drop first discards the frame the
 * redirect's call pushed, so the ret and every pop in the tail see exactly
 * the stack the original syscall left behind. */
static unsigned char *make_tramp_dyn(uint64_t code, const unsigned char *pre, int pre_len,
	const unsigned char *stolen, int stolen_len, int ret_tail)
{
	int drop = ret_tail ? 4 : 0;
	int len = pre_len + BODY_DYN_LEN + drop +
		(stolen_len > 0 ? stolen_len : 0) + (ret_tail ? 0 : 1);
	uint64_t disp = (uint64_t)(void *)lf_dispatch_side;
	unsigned char *t;

	t = pool_take(len, code);
	if (!t)
		return t;
	/* the register copy that gave %rax its number, run first (it is part of
	 * the site, which the call replaces) */
	if (pre_len > 0) {
		size_t at = 0, n, fix;

		memcpy(t, pre, (size_t)pre_len);
		/* an %rsp displacement in a copy sees the return address the call
		 * pushed */
		while (at < (size_t)pre_len &&
		       (n = lf_x86_pre_op_len(pre + at, (size_t)pre_len - at, &fix)) > 0) {
			if (fix)
				t[at + fix] = (unsigned char)(pre[at + fix] + 8);
			at += n;
		}
	}
	memcpy(t + pre_len, BODY_DYN, BODY_DYN_LEN);
	if (drop) {
		t[pre_len + BODY_DYN_LEN + 0] = 0x48;
		t[pre_len + BODY_DYN_LEN + 1] = 0x83;
		t[pre_len + BODY_DYN_LEN + 2] = 0xc4;
		t[pre_len + BODY_DYN_LEN + 3] = 0x08;   /* add rsp, 8 */
	}
	if (stolen_len > 0)
		memcpy(t + pre_len + BODY_DYN_LEN + drop, stolen, (size_t)stolen_len);
	if (!ret_tail)
		t[pre_len + BODY_DYN_LEN + drop + (stolen_len > 0 ? stolen_len : 0)] = 0xc3;
	memcpy(t + pre_len + DYNDISP_OFF, &disp, 8);
	return t;
}

/*
 * Patch every site in the range whose syscall the virtual filesystem handles
 * and report through *bare how many sites were left alone: a bare site carries
 * no readable syscall number, so it keeps issuing the real syscall, and whether
 * that is acceptable is the caller's decision.
 *
 * The range is scanned in windows, so an object of any size works: the window
 * stops after a batch of sites and the scan resumes just past the last site
 * handled, with enough lookback that a site whose number rides on bytes in
 * front of it is still seen whole. A patched site never reappears - its bytes
 * are the relative call now - and an unpatched one whose bytes re-enter the
 * overlap is told apart from a fresh site by the position of its syscall
 * instruction: at every site that instruction sits len-2 bytes into the
 * pattern, so a re-found site ends inside the previous window while a new one
 * begins at or after its end.
 */
#define SCAN_BATCH 2048
#define NR_TAB 1024

/* a site is at most 7 + 20 = 27 bytes (b8 + imm32 + 20 ops + syscall); the
 * window resume goes back this far so a pattern that spans the boundary is
 * still classified from its whole form */
#define LOOKBACK 27

/* the alignment-padding decoder behind a ret-tailed site is the scanner's
 * shared one (see scan.h) */

typedef struct {
	int patched, bare, dyn;
	int of[NR_TAB];
} count_t;

/* leads one system call, found at code + at, to the loader */
static int patch_site(unsigned char *code, size_t len, size_t at, const scan_site_t *s, count_t *count)
{
	unsigned char *site;
	unsigned char *t;
	const unsigned char *mid;
	int with_r10, midlen, far;
	int32_t rel;
	size_t q;
	uint32_t nr = s->nr;
	uint8_t kind = s->kind;

	if (kind == SCAN_SITE_DYN || kind == SCAN_SITE_DYN_RET) {
		int ret_tail = kind == SCAN_SITE_DYN_RET;
		size_t pad = 0;

		/* every number passes through the dispatcher:
		 * serviced where one is hooked, re-issued as the
		 * real syscall everywhere else - so nothing the
		 * scan cannot name is exempt */
		if (ret_tail && s->len < 5) {
			/* the stolen ret closes the site right
			 * where the syscall ended, so the
			 * five-byte call reaches one byte
			 * beyond it: allowed only inside whole
			 * alignment padding, overwritten with
			 * one-byte nops */
			pad = lf_x86_pad_nop_len(code + at + s->len,
				len - at - (size_t)s->len);
			/* the scanner hands out such a site
			 * only with padding behind it */
			if (pad < 5 - (size_t)s->len) {
				count->bare++;
				return 0;
			}
		}
		t = make_tramp_dyn((uint64_t)(code + at), code + at, s->pre,
			code + at + s->pre + 2,
			(int)s->len - 2 - s->pre, ret_tail);
		if (!t && g_npool < POOL_MAX &&
		    intercept_pool_init((uint64_t)(code + at)) == 0)
			t = make_tramp_dyn((uint64_t)(code + at), code + at, s->pre,
				code + at + s->pre + 2,
				(int)s->len - 2 - s->pre, ret_tail);
		if (!t) {
			return -1;
		}
		site = code + at;
		rel = (int32_t)((long)t - ((long)site + 5));
		site[0] = 0xe8;
		site[1] = rel & 0xff;
		site[2] = (rel >> 8) & 0xff;
		site[3] = (rel >> 16) & 0xff;
		site[4] = (rel >> 24) & 0xff;
		for (q = 5; q < s->len + pad; q++)
			site[q] = 0x90;
		count->patched++;
		count->dyn++;
		return 0;
	}
	if (kind == SCAN_SITE_BARE || !wanted((long)nr)) {
		lf_dbgn("loader: bare site at ", (long)(code + at));
		lf_dbgn("loader:   kind ", (long)kind);
		count->bare++;
		return 0;
	}
	site = code + at;
	if (kind == SCAN_SITE_MOV_ALT) {
		with_r10 = 0;
		mid = code + at + 5;
		midlen = (int)s->len - 7;   /* len = 7 + m */
		if (midlen < 0)
			midlen = 0;
	} else {
		with_r10 = kind == SCAN_SITE_MOV_R10 ||
			kind == SCAN_SITE_MOVQ_RAX;
		mid = 0;
		midlen = 0;
	}
	far = 0;
	t = make_tramp(s->nr, with_r10, (uint64_t)site, mid, midlen, &far);
	if (!t && !far && g_npool < POOL_MAX &&
	    intercept_pool_init((uint64_t)site) == 0)
		t = make_tramp(s->nr, with_r10, (uint64_t)site, mid, midlen, &far);
	if (!t && far) {
		lf_dbgn("loader: site out of reach at ", (long)site);
		count->bare++;
		return 0;
	}
	if (!t) {
		return -1;
	}
	rel = (int32_t)((long)t - ((long)site + 5));
	site[0] = 0xe8;
	site[1] = rel & 0xff;
	site[2] = (rel >> 8) & 0xff;
	site[3] = (rel >> 16) & 0xff;
	site[4] = (rel >> 24) & 0xff;
	memset(site + 5, 0x90, s->len - 5);
	if (nr < NR_TAB)
		count->of[nr]++;
	count->patched++;
	return 0;
}

/* The same for calls whose places are known (see sites.h); at each there has
 * to be one, or the table belongs to another file. */
int intercept_patch_sites(unsigned char *code, size_t len, uint64_t offset, const lf_site_t *sites, uint32_t n)
{
	uint64_t pstart = (uint64_t)code & ~(uint64_t)(PAGE - 1);
	uint64_t pend = ((uint64_t)code + len + PAGE - 1) & ~(uint64_t)(PAGE - 1);
	count_t count;
	uint32_t i;

	memset(&count, 0, sizeof(count));
	if ((!has_pool_for((uint64_t)code, len) && intercept_pool_init((uint64_t)code) < 0) ||
	    sys3(SYS_mprotect, (long)pstart, pend - pstart, PROT_READ | PROT_WRITE | PROT_EXEC) < 0) {
		return -1;
	}
	for (i = 0; i < n; i++) {
		scan_site_t s;
		size_t at = (size_t)(sites[i].offset - offset), k;
		int here = 0;

		if (sites[i].offset < offset || at >= len) {
			continue;
		}
		s.offset = at;
		s.nr = sites[i].nr;
		s.kind = sites[i].kind;
		s.len = sites[i].len;
		s.pre = sites[i].pre;
		for (k = 0; k + 1 < s.len && at + k + 1 < len; k++) {
			here |= code[at + k] == 0x0f && code[at + k + 1] == 0x05;
		}
		if (!here || patch_site(code, len, at, &s, &count) < 0) {
			return -1;
		}
	}
	return sys3(SYS_mprotect, (long)pstart, pend - pstart, PROT_READ | PROT_EXEC) < 0 ? -1 : count.patched;
}

int intercept_patch_range_h(unsigned char *code, size_t len, int *bare, const scan_hint_t *hint)
{
	scan_site_t sites[SCAN_BATCH];
	int counted = 0;
	count_t count;
	uint64_t pstart = (uint64_t)code & ~(uint64_t)(PAGE - 1);
	uint64_t pend = ((uint64_t)code + len + PAGE - 1) & ~(uint64_t)(PAGE - 1);
	size_t base = 0;     /* byte offset the next window starts at */
	size_t seen_to = 0;  /* end of a site already handled */
	int k;

	if (!has_pool_for((uint64_t)code, len) &&
	    intercept_pool_init((uint64_t)code) < 0)
		return -1;

	memset(&count, 0, sizeof(count));

	if (sys3(SYS_mprotect, (long)pstart, pend - pstart,
		 PROT_READ | PROT_WRITE | PROT_EXEC) < 0)
		return -1;

	do {
		scan_hint_t win;
		int found, n, i;

		if (hint) {
			win = *hint;
			win.vbase += base;
		}
		found = scan_x86_64_h(code + base, len - base, sites, SCAN_BATCH, hint ? &win : 0);
		n = found < SCAN_BATCH ? found : SCAN_BATCH;

		counted += found;
		for (i = 0; i < n; i++) {
			size_t at = base + (size_t)sites[i].offset;
			size_t syss = at + sites[i].len - 2;   /* the syscall instruction */ /* (for a DYN site it ends the pre, the syscall and the stolen tail: syss is only used for overlap) */

			if (syss < seen_to)
				continue;   /* re-found in the overlap: handled */
			seen_to = syss + 2;

			if (patch_site(code, len, at, &sites[i], &count) < 0) {
				sys3(SYS_mprotect, (long)pstart, pend - pstart, PROT_READ | PROT_EXEC);
				return -1;
			}
		}
		if (found <= SCAN_BATCH)
			break;   /* the scan saw everything from base */
		/* the batch was full: resume past everything handled, with
		 * lookback so multi-instruction sites are seen whole */
		base = seen_to > LOOKBACK && seen_to - LOOKBACK > base ? seen_to - LOOKBACK : base + 1;
	} while (base < len);

	if (sys3(SYS_mprotect, (long)pstart, pend - pstart,
		 PROT_READ | PROT_EXEC) < 0)
		return -1;

	if (lf_dbg_enabled()) {
		lf_dbgn("loader: sites found ", (long)counted);
		lf_dbgn("loader: sites patched ", (long)count.patched);
		lf_dbgn("loader: sites bare ", (long)count.bare);
		lf_dbgn("loader: sites dyn ", (long)count.dyn);
		for (k = 0; k < NR_TAB; k++)
			if (count.of[k]) {
				lf_dbgn("loader: patched nr ", (long)k);
				lf_dbgn("loader:   count ", (long)count.of[k]);
			}
	}

	if (bare)
		*bare = count.bare;
	return count.patched;
}

int intercept_patch_range2(unsigned char *code, size_t len, int *bare)
{
	return intercept_patch_range_h(code, len, bare, 0);
}

/* strict variant: refuse the whole range if any bare site is present */
int intercept_patch_range(unsigned char *code, size_t len)
{
	scan_site_t sites[SCAN_BATCH];
	size_t base = 0, seen_to = 0;

	for (;;) {
		int found = scan_x86_64(code + base, len - base, sites, SCAN_BATCH);
		int n = found < SCAN_BATCH ? found : SCAN_BATCH;
		int i;

		for (i = 0; i < n; i++) {
			size_t syss = base + (size_t)sites[i].offset + sites[i].len - 2;

			if (syss < seen_to)
				continue;
			seen_to = syss + 2;
			if (sites[i].kind == SCAN_SITE_BARE)
				return -1;
		}
		if (found <= SCAN_BATCH)
			break;
		base = seen_to > LOOKBACK && seen_to - LOOKBACK > base ? seen_to - LOOKBACK : base + 1;
	}
	return intercept_patch_range2(code, len, 0);
}
