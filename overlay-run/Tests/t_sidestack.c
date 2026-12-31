/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * A call that leaves the thread, or returns a second time, must be made on the
 * caller's stack; every other one gets the larger stack of the loader.
 */

#include <stdint.h>
#include <stdio.h>

long ov_dispatch_side(long nr, void *args);
long ov_dispatch(long nr, long *args);

static uintptr_t seen;

long ov_dispatch(long nr, long *args)
{
	volatile char here = 0;

	(void)args;
	seen = (uintptr_t)&here;
	return nr;
}

int main(void)
{
	/* exit, fork, vfork and the like, by the numbers of each kernel */
	static const long own[] = {
#ifdef __linux__
		15, 56, 57, 58, 60, 231, 435
#else
		1, 2, 66, 251, 417, 421, 422, 431, 518
#endif
	};
	long args[6] = { 0 };
	volatile char here = 0;
	uintptr_t stack = (uintptr_t)&here;
	int failed = 0;
	size_t i;

	for (i = 0; i < sizeof(own) / sizeof(own[0]); i++) {
		ov_dispatch_side(own[i], args);
		if (stack - seen > 4096) {
			printf("FAIL call %ld leaves the caller's stack\n", own[i]);
			failed = 1;
		}
	}
	ov_dispatch_side(9999, args);
	if (stack - seen <= 4096) {
		printf("FAIL an ordinary call stays on the caller's stack\n");
		failed = 1;
	}
	if (!failed) {
		printf("PASSED\n");
	}
	return failed;
}
