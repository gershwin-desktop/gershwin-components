/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SLCovers.h"
#include <math.h>

NSSize SLThumbnailSize(NSSize size, CGFloat limit)
{
    if (size.width <= 0 || size.height <= 0 || limit <= 0) {
        return NSZeroSize;
    }
    CGFloat longer = MAX(size.width, size.height);
    if (longer <= limit) {
        return size;
    }
    CGFloat scale = limit / longer;
    return NSMakeSize(MAX(1, round(size.width * scale)), MAX(1, round(size.height * scale)));
}

NSRange SLCoverRange(NSUInteger selected, NSUInteger count, NSUInteger radius)
{
    if (count == 0) {
        return NSMakeRange(0, 0);
    }
    if (selected >= count) {
        selected = count - 1;
    }
    NSUInteger first = selected > radius ? selected - radius : 0;
    NSUInteger end = MIN(count, selected + radius + 1);
    return NSMakeRange(first, end - first);
}
