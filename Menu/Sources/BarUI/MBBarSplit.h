/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The x (points) where the bar's titles end and its status items begin:
   barWidth minus the margin and trailingWidth, moved left to a whole
   device pixel at scale, so the two views never share a pixel: a
   highlighted title or status item clears and fills its whole frame, and
   a pixel each view covered in part showed a hairline at a fractional
   scale factor. */
CGFloat MBBarSplitX(CGFloat barWidth, CGFloat margin, CGFloat trailingWidth, CGFloat scale);
