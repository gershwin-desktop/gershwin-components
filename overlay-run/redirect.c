/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "redirect.h"

int ov_redirect(const char *path, const char *from, const char *to,
	char *out, size_t cap)
{
	size_t i = 0, n = 0;

	while (from[i]) {
		if (path[i] != from[i])
			return 0;
		i++;
	}
	if (path[i] && path[i] != '/')
		return 0;
	while (*to) {
		if (n + 1 >= cap)
			return -1;
		out[n++] = *to++;
	}
	for (; path[i]; i++) {
		if (n + 1 >= cap)
			return -1;
		out[n++] = path[i];
	}
	out[n] = 0;
	return 1;
}
