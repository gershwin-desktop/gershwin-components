/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * What sort of thing a file is, by its name, in the handful of groups a
 * person thinks in: documents, pictures, music, movies, applications,
 * archives and disk images, and everything else.
 */

#ifndef STKind_h
#define STKind_h

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    ST_KIND_DOCUMENTS = 0,
    ST_KIND_PICTURES,
    ST_KIND_MUSIC,
    ST_KIND_MOVIES,
    ST_KIND_APPS,
    ST_KIND_ARCHIVES,
    ST_KIND_OTHER,
    ST_KIND_COUNT
} st_kind;

/* The kind of a file from its name; "executable" is nonzero for a program
 * file.  A folder whose name ends in ".app" counts as an application;
 * other folders are ST_KIND_OTHER. */
st_kind st_kind_for_name(const char *name, size_t len, int is_folder, int executable);

#ifdef __cplusplus
}
#endif

#endif /* STKind_h */
