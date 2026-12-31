/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include <stdio.h>
#include <string.h>
#include "../redirect.h"

static int failed;

static void expect(const char *path, int result, const char *want)
{
	char out[64] = "";
	int got = ov_redirect(path, "/usr/local", "/B/usr/local", out, sizeof(out));

	if (got != result || (got == 1 && strcmp(out, want) != 0)) {
		printf("FAIL %s: %d \"%s\"\n", path, got, out);
		failed = 1;
	}
}

int main(void)
{
	expect("/usr/local", 1, "/B/usr/local");
	expect("/usr/local/lib/libx.so", 1, "/B/usr/local/lib/libx.so");
	expect("/usr/localized", 0, "");
	expect("/usr/lib/libc.so", 0, "");
	expect("usr/local/lib", 0, "");
	expect("", 0, "");
	/* longer than the buffer: an error, never a cut path */
	expect("/usr/local/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", -1, "");
	printf(failed ? "FAILED\n" : "PASSED\n");
	return failed;
}
