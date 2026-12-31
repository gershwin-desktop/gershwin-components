/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef OV_REDIRECT_H
#define OV_REDIRECT_H

#include <stddef.h>

#define OV_MAPS 8

struct ov_map {
	int n;
	const char *from[OV_MAPS], *to[OV_MAPS];
};

/*
 * Reads FROM=TO[:FROM=TO...] of absolute folders, cutting spec apart in
 * place. -1 when it is not that or names more than OV_MAPS folders.
 */
int ov_map_parse(struct ov_map *map, char *spec);

/*
 * 1 and the new name in out when path is one of the FROM folders or lies below
 * it, 0 when it is elsewhere, -1 when the new name does not fit in cap bytes.
 */
int ov_redirect(const struct ov_map *map, const char *path, char *out,
	size_t cap);

#endif
