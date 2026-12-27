/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include <stddef.h>

/* One field: where our declaration has it and where the real header does. */
typedef struct
{
  const char *name;
  size_t ours;
  size_t theirs;
} LayoutField;

/* The compared fields, or NULL where the library's headers are missing. */
const LayoutField *VNCLayoutFields(size_t *count);
const LayoutField *RDPLayoutFields(size_t *count);
