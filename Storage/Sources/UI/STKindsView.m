/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "STKindsView.h"
#import "STAppearance.h"
#import "STFormat.h"
#import "STCells.h"
#include "STBar.h"

/* The bar's segments: the kinds, then the rest of the used space, then
 * the free space. */
enum { ST_REST = ST_KIND_COUNT, ST_FREE, ST_SEGMENTS };

@implementation STKindsView {
    uint64_t _segments[ST_SEGMENTS];
    BOOL _knowsDisk;
}

- (BOOL)isFlipped
{
    return YES;
}

- (void)setTotals:(const uint64_t *)totals capacity:(uint64_t)capacity available:(uint64_t)available
{
    st_bar_segments(totals, ST_KIND_COUNT, capacity, available, _segments);
    _knowsDisk = capacity > 0;
    [self setNeedsDisplay:YES];
}

- (CGFloat)lineHeight
{
    /* the legend reads as a list of small checkboxes would */
    return METRICS_RADIO_BUTTON_SMALL_LINE_SPACING;
}

- (CGFloat)neededHeight
{
    return ST_CAPACITY_BAR_HEIGHT + METRICS_SPACE_8 + ST_SEGMENTS * [self lineHeight];
}

- (NSColor *)colorOfSegment:(int)segment
{
    if (segment == ST_REST) {
        return STRestColor();
    }
    if (segment == ST_FREE) {
        return STFreeColor();
    }
    return STKindColor((st_kind)segment);
}

- (NSString *)nameOfSegment:(int)segment
{
    if (segment == ST_REST) {
        return NSLocalizedString(@"Other used space", @"kinds legend: used space outside the scanned folder");
    }
    if (segment == ST_FREE) {
        return NSLocalizedString(@"Free", @"kinds legend: free space on the disk");
    }
    return STKindName((st_kind)segment);
}

- (void)drawRect:(NSRect)dirtyRect
{
    NSRect bounds = [self bounds];
    int k;

    /* The parts keep one order (the kinds as in the kind list, Other
     * last, then the rest of the disk and the free space), so the legend
     * does not jump about as sizes change; parts with nothing are left
     * out, except the free space of a known disk: a full disk says so. */

    /* the bar, on whole points so its outline is crisp */
    NSRect bar = NSMakeRect(0.5, 0.5, floor(NSWidth(bounds)) - 1, ST_CAPACITY_BAR_HEIGHT);
    NSMutableArray *colors = [NSMutableArray arrayWithCapacity:ST_SEGMENTS];
    for (k = 0; k < ST_SEGMENTS; k++) {
        [colors addObject:[self colorOfSegment:k]];
    }
    STDrawSegmentBar(bar, _segments, colors, ST_SEGMENTS);

    /* the legend, a label's distance below the bar it explains */
    NSDictionary *nameAttrs = @{ NSFontAttributeName : METRICS_FONT_SYSTEM_REGULAR_11 };
    NSDictionary *sizeAttrs = @{
        NSFontAttributeName : METRICS_FONT_SYSTEM_REGULAR_11,
        NSForegroundColorAttributeName : STQuietTextColor()
    };
    CGFloat y = NSMaxY(bar) + METRICS_SPACE_8;
    /* each swatch stands where a small checkbox would, round like the
     * bar's ends */
    CGFloat swatch = METRICS_RADIO_BUTTON_SMALL_SIZE;
    for (k = 0; k < ST_SEGMENTS; k++) {
        if (_segments[k] == 0 && !(k == ST_FREE && _knowsDisk)) {
            continue;
        }
        CGFloat mid = y + [self lineHeight] / 2;
        NSRect sw = NSMakeRect(0.5, floor(mid - swatch / 2) + 0.5, swatch - 1, swatch - 1);
        NSBezierPath *dot = [NSBezierPath bezierPathWithOvalInRect:sw];
        [[self colorOfSegment:k] set];
        [dot fill];
        [STBarEdgeColor() set];
        [dot setLineWidth:ST_OUTLINE_WIDTH];
        [dot stroke];

        NSString *name = [self nameOfSegment:k];
        NSString *size = STFormatSize(_segments[k]);
        NSSize ns = [name sizeWithAttributes:nameAttrs];
        NSSize ss = [size sizeWithAttributes:sizeAttrs];
        /* the label a control's distance from its swatch */
        [name drawAtPoint:NSMakePoint(swatch + METRICS_SPACE_8, mid - ns.height / 2) withAttributes:nameAttrs];
        [size drawAtPoint:NSMakePoint(NSWidth(bounds) - ss.width, mid - ss.height / 2) withAttributes:sizeAttrs];
        y += [self lineHeight];
    }
}

@end
