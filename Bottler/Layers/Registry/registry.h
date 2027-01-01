/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * Registries in the text form that Wine keeps them in, and the differences
 * between two of them in the same form: a removed value reads "name"=- and a
 * removed key [-key]. A full registry is a base with differences applied one
 * after the other; what a program changed is the difference of the full one and
 * the same without the last.
 *
 * Keys and values are compared without regard to ASCII case, as Windows does.
 * The time of a key is kept but never compared: it changes when nothing else
 * does.
 *
 * A function that fails returns NULL or -1 and says why in *error, which never
 * has to be freed. Nothing here is shared between threads but by the caller.
 */
#ifndef LR_REGISTRY_H
#define LR_REGISTRY_H

#include <stddef.h>
#include <stdio.h>

typedef struct lr_registry lr_registry_t;

lr_registry_t *lr_parse(const char *text, size_t length, const char **error);
lr_registry_t *lr_read(const char *path, const char **error);
void lr_free(lr_registry_t *r);

/* base with the differences in d; neither is changed */
lr_registry_t *lr_apply(const lr_registry_t *base, const lr_registry_t *d, const char **error);

/* what has to be applied to lower to get full; without a key when they are equal */
lr_registry_t *lr_difference(const lr_registry_t *lower, const lr_registry_t *full, const char **error);

/* keys that say anything themselves; the ones only on the way are not counted */
size_t lr_count(const lr_registry_t *r);
size_t lr_count_values(const lr_registry_t *r);

/* the text of a value as in the file, or NULL; both names as in the file, the
 * unnamed value is "@" */
const char *lr_value(const lr_registry_t *r, const char *key, const char *name);

int lr_print(const lr_registry_t *r, FILE *to);

/* The file is replaced at once when all of it is on the disk, never written in
 * place. */
int lr_write(const lr_registry_t *r, const char *path, const char **error);

#endif
