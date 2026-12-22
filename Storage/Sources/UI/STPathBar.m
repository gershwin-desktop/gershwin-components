/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "STPathBar.h"
#import "STAppearance.h"

@implementation STPathBar {
    NSMutableArray *_frames;
}

- (void)setNames:(NSArray *)names
{
    _names = [names copy];
    [self setNeedsDisplay:YES];
}

- (NSDictionary *)attributesForLast:(BOOL)last
{
    return @{
        NSFontAttributeName : last ? METRICS_FONT_SYSTEM_BOLD_13 : METRICS_FONT_SYSTEM_REGULAR_13,
        NSForegroundColorAttributeName : last ? [NSColor controlTextColor] : STQuietTextColor()
    };
}

/* The separator: a small, quiet arrow pointing to the next folder. */
- (void)drawSeparatorAt:(CGFloat)x
{
    CGFloat mid = NSMidY([self bounds]);
    CGFloat half = METRICS_SPACE_8 / 2;
    NSBezierPath *arrow = [NSBezierPath bezierPath];
    [arrow moveToPoint:NSMakePoint(x, mid + half)];
    [arrow lineToPoint:NSMakePoint(x + half, mid)];
    [arrow lineToPoint:NSMakePoint(x, mid - half)];
    [arrow setLineWidth:ST_PATH_ARROW_STROKE];
    [STQuietTextColor() set];
    [arrow stroke];
}

- (void)drawRect:(NSRect)dirtyRect
{
    _frames = [NSMutableArray array];
    CGFloat x = 0;
    CGFloat width = NSWidth([self bounds]);
    NSUInteger count = [_names count], i, first = 0;

    /* When the path does not fit, the outer folders give way first. */
    CGFloat total = 0;
    for (i = 0; i < count; i++) {
        total += [_names[i] sizeWithAttributes:[self attributesForLast:i + 1 == count]].width + METRICS_SPACE_24;
    }
    while (total > width && first + 1 < count) {
        total -= [_names[first] sizeWithAttributes:[self attributesForLast:NO]].width + METRICS_SPACE_24;
        first++;
    }
    for (i = 0; i < first; i++) {
        [_frames addObject:[NSValue valueWithRect:NSZeroRect]];
    }
    for (i = first; i < count; i++) {
        NSDictionary *attrs = [self attributesForLast:i + 1 == count];
        NSSize size = [_names[i] sizeWithAttributes:attrs];
        NSRect frame = NSMakeRect(x, NSMidY([self bounds]) - size.height / 2, size.width, size.height);
        [_names[i] drawInRect:frame withAttributes:attrs];
        [_frames addObject:[NSValue valueWithRect:frame]];
        x += size.width + METRICS_SPACE_8;
        if (i + 1 < count) {
            [self drawSeparatorAt:x];
            x += METRICS_SPACE_16;
        }
    }
}

/* A click selects at once, also while the window is not yet the key
 * window, as list rows do. */
- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
    return YES;
}

- (void)mouseDown:(NSEvent *)event
{
    NSPoint p = [self convertPoint:[event locationInWindow] fromView:nil];
    NSUInteger i;
    for (i = 0; i < [_frames count]; i++) {
        NSRect r = NSInsetRect([_frames[i] rectValue], -METRICS_SPACE_8 / 2, -METRICS_SPACE_8 / 2);
        if (NSPointInRect(p, r)) {
            _clickedIndex = (NSInteger)i;
            if (_action) {
                [NSApp sendAction:_action to:_target from:self];
            }
            return;
        }
    }
}

@end
