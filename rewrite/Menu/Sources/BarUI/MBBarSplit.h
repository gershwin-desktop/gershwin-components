/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The x (points) where the bar's titles end and its status items begin:
   barWidth minus the margin and trailingWidth, moved left to a whole
   device pixel at scale.  The titles' view clears what it covers, so a
   pixel it covers only in part would be wiped without the status items'
   view painting it back: a hairline at a fractional scale factor. */
CGFloat MBBarSplitX(CGFloat barWidth, CGFloat margin, CGFloat trailingWidth, CGFloat scale);
