/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "NotificationStackLayout.h"

@implementation GWNotificationStackLayout

+ (NSArray<NSNumber *> *)restingTopsForHeights:(NSArray<NSNumber *> *)heights gap:(CGFloat)gap
{
    NSMutableArray *tops = [NSMutableArray array];
    CGFloat top = 0;
    for (NSNumber *height in heights) {
        [tops addObject:@(top)];
        top += [height doubleValue] + gap;
    }
    return tops;
}

+ (NSArray<NSNumber *> *)separatedTopsForTops:(NSArray<NSNumber *> *)tops
                                      heights:(NSArray<NSNumber *> *)heights
                                          gap:(CGFloat)gap
{
    NSMutableArray *result = [NSMutableArray array];
    CGFloat limit = -CGFLOAT_MAX;
    for (NSUInteger i = 0; i < [tops count]; i++) {
        CGFloat top = MAX([[tops objectAtIndex:i] doubleValue], limit);
        [result addObject:@(top)];
        limit = top + [[heights objectAtIndex:i] doubleValue] + gap;
    }
    return result;
}

+ (NSRect)panelFrameInArea:(NSRect)area
                 panelSize:(NSSize)size
                       top:(CGFloat)top
                    offset:(CGFloat)offset
                    margin:(CGFloat)margin
                     scale:(CGFloat)scale
{
    CGFloat x = NSMaxX(area) - size.width + (offset - margin) * scale;
    CGFloat y = NSMaxY(area) - (margin + top) * scale - size.height;
    return NSMakeRect(floor(x), floor(y), size.width, size.height);
}

+ (CGFloat)easeOut:(CGFloat)progress
{
    CGFloat p = MIN(1.0, MAX(0.0, progress));
    return 1.0 - (1.0 - p) * (1.0 - p) * (1.0 - p);
}

+ (CGFloat)easeIn:(CGFloat)progress
{
    CGFloat p = MIN(1.0, MAX(0.0, progress));
    return p * p * p;
}

@end
