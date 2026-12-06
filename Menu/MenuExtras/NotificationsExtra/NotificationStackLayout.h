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
+ (CGFloat)easeOut:(CGFloat)progress;
/** Cubic easing for progress 0...1: gentle at first, speeding up. */
+ (CGFloat)easeIn:(CGFloat)progress;

@end
