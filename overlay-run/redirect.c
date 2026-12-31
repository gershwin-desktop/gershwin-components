/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "redirect.h"

int ov_map_parse(struct ov_map *map, char *spec)
{
	char *p = spec;

	map->n = 0;
	for (;;) {
		if (map->n == OV_MAPS || *p != '/')
			return -1;
		map->from[map->n] = p;
		while (*p && *p != '=' && *p != ':')
			p++;
		if (*p != '=' || p[1] != '/')
			return -1;
		*p++ = 0;
		map->to[map->n++] = p;
		while (*p && *p != ':')
			p++;
		if (!*p)
			return 0;
		*p++ = 0;
	}
}

static int redirect_one(const char *path, const char *from, const char *to,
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

int ov_redirect(const struct ov_map *map, const char *path, char *out,
	size_t cap)
{
	int i, r;

	for (i = 0; i < map->n; i++) {
		r = redirect_one(path, map->from[i], map->to[i], out, cap);
		if (r != 0)
			return r;
	}
	return 0;
}
