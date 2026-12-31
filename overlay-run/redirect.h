/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef OV_REDIRECT_H
#define OV_REDIRECT_H

#include <stddef.h>

/*
 * 1 and the new name in out when path is from or lies below it, 0 when it is
 * elsewhere, -1 when the new name does not fit in cap bytes.
 */
int ov_redirect(const char *path, const char *from, const char *to,
	char *out, size_t cap);

#endif
