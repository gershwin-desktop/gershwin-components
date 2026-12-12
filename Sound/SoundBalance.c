/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "SoundBalance.h"

#include <ctype.h>
#include <stdlib.h>
#include <string.h>

static int
clamp_level(int v)
{
	if (v < 0) {
		return 0;
	}
	if (v > 100) {
		return 100;
	}
	return v;
}

float
SoundBalanceOfLevels(int left, int right)
{
	left = clamp_level(left);
	right = clamp_level(right);
	if (left == right) {
		return 0.5f;
	}
	if (left > right) {
		return 0.5f * (float)right / (float)left;
	}
	return 1.0f - 0.5f * (float)left / (float)right;
}

void
SoundLevelsForBalance(int level, float balance, int *left, int *right)
{
	level = clamp_level(level);
	if (!(balance >= 0.0f)) {	/* also NaN */
		balance = 0.0f;
	}
	if (balance > 1.0f) {
		balance = 1.0f;
	}
	/* rounded, so reading the levels back gives the same balance within a percent */
	if (balance < 0.5f) {
		*left = level;
		*right = (int)(level * balance * 2.0f + 0.5f);
	} else if (balance > 0.5f) {
		*left = (int)(level * (1.0f - balance) * 2.0f + 0.5f);
		*right = level;
	} else {
		*left = level;
		*right = level;
	}
}

/* the first "[N%]" of a line, or -1 */
static int
line_percent(const char *s, const char *end)
{
	while (s < end) {
		const char *open = memchr(s, '[', (size_t)(end - s));
		if (open == NULL) {
			return -1;
		}
		const char *p = open + 1;
		if (p < end && isdigit((unsigned char)*p)) {
			int v = 0;
			while (p < end && isdigit((unsigned char)*p)) {
				v = v * 10 + (*p - '0');
				p++;
			}
			if (p + 1 < end && p[0] == '%' && p[1] == ']') {
				return clamp_level(v);
			}
		}
		s = open + 1;
	}
	return -1;
}

int
SoundParseChannelPercents(const char *text, int *left, int *right)
{
	int l = -1, r = -1, mono = -1;
	const char *s = text;
	if (text == NULL) {
		return 0;
	}
	while (*s != '\0') {
		const char *end = strchr(s, '\n');
		if (end == NULL) {
			end = s + strlen(s);
		}
		const char *t = s;
		while (t < end && (*t == ' ' || *t == '\t')) {
			t++;
		}
		/* the capture half of a combined control is not the output's */
		int capture = 0;
		const char *c;
		for (c = t; c + 7 <= end; c++) {
			if (strncmp(c, "Capture", 7) == 0) {
				capture = 1;
				break;
			}
		}
		if (!capture) {
			if (strncmp(t, "Front Left:", 11) == 0 && l < 0) {
				l = line_percent(t, end);
			} else if (strncmp(t, "Front Right:", 12) == 0 && r < 0) {
				r = line_percent(t, end);
			} else if (strncmp(t, "Mono:", 5) == 0 && mono < 0) {
				mono = line_percent(t, end);
			}
		}
		s = *end ? end + 1 : end;
	}
	if (l >= 0 && r >= 0) {
		*left = l;
		*right = r;
		return 2;
	}
	if (mono >= 0 || l >= 0 || r >= 0) {
		int v = mono >= 0 ? mono : (l >= 0 ? l : r);
		*left = v;
		*right = v;
		return 1;
	}
	return 0;
}
