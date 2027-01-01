/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * registry-layers difference LOWER FULL RESULT
 * registry-layers together RESULT BASE [DIFFERENCES...]
 *
 * For tests and for looking at layers; see registry.h.
 */

#include "registry.h"

#include <err.h>
#include <string.h>

static lr_registry_t *read_or_end(const char *path)
{
	const char *error = NULL;
	lr_registry_t *r = lr_read(path, &error);

	if (!r) {
		errx(1, "%s: %s", path, error);
	}
	return r;
}

int main(int argc, char **argv)
{
	lr_registry_t *result = NULL;
	const char *error = NULL, *to = NULL;

	if (argc == 5 && strcmp(argv[1], "difference") == 0) {
		lr_registry_t *lower = read_or_end(argv[2]), *full = read_or_end(argv[3]);

		result = lr_difference(lower, full, &error);
		lr_free(lower);
		lr_free(full);
		to = argv[4];
	} else if (argc >= 4 && strcmp(argv[1], "together") == 0) {
		int i;

		result = read_or_end(argv[3]);
		for (i = 4; result && i < argc; i++) {
			lr_registry_t *d = read_or_end(argv[i]), *next = lr_apply(result, d, &error);

			lr_free(result);
			lr_free(d);
			result = next;
		}
		to = argv[2];
	} else {
		errx(2, "usage: registry-layers difference LOWER FULL RESULT | together RESULT BASE [DIFFERENCES...]");
	}
	if (!result || lr_write(result, to, &error) < 0) {
		errx(1, "%s: %s", to, error);
	}
	printf("%zu keys, %zu values\n", lr_count(result), lr_count_values(result));
	lr_free(result);
	return 0;
}
