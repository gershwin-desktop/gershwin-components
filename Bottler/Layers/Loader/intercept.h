/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef LF_INTERCEPT_H
#define LF_INTERCEPT_H

#include <stdint.h>
#include <stddef.h>

/*
 * Syscall arguments as the kernel receives them on x86_64: a1..a6 map to
 * rdi, rsi, rdx, r10, r8, r9. A before hook may rewrite them, service the
 * call itself, and signal whether the real syscall should still run. An after
 * hook may rewrite the return value.
 */
typedef struct {
	long nr;
	long a[6];
} syscall_frame_t;

#define LF_PROCEED 0   /* run the real syscall after the before hook */
#define LF_HANDLED 1   /* before hook produced the result; skip the kernel */

typedef int (*before_fn)(syscall_frame_t *f, long *result);
typedef long (*after_fn)(syscall_frame_t *f, long result);

typedef struct {
	before_fn before;
	after_fn after;
} handler_t;

#define LF_NR_MAX 1024

/* the one dispatcher every patched site funnels into */
long lf_dispatch(long nr, long *args);

/* handler table management */
void handlers_reset(void);
void handlers_set(long nr, before_fn before, after_fn after);
void handlers_trace(int on);

/* is this one virtualized? (a handler is what makes it so) */
int handlers_have(long nr);

/*
 * Scan an executable memory range for static syscall sites and redirect the
 * ones whose syscall is virtualized through a generated trampoline into
 * lf_dispatch. The range must be the object's own loaded text. Returns the
 * number of sites patched, or -1 on failure; through *bare it reports how many
 * sites were left as they were, either because their syscall number could not
 * be read or because their syscall is not virtualized. Trampolines are drawn
 * from a pool mapped within reach of the range.
 */
int intercept_patch_range(unsigned char *code, size_t len);
int intercept_patch_range2(unsigned char *code, size_t len, int *bare);
struct scan_hint;
/* the same, told where the functions are (ehranges.h) */
int intercept_patch_range_h(unsigned char *code, size_t len, int *bare,
	const struct scan_hint *hint);

/*
 * A pool of trampolines must be within reach of the patched code, which on a
 * system that only loads objects at a randomized address means it has to live
 * in memory the stub already owns rather than at a chosen one. The loader of
 * every object reserves its address space before filling it; that reservation
 * is claimed here and the caller hands the guest the address just past it.
 */
#define INTERCEPT_POOL_BYTES 65536
int intercept_pool_claim(uint64_t addr, size_t len);
int intercept_pool_init(uint64_t near_addr);
int seccomp_install(uint64_t stub_base);

#endif
