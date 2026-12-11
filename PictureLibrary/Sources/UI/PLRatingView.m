/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "PLRatingView.h"
#import "PLGlyphs.h"
#import "AppearanceMetrics.h"

static const CGFloat kStar = 14.0;
static const CGFloat kGap = 4.0;

@implementation PLRatingView

+ (NSSize)preferredSize
{
    return NSMakeSize(5 * kStar + 4 * kGap, kStar + 2);
}

- (BOOL)isFlipped
{
    return YES;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
    return YES;
}

// The cell keeps the target, the action and whether it is enabled
+ (Class)cellClass
{
    return [NSActionCell class];
}

- (void)setRating:(NSInteger)rating
{
    _rating = MAX(-1, MIN(5, rating));
    [self setNeedsDisplay:YES];
}

- (NSRect)starRect:(NSInteger)i
{
    CGFloat y = floor((NSHeight([self bounds]) - kStar) / 2);
    return NSMakeRect(i * (kStar + kGap), y, kStar, kStar);
}

- (void)drawRect:(NSRect)dirty
{
    BOOL enabled = [self isEnabled];
    NSColor *lit = [NSColor colorWithCalibratedWhite:enabled ? 0.25 : 0.6 alpha:1];
    NSColor *dim = [NSColor colorWithCalibratedWhite:0.75 alpha:1];
    for (NSInteger i = 0; i < 5; i++) {
        NSBezierPath *star = [PLGlyphs starInRect:[self starRect:i]];
        if (i < _rating) {
            [lit set];
            [star fill];
        } else {
            [dim set];
            [star setLineWidth:1.0];
            [star stroke];
        }
    }
}

- (void)mouseDown:(NSEvent *)event
{
    if (![self isEnabled]) {
        return;
    }
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    NSInteger stars = (NSInteger)floor(p.x / (kStar + kGap)) + 1;
    stars = MAX(0, MIN(5, stars));
    // The star that is the rating already: a way back to none
    if (stars == _rating) {
        stars = 0;
    }
    [self setRating:stars];
    [self sendAction:[self action] to:[self target]];
}

@end
