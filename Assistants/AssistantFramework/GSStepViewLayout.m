/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GSStepViewLayout.h"

static const NSUInteger GSHorizontalResizing = NSViewMinXMargin | NSViewWidthSizable | NSViewMaxXMargin;

/* A bar, not the small spinning wheel, which keeps its size. */
static BOOL GSIsProgressBar(NSView *view)
{
    return [view isKindOfClass:[NSProgressIndicator class]]
           && [(NSProgressIndicator *)view style] == NSProgressIndicatorBarStyle;
}

/* A label whose text is centered: wider, it still reads in the same
   place, now centered on the line instead of on its design. */
static BOOL GSIsCenteredLabel(NSView *view)
{
    if (![view isKindOfClass:[NSTextField class]]) {
        return NO;
    }
    NSTextField *field = (NSTextField *)view;
    return ![field isEditable] && ![field isBezeled] && [field alignment] == NSCenterTextAlignment;
}

void GSStepViewFitWidth(NSView *view)
{
    CGFloat width = NSWidth([view bounds]);
    for (NSView *subview in [view subviews]) {
        if (([subview autoresizingMask] & GSHorizontalResizing) != 0) {
            continue;
        }
        if (!GSIsProgressBar(subview) && !GSIsCenteredLabel(subview)) {
            continue;
        }
        NSRect frame = [subview frame];
        frame.origin.x = 0.0;
        frame.size.width = width;
        [subview setFrame:frame];
        [subview setAutoresizingMask:[subview autoresizingMask] | NSViewWidthSizable];
    }
    [view setAutoresizesSubviews:YES];
}
