/* t_Bar.m - the pieces of a capacity bar: they add up to the disk, the
 * free piece is what the user may still write, and rounding to pixels
 * keeps the bar's width.  Headless.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#include "STBar.h"

static NSString * const kToolDescription = @"Capacity bar segments";

#define GB (1000ull * 1000ull * 1000ull)

static uint64_t sum(const uint64_t *v, size_t n)
{
    uint64_t s = 0;
    size_t i;
    for (i = 0; i < n; i++) {
        s += v[i];
    }
    return s;
}

static int sumPixels(const int *v, size_t n)
{
    int s = 0;
    size_t i;
    for (i = 0; i < n; i++) {
        s += v[i];
    }
    return s;
}

int main(void)
{
    NSAutoreleasePool *arp = [NSAutoreleasePool new];
    printf("# %s\n", [kToolDescription UTF8String]);

    /* a disk of 500 GB with 120 GB free, and a scan that found 300 GB */
    uint64_t parts[3] = { 100 * GB, 150 * GB, 50 * GB };
    uint64_t seg[5];
    st_bar_segments(parts, 3, 500 * GB, 120 * GB, seg);
    PASS(sum(seg, 5) == 500 * GB, "the segments add up to the disk");
    PASS(seg[4] == 120 * GB, "the free segment is the available space");
    PASS(seg[0] == 100 * GB && seg[1] == 150 * GB && seg[2] == 50 * GB, "the parts are kept as found");
    PASS(seg[3] == 80 * GB, "the rest of the used space, reserved blocks included, is its own segment");

    /* no parts: a disk on the disks page */
    uint64_t disk[2];
    st_bar_segments(NULL, 0, 1000 * GB, 400 * GB, disk);
    PASS(disk[0] == 600 * GB && disk[1] == 400 * GB, "a disk alone is used and free");

    /* parts larger than the used space are scaled down to fit */
    uint64_t big[2] = { 300 * GB, 300 * GB };
    uint64_t bseg[4];
    st_bar_segments(big, 2, 500 * GB, 100 * GB, bseg);
    PASS(sum(bseg, 4) == 500 * GB, "parts that overflow still add up to the disk");
    PASS(bseg[3] == 100 * GB && bseg[2] == 0, "and leave the free space alone");
    PASS(bseg[0] + bseg[1] == 400 * GB && bseg[0] == bseg[1], "they share the used space in proportion");

    /* a full disk */
    uint64_t full[3];
    uint64_t one[1] = { 10 * GB };
    st_bar_segments(one, 1, 10 * GB, 0, full);
    PASS(full[0] == 10 * GB && full[1] == 0 && full[2] == 0, "a full disk has no free segment");

    /* more available than the disk holds is not believed */
    uint64_t odd[2];
    st_bar_segments(NULL, 0, 10 * GB, 20 * GB, odd);
    PASS(odd[0] == 0 && odd[1] == 10 * GB, "available is at most the disk");

    /* a disk of unknown size: the parts fill the bar */
    uint64_t unknown[4];
    uint64_t two[2] = { 3, 5 };
    st_bar_segments(two, 2, 0, 0, unknown);
    PASS(unknown[0] == 3 && unknown[1] == 5 && unknown[2] == 0 && unknown[3] == 0,
         "without a size the parts alone fill the bar");

    /* nothing at all */
    uint64_t zero[3];
    uint64_t none[1] = { 0 };
    st_bar_segments(none, 1, 0, 0, zero);
    PASS(sum(zero, 3) == 0, "an empty, sizeless disk has empty segments");
    int zpx[3] = { -1, -1, -1 };
    st_bar_pixels(zero, 3, 120, zpx);
    PASS(zpx[0] == 0 && zpx[1] == 0 && zpx[2] == 0, "and no pixels");

    /* pixels: thirds of a bar that does not divide by three */
    uint64_t thirds[3] = { 1, 1, 1 };
    int px[3];
    st_bar_pixels(thirds, 3, 100, px);
    PASS(sumPixels(px, 3) == 100, "rounding to pixels keeps the width");
    PASS(px[0] >= 33 && px[0] <= 34 && px[1] >= 33 && px[1] <= 34 && px[2] >= 33 && px[2] <= 34,
         "each third gets a third");

    int spx[5];
    st_bar_segments(parts, 3, 500 * GB, 120 * GB, seg);
    st_bar_pixels(seg, 5, 173, spx);
    PASS(sumPixels(spx, 5) == 173, "the disk's segments fill the bar exactly");
    PASS(spx[4] == 42, "the free segment is its share of the bar, rounded");

    /* many tiny segments next to a large one still add up */
    uint64_t many[8] = { 1, 1, 1, 1, 1, 1, 1, 993 };
    int mpx[8];
    st_bar_pixels(many, 8, 57, mpx);
    PASS(sumPixels(mpx, 8) == 57, "tiny segments do not change the width");

    /* sizes near the limit do not overflow */
    uint64_t huge[2] = { UINT64_MAX / 2, UINT64_MAX / 2 };
    int hpx[2];
    st_bar_pixels(huge, 2, 1000, hpx);
    PASS(hpx[0] == 500 && hpx[1] == 500, "huge sizes are split without overflow");
    uint64_t hseg[4];
    st_bar_segments(huge, 2, UINT64_MAX / 4, 0, hseg);
    PASS(sum(hseg, 4) == UINT64_MAX / 4, "huge parts are scaled without overflow");

    [arp release];
    return 0;
}
