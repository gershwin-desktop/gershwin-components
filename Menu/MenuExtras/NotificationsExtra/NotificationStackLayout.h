/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/** The arithmetic of a column of notification panels, with nothing drawn,
    so that it can be tested alone.  Tops are measured downwards from the
    top of the column. */
@interface GWNotificationStackLayout : NSObject

/** Where each panel belongs when the column is at rest: the first at 0, each
    next one gap below the bottom of the one above. */
+ (NSArray<NSNumber *> *)restingTopsForHeights:(NSArray<NSNumber *> *)heights gap:(CGFloat)gap;

/** Where each panel is drawn while some of them are still on their way: the
    top each one has reached, pushed down where needed so that it never
    comes closer than gap to the panel above.  Panels therefore never overlap,
    however the easing of neighbours differs. */
+ (NSArray<NSNumber *> *)separatedTopsForTops:(NSArray<NSNumber *> *)tops
                                      heights:(NSArray<NSNumber *> *)heights
                                          gap:(CGFloat)gap;

/** Cubic easing for progress 0...1: fast at first, settling gently. */
/** The frame of a panel's window, in device pixels as window frames are:
    the right edge margin points in from the right of area (the work area,
    also in pixels) and then offset points further right, the top margin
    plus top points down from its top.  The column, the margin and the
    slide are kept in points so that they look the same at every scale
    factor; size is the window's own size in pixels.  The origin is on whole
    pixels so the banner is drawn sharp. */
+ (NSRect)panelFrameInArea:(NSRect)area
                 panelSize:(NSSize)size
                       top:(CGFloat)top
                    offset:(CGFloat)offset
                    margin:(CGFloat)margin
                     scale:(CGFloat)scale;

+ (CGFloat)easeOut:(CGFloat)progress;
/** Cubic easing for progress 0...1: gentle at first, speeding up. */
+ (CGFloat)easeIn:(CGFloat)progress;

@end
