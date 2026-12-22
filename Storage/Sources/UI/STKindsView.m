/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "STKindsView.h"
#import "STAppearance.h"
#import "STFormat.h"

@implementation STKindsView {
    uint64_t _totals[ST_KIND_COUNT];
    int _order[ST_KIND_COUNT];
}

- (instancetype)initWithFrame:(NSRect)frame
{
    if ((self = [super initWithFrame:frame])) {
        int k;
        for (k = 0; k < ST_KIND_COUNT; k++) {
            _order[k] = k;
        }
    }
    return self;
}

- (BOOL)isFlipped
{
    return YES;
}

- (void)setTotals:(const uint64_t *)totals
{
    memcpy(_totals, totals, sizeof _totals);
    int i, j;
    for (i = 0; i < ST_KIND_COUNT; i++) {
        _order[i] = i;
    }
    /* largest first, "Other" always last */
    for (i = 0; i < ST_KIND_COUNT; i++) {
        for (j = i + 1; j < ST_KIND_COUNT; j++) {
            int a = _order[i], b = _order[j];
            BOOL swap = a == ST_KIND_OTHER || (b != ST_KIND_OTHER && _totals[b] > _totals[a]);
            if (swap) {
                _order[i] = b;
                _order[j] = a;
            }
        }
    }
    [self setNeedsDisplay:YES];
}

- (CGFloat)lineHeight
{
    return METRICS_RADIO_BUTTON_SMALL_LINE_SPACING;
}

- (CGFloat)neededHeight
{
    return ST_CAPACITY_BAR_HEIGHT + METRICS_SPACE_12 + ST_KIND_COUNT * [self lineHeight];
}

- (void)drawRect:(NSRect)dirtyRect
{
    NSRect bounds = [self bounds];
    uint64_t sum = 0;
    int k;
    for (k = 0; k < ST_KIND_COUNT; k++) {
        sum += _totals[k];
    }

    /* the bar: each kind's share in its colour */
    NSRect bar = NSMakeRect(0.5, 0.5, NSWidth(bounds) - 1, ST_CAPACITY_BAR_HEIGHT);
    CGFloat radius = NSHeight(bar) / 2;
    NSBezierPath *track = [NSBezierPath bezierPathWithRoundedRect:bar xRadius:radius yRadius:radius];
    [[NSColor colorWithCalibratedWhite:0.88 alpha:1.0] set];
    [track fill];
    if (sum > 0) {
        [NSGraphicsContext saveGraphicsState];
        [track addClip];
        CGFloat x = NSMinX(bar);
        for (k = 0; k < ST_KIND_COUNT; k++) {
            int kind = _order[k];
            CGFloat w = NSWidth(bar) * (CGFloat)((double)_totals[kind] / (double)sum);
            [STKindColor((st_kind)kind) set];
            NSRectFill(NSMakeRect(x, NSMinY(bar), w, NSHeight(bar)));
            x += w;
        }
        [NSGraphicsContext restoreGraphicsState];
    }
    [[NSColor colorWithCalibratedWhite:0.0 alpha:0.15] set];
    [track stroke];

    /* the legend */
    NSDictionary *nameAttrs = @{ NSFontAttributeName : METRICS_FONT_SYSTEM_REGULAR_11 };
    NSDictionary *sizeAttrs = @{
        NSFontAttributeName : METRICS_FONT_SYSTEM_REGULAR_11,
        NSForegroundColorAttributeName : STQuietTextColor()
    };
    CGFloat y = NSMaxY(bar) + METRICS_SPACE_12;
    CGFloat swatch = METRICS_RADIO_BUTTON_SMALL_SIZE - 4;
    for (k = 0; k < ST_KIND_COUNT; k++) {
        int kind = _order[k];
        CGFloat mid = y + [self lineHeight] / 2;
        NSRect sw = NSMakeRect(0.5, floor(mid - swatch / 2) + 0.5, swatch, swatch);
        NSBezierPath *dot = [NSBezierPath bezierPathWithRoundedRect:sw xRadius:2 yRadius:2];
        [STKindColor((st_kind)kind) set];
        [dot fill];
        [[NSColor colorWithCalibratedWhite:0.0 alpha:0.2] set];
        [dot stroke];

        NSString *name = STKindName((st_kind)kind);
        NSString *size = STFormatSize(_totals[kind]);
        NSSize ns = [name sizeWithAttributes:nameAttrs];
        NSSize ss = [size sizeWithAttributes:sizeAttrs];
        [name drawAtPoint:NSMakePoint(swatch + METRICS_SPACE_8, mid - ns.height / 2) withAttributes:nameAttrs];
        [size drawAtPoint:NSMakePoint(NSWidth(bounds) - ss.width, mid - ss.height / 2) withAttributes:sizeAttrs];
        y += [self lineHeight];
    }
}

@end
