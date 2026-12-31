/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include <stdio.h>

#include "../ehranges.h"

static int failed;

static void check(const char *what, int ok)
{
	if (!ok) {
		printf("FAILED: %s\n", what);
		failed = 1;
	}
}

int main(void)
{
	eh_rng_t whole[] = { { 0x1000, 0x1800 }, { 0x1810, 0x2000 } };
	eh_rng_t few[] = { { 0x1000, 0x1040 }, { 0x5000, 0x9000 } };
	eh_hint_t h = { 0 };

	h.rng = whole;
	h.n = 2;
	check("tables over nearly all of the code are used",
		eh_hint_describes(&h, 0x1000, 0x1000));
	h.rng = few;
	check("tables over a few functions are not",
		!eh_hint_describes(&h, 0x1000, 0x1000));
	h.n = 0;
	check("no tables are not", !eh_hint_describes(&h, 0x1000, 0x1000));
	if (!failed)
		printf("PASSED\n");
	return failed;
}
