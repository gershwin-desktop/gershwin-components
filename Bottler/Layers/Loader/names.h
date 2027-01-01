/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The Linux compatibility of a BSD may show a folder of the computer a second
 * time below its own folder (/Local also as /compat/linux/Local), and the
 * system then names open files there, whichever name they were opened by. The
 * layers are described by the computer's names, so such names are turned back.
 */

#ifndef LF_NAMES_H
#define LF_NAMES_H

#include <stddef.h>

/* the length of what kernel has in front of root, 0 when it has nothing */
static inline size_t lf_prefix_of(const char *kernel, const char *root)
{
	size_t k = 0, r = 0, i;

	while (kernel[k]) {
		k++;
	}
	while (root[r]) {
		r++;
	}
	if (k <= r) {
		return 0;
	}
	for (i = 0; i < r; i++) {
		if (kernel[k - r + i] != root[i]) {
			return 0;
		}
	}
	return k - r;
}

/*
 * Removes the first n bytes of prefix from name, but only below the top folder
 * of root: what else is below the prefix is a file of the Linux folder itself.
 */
static inline void lf_strip_prefix(char *name, const char *prefix, size_t n, const char *root)
{
	size_t i, top = 1;

	if (!n) {
		return;
	}
	for (i = 0; i < n; i++) {
		if (name[i] != prefix[i]) {
			return;
		}
	}
	while (root[top] && root[top] != '/') {
		top++;
	}
	for (i = 0; i < top; i++) {
		if (name[n + i] != root[i]) {
			return;
		}
	}
	if (name[n + top] != '/' && name[n + top] != 0) {
		return;
	}
	for (i = 0; (name[i] = name[n + i]) != 0; i++) {
	}
}

#endif
