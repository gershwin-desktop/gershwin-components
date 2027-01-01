/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include <elf.h>
#include "stack.h"

/*
 * AT_RANDOM and AT_EXECFN are Linux's own auxiliary vector entries; where the
 * kernel has no such entry there is nothing to point anywhere.
 */

static size_t s_len(const char *s)
{
	size_t n = 0;
	while (s[n])
		n++;
	return n;
}

/* one word of the initial stack: the guest ABI's pointer/word size */
typedef uint64_t stackword_t;

static stackword_t word_of(uint64_t v)
{
	return (stackword_t)v;
}

/*
 * As many arguments and environment entries as the kernel let through: the
 * sizes are measured first and nothing is written unless all of it fits, so
 * a list too long for the region is refused instead of written past its end.
 */
uintptr_t stack_build(unsigned char *region, size_t region_sz,
	int argc, char *const argv[], char *const envp[],
	const lf_auxv_t *aux, int naux, const unsigned char random16[16])
{
	unsigned char *top = region + region_sz;
	unsigned char *p = top;
	uintptr_t random_addr = 0, execfn_addr = 0;
	size_t nenv = 0, strings = random16 ? 16 : 0, vec_bytes, i, j;
	uintptr_t sp;
	stackword_t *w, *wargv, *wenv;

	(void)random_addr;
	(void)execfn_addr;
	if (argc < 0)
		return 0;
	for (i = 0; i < (size_t)argc; i++)
		strings += s_len(argv[i]) + 1;
	for (nenv = 0; envp && envp[nenv]; nenv++)
		strings += s_len(envp[nenv]) + 1;
	vec_bytes = (1 + ((size_t)argc + 1) + (nenv + 1) + ((size_t)naux + 1) * 2)
		* sizeof(stackword_t);
	if (strings + vec_bytes + 16 > region_sz)
		return 0;

	/* integer vectors, sized so argc lands on a 16-byte boundary; the
	 * strings, top-down above them: 16 random bytes, then argv and env */
	sp = ((uintptr_t)top - strings - vec_bytes) & ~(uintptr_t)15;
	w = (stackword_t *)sp;
	*w++ = word_of((uint64_t)argc);
	wargv = w;
	w += argc + 1;
	wenv = w;
	w += nenv + 1;
	if (random16) {
		p -= 16;
		for (i = 0; i < 16; i++)
			p[i] = random16[i];
		random_addr = (uintptr_t)p;
	}
	for (i = 0; i < (size_t)argc; i++) {
		size_t l = s_len(argv[i]) + 1;

		p -= l;
		for (j = 0; j < l; j++)
			p[j] = (unsigned char)argv[i][j];
		wargv[i] = word_of((uint64_t)(uintptr_t)p);
		if (i == 0)
			execfn_addr = (uintptr_t)p;
	}
	wargv[argc] = 0;
	for (i = 0; i < nenv; i++) {
		size_t l = s_len(envp[i]) + 1;

		p -= l;
		for (j = 0; j < l; j++)
			p[j] = (unsigned char)envp[i][j];
		wenv[i] = word_of((uint64_t)(uintptr_t)p);
	}
	wenv[nenv] = 0;
	for (i = 0; i < (size_t)naux; i++) {
		uint64_t val = aux[i].val;
#ifdef AT_RANDOM
		if (aux[i].type == AT_RANDOM && random_addr)
			val = random_addr;
#endif
#ifdef AT_EXECFN
		else if (aux[i].type == AT_EXECFN && val == 0)
			val = execfn_addr;
#endif
		*w++ = word_of(aux[i].type);
		*w++ = word_of(val);
	}
	*w++ = word_of((uint64_t)AT_NULL);
	*w++ = 0;
	return sp;
}
