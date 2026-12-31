/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef OV_INTERCEPT_H
#define OV_INTERCEPT_H

#include <stdint.h>
#include <stddef.h>

#define OV_NR_MAX 1024

/* the one dispatcher every patched site funnels into */
long ov_dispatch(long nr, long *args);

/* is this one answered? (a handler is what makes it so) */
int handlers_have(long nr);

/*
 * Scan an executable memory range for static syscall sites and redirect the
 * ones whose syscall is answered through a generated trampoline into
 * ov_dispatch. The range must be the object's own loaded text. Returns the
 * number of sites patched, or -1 on failure; through *bare it reports how many
 * sites were left as they were, either because their syscall number could not
 * be read or because their syscall is not answered. Trampolines are drawn
 * from a pool mapped within reach of the range.
 */
struct scan_hint;
/* hint says where the functions are (ehranges.h), or is 0 */
int intercept_patch_range_h(unsigned char *code, size_t len, int *bare,
	const struct scan_hint *hint);

/*
 * A pool of trampolines must be within reach of the patched code, which on a
 * system that only loads objects at a randomized address means it has to live
 * in memory the loader already owns rather than at a chosen one. The loader of
 * every object reserves its address space before filling it; that reservation
 * is claimed here and the caller hands the guest the address just past it.
 */
#define INTERCEPT_POOL_BYTES 65536
int intercept_pool_claim(uint64_t addr, size_t len);
int intercept_pool_init(uint64_t near_addr);

#endif
