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
	static struct ov_map map;
	static char spec[] = "/usr/local=/B/usr/local:/etc/fonts=/B/etc/fonts";
	char out[64] = "";
	int got;

	if (map.n == 0 && ov_map_parse(&map, spec) < 0) {
		printf("FAIL: the good map was refused\n");
		failed = 1;
	}
	got = ov_redirect(&map, path, out, sizeof(out));
	if (got != result || (got == 1 && strcmp(out, want) != 0)) {
		printf("FAIL %s: %d \"%s\"\n", path, got, out);
		failed = 1;
	}
}

static void refused(const char *text)
{
	struct ov_map map;
	char spec[64];

	snprintf(spec, sizeof(spec), "%s", text);
	if (ov_map_parse(&map, spec) == 0) {
		printf("FAIL map \"%s\" accepted\n", text);
		failed = 1;
	}
}

int main(void)
{
	expect("/usr/local", 1, "/B/usr/local");
	expect("/usr/local/lib/libx.so", 1, "/B/usr/local/lib/libx.so");
	expect("/etc/fonts/fonts.conf", 1, "/B/etc/fonts/fonts.conf");
	expect("/usr/localized", 0, "");
	expect("/usr/lib/libc.so", 0, "");
	expect("usr/local/lib", 0, "");
	expect("", 0, "");
	/* longer than the buffer: an error, never a cut path */
	expect("/usr/local/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", -1, "");
	refused("");
	refused("/usr");
	refused("usr=/B");
	refused("/usr=B");
	refused("/usr=/B:");
	refused("/a=/b:/a=/b:/a=/b:/a=/b:/a=/b:/a=/b:/a=/b:/a=/b:/a=/b");
	printf(failed ? "FAILED\n" : "PASSED\n");
	return failed;
}
