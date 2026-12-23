/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef LF_STACK_H
#define LF_STACK_H

#include <stdint.h>
#include <stddef.h>

typedef struct {
	uint64_t type;
	uint64_t val;
} lf_auxv_t;

/*
 * Build a System V initial process stack inside region[0..region_sz), filling
 * from the top as the kernel does: argc, argv pointers, NULL, envp, NULL, the
 * auxv pairs terminated by AT_NULL, then the string data and a 16-byte random
 * block the pointers refer into. The returned sp (an address inside region) is
 * 16-byte aligned and points at argc, ready to hand to the program entry.
 *
 * Two aux entries are resolved here because only the builder knows the final
 * addresses: an AT_RANDOM entry is pointed at the 16 bytes copied from random16,
 * and an AT_EXECFN entry with val 0 is pointed at the placed argv[0] string.
 * Returns 0 if the content does not fit.
 */
uintptr_t stack_build(unsigned char *region, size_t region_sz,
	int argc, char *const argv[], char *const envp[],
	const lf_auxv_t *aux, int naux, const unsigned char random16[16]);

#endif
