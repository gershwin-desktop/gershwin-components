/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include <stdint.h>
#include "../scan.h"

/*
 * The strict rule this records: glibc's aarch64 stubs mostly put the number
 * and the trap next to each other - one 4-byte "movz w8, #N" immediately
 * followed by the 4-byte "svc #0". ARM instructions are fixed-length and word
 * aligned in real code, so this scan walks whole words, unlike the i386 one,
 * which walks bytes. Anything that is not the adjacent pair is bare - the
 * number computed at run time (a movz with a shift, a loaded constant), a
 * different register, or data that merely looks like a syscall.
 *
 * The scan is only consulted by the tests today (the aarch64 stub intercepts
 * with seccomp, so nothing patches sites), but it is also the record of what
 * an aarch64 patcher, if one were ever written, could rely on.
 */
int scan_aarch64(const unsigned char *code, size_t len, scan_site_t *sites, int max)
{
	int n = 0;
	size_t i;

	for (i = 0; i + 4 <= len; i += 4) {
		uint32_t w = (uint32_t)code[i] | ((uint32_t)code[i + 1] << 8) |
			((uint32_t)code[i + 2] << 16) | ((uint32_t)code[i + 3] << 24);

		if (w != 0xD4000001)   /* "svc #0" */
			continue;
		if (i >= 4) {
			uint32_t m = (uint32_t)code[i - 4] |
				((uint32_t)code[i - 3] << 8) |
				((uint32_t)code[i - 2] << 16) |
				((uint32_t)code[i - 1] << 24);

			/* movz w8/x8, #imm16 with no shift: sf in bit31, hw must be 0 */
			if ((m & 0xFFE0001F) == 0x52800008 ||
				(m & 0xFFE0001F) == 0xD2800008) {
				if (sites && n < max) {
					sites[n].offset = i - 4;
					sites[n].nr = (m >> 5) & 0xFFFF;
					sites[n].kind = SCAN_SITE_STATIC;
					sites[n].len = 8;
				}
				n++;
				continue;
			}
		}
		if (sites && n < max) {
			sites[n].offset = i;
			sites[n].nr = 0;
			sites[n].kind = SCAN_SITE_BARE;
			sites[n].len = 4;
		}
		n++;
	}
	return n;
}
