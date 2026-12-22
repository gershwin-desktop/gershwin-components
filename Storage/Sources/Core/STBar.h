/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/*
 * The pieces of a capacity bar.  The whole bar stands for the whole
 * disk, so the pieces always add up to its size: what is used (split
 * into parts where the bar shows them, such as the kinds of documents),
 * the rest of the used space that no part accounts for, and what is free.
 * Plain C, so the arithmetic is tested without a display.
 */

#ifndef STBar_h
#define STBar_h

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Fills "segments" with count + 2 sizes: the "count" parts, then the
 * rest of the used space, then the free space.  "total" and "available"
 * are the disk's size and what a user may still write (statvfs f_blocks
 * and f_bavail).  The blocks the system keeps back for itself are not
 * available to the user, so they count as used and land in the rest.
 * Parts larger than the used space together (a scan counting what the
 * disk does not, or a disk that changed meanwhile) are scaled down to
 * fit, so the bar never shows more than the disk; the segments then
 * add up to "total" exactly.  When the disk's size is not known (total
 * 0), the parts alone fill the bar and the rest and the free space are
 * 0. */
void st_bar_segments(const uint64_t *parts, size_t count, uint64_t total, uint64_t available,
                     uint64_t *segments);

/* Widths in whole pixels of "count" segments in a bar "width" pixels
 * wide.  Each segment ends where its share of the bar ends, rounded, so
 * the widths always add up to the width and no gap or overlap appears
 * between segments.  All widths are 0 when the segments are. */
void st_bar_pixels(const uint64_t *segments, size_t count, int width, int *pixels);

#ifdef __cplusplus
}
#endif

#endif /* STBar_h */
