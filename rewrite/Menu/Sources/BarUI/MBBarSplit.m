/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "MBBarSplit.h"

CGFloat MBBarSplitX(CGFloat barWidth, CGFloat margin, CGFloat trailingWidth, CGFloat scale)
{
    CGFloat x = MAX(0.0, barWidth - margin - trailingWidth);
    if (scale <= 0.0) {
        return x;
    }
    /* The small bias keeps a split that is whole in exact arithmetic from
       sliding a pixel because of rounding in the multiplication. */
    return floor(x * scale + 1e-6) / scale;
}
