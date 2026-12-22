/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#include "STBar.h"

#include <string.h>

/* a * b / c, rounded down or to nearest, without overflow: disks of
 * many terabytes times sizes of many terabytes do not fit 64 bits. */
#if defined(__SIZEOF_INT128__)
typedef unsigned __int128 st_wide;
static uint64_t mul_div(uint64_t a, uint64_t b, uint64_t c, int nearest)
{
    st_wide p = (st_wide)a * b;
    if (nearest) {
        p += c / 2;
    }
    return (uint64_t)(p / c);
}
#else
static uint64_t mul_div(uint64_t a, uint64_t b, uint64_t c, int nearest)
{
    long double q = (long double)a * (long double)b / (long double)c;
    return (uint64_t)(nearest ? q + 0.5L : q);
}
#endif

/* The sum of "count" sizes, held at UINT64_MAX rather than wrapping. */
static uint64_t saturated_sum(const uint64_t *v, size_t count)
{
    uint64_t s = 0;
    size_t i;
    for (i = 0; i < count; i++) {
        s = v[i] > UINT64_MAX - s ? UINT64_MAX : s + v[i];
    }
    return s;
}

void st_bar_segments(const uint64_t *parts, size_t count, uint64_t total, uint64_t available,
                     uint64_t *segments)
{
    uint64_t found = parts ? saturated_sum(parts, count) : 0;
    size_t i;
    if (total == 0) {
        /* nothing known of the disk: show the parts as they are */
        for (i = 0; i < count; i++) {
            segments[i] = parts[i];
        }
        segments[count] = 0;
        segments[count + 1] = 0;
        return;
    }
    if (available > total) {
        available = total;
    }
    /* What the user cannot write is used, the system's reserve too:
     * that way used plus free is the disk. */
    uint64_t used = total - available;
    if (found <= used) {
        for (i = 0; i < count; i++) {
            segments[i] = parts[i];
        }
        segments[count] = used - found;
    } else {
        /* Scaled by where each part ends, so the rounding of one part
         * cannot push the parts past the used space. */
        uint64_t cum = 0, edge = 0;
        for (i = 0; i < count; i++) {
            cum += parts[i] > found - cum ? found - cum : parts[i];
            uint64_t next = i + 1 == count ? used : mul_div(used, cum, found, 0);
            segments[i] = next - edge;
            edge = next;
        }
        segments[count] = 0;
    }
    segments[count + 1] = available;
}

void st_bar_pixels(const uint64_t *segments, size_t count, int width, int *pixels)
{
    uint64_t sum = saturated_sum(segments, count);
    size_t i;
    if (sum == 0 || width <= 0) {
        memset(pixels, 0, count * sizeof *pixels);
        return;
    }
    uint64_t cum = 0;
    int edge = 0;
    for (i = 0; i < count; i++) {
        cum += segments[i] > sum - cum ? sum - cum : segments[i];
        int next = i + 1 == count ? width : (int)mul_div((uint64_t)width, cum, sum, 1);
        pixels[i] = next - edge;
        edge = next;
    }
}
