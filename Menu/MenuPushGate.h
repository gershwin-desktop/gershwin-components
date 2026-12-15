/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* Programs push their menus to Menu, some of them thousands of times a
 * second, and each push costs a rebuild.  The gate lets one push per
 * source (a window, or a program's own menus) through per interval.  A
 * push that comes sooner is not lost: it is the newest the program sent,
 * and a program that pushes only on change will not send it again, so it
 * is applied when the interval ends unless a newer one came meanwhile.
 * Times are seconds on a clock that does not jump. */

typedef NS_ENUM(NSInteger, MenuPushVerdict) {
    /* Apply the push now. */
    MenuPushApplyNow,
    /* Offer it again after the delay, if its ticket is still the latest. */
    MenuPushApplyLater,
};

@interface MenuPushGate : NSObject

- (instancetype)initWithInterval:(NSTimeInterval)interval;

@property (nonatomic, readonly) NSTimeInterval interval;

/* A push from source at now.  For MenuPushApplyLater, *delay says when to
   offer it again and *ticket names it. */
- (MenuPushVerdict)offerPushFrom:(id<NSCopying>)source
                              at:(NSTimeInterval)now
                          ticket:(NSUInteger *)ticket
                           delay:(NSTimeInterval *)delay;

/* Whether ticket names the newest push from source. */
- (BOOL)ticket:(NSUInteger)ticket isLatestFrom:(id<NSCopying>)source;

/* Sources the gate keeps. */
@property (nonatomic, readonly) NSUInteger sourceCount;

@end

/* Seconds on a clock that does not jump, for the gate. */
NSTimeInterval MenuPushGateNow(void);
