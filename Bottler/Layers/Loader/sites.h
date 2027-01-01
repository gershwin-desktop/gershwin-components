/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Where the libraries of a finished folder tree call the kernel, so that no
 * program has to search them for it. list-sites writes the table once, when the
 * tree is complete; the libraries themselves stay as they are.
 *
 * header, then one lf_library_t for each file in the order of their keys, then
 * all sites. All numbers are in the order of the processor.
 */
#ifndef LF_SITES_H
#define LF_SITES_H

#include <stdint.h>

#define LF_SITES_MAGIC 0x3153455449534c46ULL   /* "FLSITES1" */

typedef struct {
	uint64_t magic;
	uint32_t libraries, sites;
} lf_sites_t;

typedef struct {
	uint64_t key;           /* of the path below the folder of the table */
	uint64_t size;          /* of the file */
	uint32_t first, count;  /* its sites */
} lf_library_t;

typedef struct {
	uint32_t offset;        /* in the file */
	uint16_t nr;
	uint8_t kind, len, pre, unused[3];
} lf_site_t;

static inline uint64_t lf_sites_key(const char *path)
{
	uint64_t h = 0xcbf29ce484222325ULL;

	while (*path) {
		h = (h ^ (unsigned char)*path++) * 0x100000001b3ULL;
	}
	return h;
}

int intercept_patch_sites(unsigned char *code, size_t len, uint64_t offset, const lf_site_t *sites, uint32_t n);

#endif
